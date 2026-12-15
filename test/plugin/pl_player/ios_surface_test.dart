import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/hdr/ios_surface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

class _Events extends Fake implements PlayerStream {
  final params = StreamController<VideoParams>.broadcast(sync: true);
  @override
  Stream<VideoParams> get videoParams => params.stream;
}

class _Player extends Fake implements NativePlayer {
  final fields = <String, String>{};
  @override
  String getProperty(String key) => fields[key] ?? '';

  @override
  final _Events stream = _Events();
  @override
  final state = PlayerState();
  @override
  final release = <Future<void> Function()>[];
  @override
  bool disposed = false;
  @override
  int get handle {
    if (disposed) throw StateError('read after dispose');
    return 0x100000042;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('media_kit_hdr/surface');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _Player player;
  late IosHdrSurface surface;
  final errors = <Object>[];
  final calls = <MethodCall>[];
  late Future<Object?> Function(MethodCall) respond;

  setUp(() {
    errors.clear();
    calls.clear();
    player = _Player();
    surface = IosHdrSurface(player, onError: errors.add);
    respond = (call) async => switch (call.method) {
      'eligibility' => {'eligible': true},
      'awaitVideoOutput' => {'started': true, 'failed': false},
      _ => null,
    };
    messenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      return respond(call);
    });
  });

  tearDown(() async {
    await surface.detach();
    await player.stream.params.close();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('Metal presentation does not depend on optional I/P/B metadata', () {
    player.fields.addAll({
      'current-vo': 'gpu-next',
      'vo-configured': 'yes',
      'hwdec-current': 'videotoolbox',
      for (final group in ['video-params', 'video-out-params', 'video-target-params'])
        ...{'$group/primaries': 'bt.2020', '$group/gamma': 'pq'},
      'video-params/hw-pixelformat': 'p010le',
      'video-out-params/hw-pixelformat': 'p010le',
    });
    IosOutputEvaluation evaluate(bool presented) => evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap({
        'presented': presented,
        'inWindow': true,
        'bitsPerComponent': 10,
        'colorspace': 'kCGColorSpaceITUR_2100_PQ',
        'wantsExtendedDynamicRangeContent': true,
        'potentialHeadroom': 8.0,
      }),
    );
    expect(evaluate(false).safe, isFalse);
    expect(evaluate(true).safe, isTrue);
    player.fields['video-target-params/gamma'] = 'hlg';
    expect(evaluate(true).safe, isFalse);
  });

  test('iOS 15 and missing plugins never bind the player', () async {
    respond = (_) async => {'eligible': false, 'reason': 'osTooOld'};
    expect(await surface.attach(1, hwdec: 'videotoolbox'), isFalse);
    expect(calls.single.method, 'eligibility');
    expect(player.release, isEmpty);
    messenger.setMockMethodCallHandler(channel, null);
    final other = IosHdrSurface(player, onError: errors.add);
    expect(await other.attach(2, hwdec: 'videotoolbox'), isFalse);
    expect(errors.single, isA<MissingPluginException>());
    expect(player.release, isEmpty);
  });

  test(
    'uses the full synchronous handle, forwards gamma and releases once',
    () async {
      player.state.videoParams = const VideoParams(gamma: 'pq');
      expect(await surface.attach(42, hwdec: 'videotoolbox'), isTrue);
      final args = calls[1].arguments as Map;
      expect(args['handle'], player.handle);
      expect(args['viewId'], 42);
      expect(args['options'], contains(equals(['gpu-context', 'moltenvk'])));
      expect(args['options'], contains(equals(['target-colorspace-hint', 'yes'])));
      expect(args['options'], contains(equals(['hwdec', 'videotoolbox'])));
      expect(args['options'], contains(equals(['dither', 'fruit'])));
      expect(args['options'], contains(equals(['hdr-compute-peak', 'auto'])));
      expect(await surface.awaitVideoOutput(), isTrue);
      expect(await surface.attach(43, hwdec: 'videotoolbox'), isFalse);
      for (final gamma in ['hlg', 'auto', 'bt.1886', 'pq']) {
        player.stream.params.add(VideoParams(gamma: gamma));
      }
      expect(await surface.awaitVideoOutput(), isTrue);
      final hints = calls.where((c) => c.method == 'setOption');
      expect(hints.map((c) => c.arguments['value']), ['yes', 'no', 'yes']);
      player.disposed = true;
      await player.release.single();
      await surface.detach();
      expect(
        hints.map((c) => c.arguments['value']),
        ['yes', 'no', 'yes', 'no'],
      );
      expect(player.stream.params.hasListener, isFalse);
      expect(await surface.awaitVideoOutput(), isFalse);
      expect(calls.where((c) => c.method == 'detach'), hasLength(1));
      expect(errors, isEmpty);
    },
  );

  test('cancelling the eligibility check never sends a handle', () async {
    final reply = Completer<Object?>();
    respond = (_) => reply.future;
    final result = surface.attach(1, hwdec: 'videotoolbox');
    await surface.detach();
    reply.complete({'eligible': true});
    expect(await result, isFalse);
    expect(calls.single.method, 'eligibility');
    expect(player.release, isEmpty);
  });

  test(
    'failed partial attach cleans up even with hardware decoding off',
    () async {
      respond = (call) async {
        if (call.method == 'eligibility') return {'eligible': true};
        if (call.method == 'attach') {
          throw PlatformException(code: 'attach-failed');
        }
        return null;
      };
      expect(await surface.attach(1, hwdec: 'no'), isFalse);
      expect(calls[1].arguments['options'], contains(equals(['hwdec', 'no'])));
      expect(
        calls.map((c) => c.method),
        ['eligibility', 'attach', 'setOption', 'detach'],
      );
      expect(calls[2].arguments['value'], 'no');
      expect((errors.single as PlatformException).code, 'attach-failed');
      expect(player.release, isEmpty);
      expect(player.stream.params.hasListener, isFalse);
    },
  );

  test(
    'failed output and rejected color options are not reported as success',
    () async {
      respond = (call) async {
        switch (call.method) {
          case 'eligibility':
            return {'eligible': true};
          case 'setOption':
            throw PlatformException(code: 'option-failed');
          case 'awaitVideoOutput':
            return {'started': false, 'failed': true};
        }
        return null;
      };
      expect(await surface.attach(1, hwdec: 'videotoolbox'), isTrue);
      player.stream.params.add(const VideoParams(gamma: 'hlg'));
      expect(await surface.awaitVideoOutput(), isFalse);
      expect((errors.single as PlatformException).code, 'option-failed');
    },
  );

  test('late attach cannot subscribe after detach', () async {
    final sent = Completer<void>();
    final reply = Completer<Object?>();
    respond = (call) async {
      if (call.method == 'eligibility') return {'eligible': true};
      if (call.method == 'attach') {
        sent.complete();
        return reply.future;
      }
      return null;
    };
    final result = surface.attach(7, hwdec: 'no');
    await sent.future;
    await surface.detach();
    reply.complete();
    expect(await result, isFalse);
    expect(calls.last.method, 'detach');
    expect(player.release, isEmpty);
    expect(player.stream.params.hasListener, isFalse);
  });
}
