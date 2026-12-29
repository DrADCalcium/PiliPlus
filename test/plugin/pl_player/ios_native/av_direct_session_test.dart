import 'dart:async';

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
  final seeks = <Completer<bool>>[];
  final restores = <Completer<bool>>[];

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
    addTearDown(session.release);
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
    seeks.clear();
    restores.clear();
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
          case 'seek' when seeks.isNotEmpty:
            return seeks.removeAt(0).future;
          case 'pipRestoreResult':
            return restores.removeAt(0).future;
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

  tearDown(() {
    messenger
      ..setMockMethodCallHandler(events, null)
      ..setMockMethodCallHandler(channel, null);
  });

  test(
    'live renewal and quality changes use the latest request of the same page',
    () {
      final owner = Object();
      final intent = SystemPlayIntent(owner, 7, true);
      expect(intent.forOwner(owner), isTrue);
      intent.command(7, false);
      expect(intent.forOwner(owner), isFalse);
      expect(intent.forOwner(Object()), isNull);
      final next = SystemPlayIntent(owner, 8, intent.forOwner(owner)!)
        ..command(7, true);
      expect(next.requested, isFalse);
      next
        ..pipChanged(8, playing: true, interrupted: false)
        ..pipChanged(8, playing: false, interrupted: true);
      expect(next.forOwner(owner), isTrue);
      next.pipChanged(8, playing: false, interrupted: false);
      expect(next.forOwner(owner), isFalse);
    },
  );

  test('audio interruption takes precedence over PiP and background audio', () {
    for (final visible in [true, false]) {
      for (final allow in [true, false]) {
        for (final pip in [true, false]) {
          SystemPlayGate check(bool interrupted) => SystemPlayGate.check(
            interrupted: interrupted,
            visible: visible,
            allowBackground: allow,
            pipHolding: pip,
          );
          expect(check(true), SystemPlayGate.interrupted);
          expect(
            check(false),
            visible || allow || pip
                ? SystemPlayGate.play
                : SystemPlayGate.background,
          );
        }
      }
    }
  });

  group('AVPlayer control seeks', () {
    const target = Duration(milliseconds: 12500);
    final published = <Duration>[];
    late int revision;
    late bool current;

    setUp(() {
      create(audio: true);
      published.clear();
      current = true;
      revision = 0;
    });

    Future<void> seek(Duration to, {bool resume = true}) =>
        session.seekFromControls(
          to,
          current: () => current,
          intentRevision: () => revision,
          publish: published.add,
          resume: resume ? session.play : null,
        );

    test(
      'pause wins during replay, but the new position is published',
      () async {
        await session.open();
        await event('completed');
        final ack = Completer<bool>();
        seeks.add(ack);
        final pending = seek(Duration.zero);
        ++revision;
        await session.pause();
        ack.complete(true);
        await pending;
        expect(published, [Duration.zero]);
        expect(session.state.completed, isFalse);
        expect(calls.map((call) => call.method), ['open', 'seek', 'pause']);
        await seek(target, resume: false);
        expect(published, [Duration.zero, target]);
        expect(session.state.playing, isFalse);
      },
    );

    test('cancelled replay and replaced item never publish or play', () async {
      await session.open();
      await event('completed');
      seeks.add(Completer<bool>()..complete(false));
      await seek(Duration.zero);
      expect(session.state.completed, isTrue);
      final ack = Completer<bool>();
      seeks.add(ack);
      final pending = seek(target);
      current = false;
      ack.complete(true);
      await pending;
      expect(published, isEmpty);
      expect(calls.map((call) => call.method), isNot(contains('play')));
    });

    test('periodic positions from before a seek cannot repopulate subtitles or danmaku', () async {
      await session.open();
      final ack = Completer<bool>();
      seeks.add(ack);
      final old = session.state.position;
      final pending = seek(target, resume: false);
      await event('position', {'position': 5300});
      expect(session.state.position, old);
      ack.complete(true);
      await pending;
      expect(session.state.position, target);
      await event('position', {'position': 12800});
      expect(session.state.position, const Duration(milliseconds: 12800));
    });

    test('only the latest seek may play even with reversed replies', () async {
      await session.open();
      final old = Completer<bool>();
      seeks.add(old);
      final pending = seek(Duration.zero);
      await seek(target);
      old.complete(true);
      await pending;
      expect(published, [target]);
      expect(session.state.position, target);
      expect(calls.map((call) => call.method), [
        'open',
        'seek',
        'seek',
        'play',
      ]);
    });

    testWidgets(
      'slow seek survives 5s, lost reply expires without fatal error',
      (tester) async {
        await session.open();
        final slow = Completer<bool>();
        seeks.add(slow);
        final pending = seek(target);
        await tester.pump(const Duration(seconds: 6));
        expect(session.ready, isTrue);
        slow.complete(true);
        await pending;
        expect(published, [target]);
        await session.pause();
        final lost = Completer<bool>();
        seeks.add(lost);
        final expired = seek(Duration.zero);
        await tester.pump(const Duration(seconds: 31));
        await expired;
        lost.complete(true);
        await tester.pump();
        expect(session.ready, isTrue);
        expect(session.state.failureKind, isNull);
        expect(session.state.playing, isFalse);
        expect(published, [target]);
      },
    );

    test('release cancels a pending seek before the native reply', () async {
      await session.open();
      final ack = Completer<bool>();
      seeks.add(ack);
      final pending = seek(target);
      await session.release();
      await pending;
      ack.complete(true);
      expect(published, isEmpty);
      expect(calls.map((call) => call.method), ['open', 'seek', 'release']);
    });

    test('a late seek success cannot revive a failed item', () async {
      await session.open();
      final ack = Completer<bool>();
      seeks.add(ack);
      final pending = seek(target);
      await event('error', {'message': 'item failed'});
      ack.complete(true);
      await pending;
      expect(changes.last, 'error');
      expect(session.state.position.inMilliseconds, 750);
      expect(published, isEmpty);
      expect(calls.map((call) => call.method), isNot(contains('play')));
    });

    test('explicit seek failure is reported without blaming DASH', () async {
      await session.open();
      final ack = Completer<bool>();
      seeks.add(ack);
      final pending = seek(target);
      ack.completeError(PlatformException(code: 'failed', message: 'private'));
      await pending;
      expect(changes.last, 'error');
      expect(session.state.error, '系统播放器定位失败');
      expect(session.state.failureKind, isNull);
      expect(published, isEmpty);
    });
  });

  test(
    'PiP timeout retires the id, pauses this stop only, and ignores late UI',
    () async {
      create();
      final opened = session.open();
      await Future<void>.delayed(Duration.zero);
      await event('layer', {'readyForDisplay': true});
      await opened;
      await event('pip', {'active': true, 'state': 'active'});
      await event('pipRestore', {'requestId': 1});
      await event('pip', {'state': 'idle', 'closed': false});
      expect(session.state.pipRestoreRequestId, isNull);
      expect(session.state.pipClosed, isTrue);
      expect(await session.confirmPipRestore(1, restored: true), isFalse);
      expect(
        calls.map((call) => call.method),
        isNot(contains('pipRestoreResult')),
      );
      await event('pip', {'active': true, 'state': 'active'});
      await event('pip', {'state': 'idle', 'closed': false});
      expect(session.state.pipClosed, isFalse);
    },
  );

  test(
    'PiP rejection stays closed and old replies cannot clear a new id',
    () async {
      create();
      final opened = session.open();
      await Future<void>.delayed(Duration.zero);
      await event('layer', {'readyForDisplay': true});
      await opened;
      for (final (restored, accepted) in [
        (true, false),
        (false, true),
        (true, true),
      ]) {
        await event('pip', {'active': true, 'state': 'active'});
        await event('pipRestore', {'requestId': 1});
        final old = Completer<bool>();
        restores.add(old);
        final first = session.confirmPipRestore(1, restored: true);
        await event('pipRestore', {'requestId': 2});
        old.complete(false);
        await first;
        expect(session.state.pipRestoreRequestId, 2);
        restores.add(Completer<bool>()..complete(accepted));
        expect(
          await session.confirmPipRestore(2, restored: restored),
          accepted,
        );
        expect(session.state.pipRestoreRequestId, isNull);
        await event('pip', {'state': 'idle', 'closed': false});
        expect(session.state.pipClosed, !(restored && accepted));
      }
    },
  );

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
      await event('buffer', {'buffer': 8200});
      await event('layer', {'readyForDisplay': true});
      await pending;
      expect(session.ready, isTrue);
      expect(session.state.buffer.inMilliseconds, 8200);
      expect(session.state.position.inMilliseconds, 750);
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
