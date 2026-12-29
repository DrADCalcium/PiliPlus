import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('piliplus/avplayer');
  const events = MethodChannel('piliplus/avplayer/events');
  late SystemPlayerSession session;
  final calls = <MethodCall>[];
  final changes = <String>[];
  late bool acceptRate;
  late bool failOpen;

  Future<void> event(
    String name, [
    Map<String, Object> values = const {},
  ]) async {
    await messenger.handlePlatformMessage(
      events.name,
      events.codec.encodeSuccessEnvelope({
        'session': session.id,
        'event': name,
        ...values,
      }),
      (_) {},
    );
  }

  void create({bool audio = false, bool live = false}) {
    session = SystemPlayerSession.create(
      DirectSystemInput(
        source: live
            ? 'https://live.example.org/index.m3u8?sign=private'
            : 'https://cdn.example.org/track.mp4?sign=private',
        local: false,
        audioOnly: audio,
        live: live,
      ),
      Object(),
    );
    session.changes.listen(changes.add);
    final view = session.buildView();
    if (audio) {
      expect(view, isA<SizedBox>());
    } else {
      final host = (view as IgnorePointer).child as UiKitView;
      host.onPlatformViewCreated!(42);
    }
  }

  setUp(() {
    calls.clear();
    changes.clear();
    acceptRate = true;
    failOpen = false;
    messenger
      ..setMockMethodCallHandler(events, (_) async => null)
      ..setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'open':
            if (failOpen) {
              throw PlatformException(code: 'bad', message: 'private');
            }
            await event('ready', {'duration': 60000, 'position': 750});
          case 'rate':
            return acceptRate;
          case 'play':
          case 'pause':
            await event('playing', {'playing': call.method == 'play'});
          case 'playbackHealth':
            return {'ready': true, 'layerReady': false};
          case 'release':
            return null;
        }
        return true;
      });
  });

  tearDown(() async {
    await session.release();
    messenger
      ..setMockMethodCallHandler(events, null)
      ..setMockMethodCallHandler(channel, null);
  });

  test('audio opens headless, retains pause and rate across play', () async {
    create(audio: true);
    await session.open(start: const Duration(milliseconds: 750));
    expect(calls.map((call) => call.method), ['open']);
    expect(calls.single.arguments['start'], 0.75);
    expect(calls.single.arguments['audioOnly'], isTrue);
    expect(session.state.position.inMilliseconds, 750);
    expect(session.state.duration.inSeconds, 60);
    expect(session.ready, isTrue);
    expect((await session.playbackHealth()).ready, isTrue);
    await event('layer', {'readyForDisplay': true});
    await event('size', {'width': 100, 'height': 20});
    expect(session.state.layerReady, isFalse);
    expect(session.state.width, 0);
    expect(session.supportsSdrCapture, isFalse);
    expect(await session.startPip(), isFalse);
    expect(await session.queryPipState(), isEmpty);
    await session.play();
    expect(session.state.playing, isTrue);
    await session.pause();
    expect(session.state.playing, isFalse);
    expect(await session.setRate(1.5), isTrue);
    expect(session.state.playing, isFalse);
    await session.play();
    expect(session.state.rate, 1.5);
    expect(session.state.playing, isTrue);
    await event('position', {'position': 3200});
    await event('completed');
    expect(session.state.position.inMilliseconds, 3200);
    expect(session.state.completed, isTrue);
    expect(session.state.playing, isFalse);
    expect(changes, [
      'ready',
      'playing',
      'playing',
      'playing',
      'position',
      'completed',
    ]);
    expect(await session.seek(Duration.zero), isTrue);
    expect(session.state.completed, isFalse);
    await session.release();
    expect(session.ready, isFalse);
    expect(await session.setRate(1), isFalse);
  });

  test(
    'HLS needs a real first frame and ignores timeline duration and seek',
    () async {
      create(live: true);
      var opened = false;
      final pending = session
          .open(start: const Duration(seconds: 20))
          .then((_) => opened = true);
      await Future<void>.delayed(Duration.zero);
      expect(calls.map((call) => call.method), ['open', 'attach']);
      expect(calls.first.arguments['start'], isNull);
      expect(calls.first.arguments['live'], isTrue);
      expect(calls.last.arguments['view'], 42);
      expect(session.state.itemReady, isTrue);
      expect(session.ready, isFalse);
      expect(opened, isFalse);
      await event('layer', {
        'readyForDisplay': true,
        'session': session.id + 1,
      });
      await event('layer', {'readyForDisplay': false});
      expect(session.ready, isFalse);
      expect((await session.playbackHealth()).ready, isFalse);
      await event('layer', {'readyForDisplay': true});
      await pending;
      expect(session.ready, isTrue);
      await event('duration', {'duration': 89000});
      await event('buffering', {'buffering': true});
      await event('buffer', {'buffer': 2000});
      expect(session.state.buffering, isTrue);
      expect(session.state.buffer.inMilliseconds, 2000);
      expect(session.state.duration, Duration.zero);
      expect(changes, isNot(contains('duration')));
      expect(await session.seek(const Duration(seconds: 1)), isFalse);
      expect(calls.map((call) => call.method), isNot(contains('seek')));
      await event('completed');
      expect(session.state.buffering, isFalse);
      expect(session.state.completed, isTrue);
    },
  );

  test('only accepted finite rates through 4x update Dart', () async {
    create(audio: true);
    await session.open();
    for (final rate in [0.25, 1.0, 2.0, 3.0, 4.0]) {
      expect(await session.setRate(rate), isTrue);
      expect(calls.last.arguments['rate'], rate);
      expect(session.state.rate, rate);
    }
    final before = calls.length;
    for (final rate in [-1.0, 0.0, double.infinity, double.nan, 4.001, 8.0]) {
      expect(await session.setRate(rate), isFalse);
    }
    expect(calls, hasLength(before));
    acceptRate = false;
    expect(await session.setRate(2), isFalse);
    expect(session.state.rate, 4);
  });

  test(
    'terminal errors are redacted and cannot be undone by late events',
    () async {
      create(audio: true);
      await session.open();
      await session.play();
      await event('buffering', {'buffering': true});
      await event('error', {
        'message': '加载失败 https://cdn.example.org/a.m4s?sign=private',
      });
      await event('playing', {'playing': true});
      expect(session.state.error, isNot(contains('private')));
      expect(session.state.error, isNot(contains('example.org')));
      expect(session.state.playing, isFalse);
      expect(session.state.buffering, isFalse);
      expect(session.ready, isFalse);
      expect(changes.last, 'error');
    },
  );

  test('opening failures never echo a native URL or path', () async {
    create(audio: true);
    failOpen = true;
    await expectLater(
      session.open(),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          isNot(contains('private')),
        ),
      ),
    );
    expect(session.released, isTrue);
    expect(calls.map((call) => call.method), ['open', 'release']);
  });

  test('release cancels pending video startup without a first frame', () async {
    create();
    final pending = expectLater(session.open(), throwsStateError);
    await Future<void>.delayed(Duration.zero);
    expect(session.state.itemReady, isTrue);
    await session.release();
    await pending;
    expect(session.ready, isFalse);
    expect(calls.where((call) => call.method == 'release'), hasLength(1));
  });
}
