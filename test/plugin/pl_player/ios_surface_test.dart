import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/ios_surface.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/output/ios_preroll.dart';
import 'package:PiliPlus/plugin/pl_player/output/ios_video_mount.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

class _Events extends Fake implements PlayerStream {
  final params = StreamController<VideoParams>.broadcast(sync: true);
  @override
  Stream<VideoParams> get videoParams => params.stream;
}

class _Player extends Fake implements NativePlayer {
  final fields = <String, String>{};
  final writes = <String>[];
  final seeks = <Duration>[];
  @override
  String getProperty(String key) => fields[key] ?? '';

  @override
  void setProperty(String key, String value) {
    fields[key] = value;
    writes.add('$key=$value');
  }

  @override
  Future<void> seek(Duration duration, {bool synchronized = true}) async {
    seeks.add(duration);
  }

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

Map<String, Object?> _hdrLayer({bool presented = true}) => {
  'presented': presented,
  'inWindow': true,
  'pixelFormat': 'rgb10a2Unorm',
  'bitsPerComponent': 10,
  'colorspace': 'kCGColorSpaceITUR_2100_PQ',
  'wantsExtendedDynamicRangeContent': true,
  'potentialHeadroom': 8.0,
};

void _setHdrFields(
  _Player player, {
  String hwdec = 'videotoolbox',
  String sourceMatrix = 'bt.2020-ncl',
  String filterMatrix = 'bt.2020-ncl',
  String sourcePixelFormat = 'p010le',
  String filterPixelFormat = 'p010le',
  String sourceHwPixelFormat = 'p010le',
  String filterHwPixelFormat = 'p010le',
  String sourceGamma = 'pq',
  String filterGamma = 'pq',
  String targetGamma = 'pq',
}) {
  player.fields.addAll({
    'current-vo': 'gpu-next',
    'vo-configured': 'yes',
    'hwdec-current': hwdec,
    'video-params/primaries': 'bt.2020',
    'video-params/gamma': sourceGamma,
    'video-params/pixelformat': sourcePixelFormat,
    'video-params/hw-pixelformat': sourceHwPixelFormat,
    'video-params/colormatrix': sourceMatrix,
    'video-out-params/primaries': 'bt.2020',
    'video-out-params/gamma': filterGamma,
    'video-out-params/pixelformat': filterPixelFormat,
    'video-out-params/hw-pixelformat': filterHwPixelFormat,
    'video-out-params/colormatrix': filterMatrix,
    'video-target-params/primaries': 'bt.2020',
    'video-target-params/gamma': targetGamma,
  });
}

bool _hasOption(List<dynamic> options, String name) => options.any(
  (option) => option is List && option.isNotEmpty && option[0] == name,
);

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
      for (final group in [
        'video-params',
        'video-out-params',
        'video-target-params',
      ]) ...{'$group/primaries': 'bt.2020', '$group/gamma': 'pq'},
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
      expect(
        args['options'],
        contains(equals(['target-colorspace-hint', 'yes'])),
      );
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

  test('layer evidence parses bounded native statistics for report', () {
    final evidence = IosLayerEvidence.fromMap({
      ..._hdrLayer(presented: false),
      'drawableAcquiredCount': 3,
      'drawableNilCount': 1,
      'presentedCallbackCount': 0,
      'droppedCallbackCount': 2,
      'layerGeneration': 7,
      'boundsWidth': 390.5,
      'boundsHeight': 844.0,
      'drawableWidth': 1170.0,
      'drawableHeight': 2532.0,
      'contentsScale': 3.0,
      'edrCommitCount': 2,
    });
    expect(evidence.drawableAcquiredCount, 3);
    expect(evidence.drawableNilCount, 1);
    expect(evidence.presentedCallbackCount, 0);
    expect(evidence.droppedCallbackCount, 2);
    expect(evidence.layerGeneration, 7);
    expect(evidence.boundsWidth, 390.5);
    expect(evidence.boundsHeight, 844.0);
    expect(evidence.drawableWidth, 1170.0);
    expect(evidence.drawableHeight, 2532.0);
    expect(evidence.contentsScale, 3.0);
    expect(evidence.edrCommitCount, 2);
    expect(evidence.report, contains('drawable 获取 3/nil 1'));
    expect(evidence.report, contains('回调 0/丢弃 2'));
    expect(evidence.report, contains('代次 7'));
    expect(evidence.report, contains('窗口尺寸 390.5×844'));
    expect(evidence.report, contains('drawable 尺寸 1170×2532'));
    expect(evidence.report, contains('缩放 3'));
    expect(evidence.report, contains('EDR 提交 2'));

    final old = IosLayerEvidence.fromMap({'presented': true, 'inWindow': true});
    expect(old.drawableAcquiredCount, isNull);
    expect(old.report, contains('已呈现帧 是'));

    final malformed = IosLayerEvidence.fromMap({
      'drawableAcquiredCount': 'not-a-number',
      'boundsWidth': double.nan,
      'contentsScale': double.infinity,
    });
    expect(malformed.drawableAcquiredCount, isNull);
    expect(malformed.boundsWidth, isNull);
    expect(malformed.contentsScale, isNull);
  });

  test('evaluateIosOutput exposes raw color evidence', () {
    _setHdrFields(player);
    final evaluation = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer()),
    );
    expect(evaluation.safe, isTrue);
    expect(evaluation.sourceHwPixelFormat, 'p010le');
    expect(evaluation.filterHwPixelFormat, 'p010le');
    expect(evaluation.sourceColormatrix, 'bt.2020-ncl');
    expect(evaluation.filterColormatrix, 'bt.2020-ncl');
    expect(evaluation.currentVo, 'gpu-next');
    expect(evaluation.voConfigured, isTrue);
    expect(evaluation.reshapingVerified, isNull);
    expect(evaluation.reshapingStatus, IosReshapingStatus.notApplicable);
    expect(evaluation.report, contains('pixelformat=p010le'));
    expect(evaluation.report, contains('hw-pixelformat=p010le'));
    expect(evaluation.report, contains('colormatrix=bt.2020-ncl'));
    expect(evaluation.report, contains('current-vo=gpu-next'));
    expect(evaluation.report, contains('vo-configured=yes'));
    expect(evaluation.report, contains('动态重塑 不适用'));
  });

  test('unchecked dynamic reshaping is distinct from not applicable', () {
    _setHdrFields(player);
    final unchecked = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer(presented: false)),
      mode: DolbyPlayback.profile5,
    );
    expect(unchecked.safe, isFalse);
    expect(unchecked.reshapingVerified, isNull);
    expect(unchecked.reshapingStatus, IosReshapingStatus.unchecked);
    expect(unchecked.report, contains('动态重塑 未检查'));
  });

  test('drawable acquisition is never accepted as a presented frame', () {
    _setHdrFields(player);
    final evaluation = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap({
        ..._hdrLayer(presented: false),
        'drawableAcquiredCount': 2,
        'drawableNilCount': 0,
        'presentedCallbackCount': 0,
        'droppedCallbackCount': 1,
        'layerGeneration': 1,
        'boundsWidth': 390.5,
        'boundsHeight': 844.0,
        'drawableWidth': 1170.0,
        'drawableHeight': 2532.0,
        'contentsScale': 3.0,
        'edrCommitCount': 1,
      }),
    );
    expect(evaluation.safe, isFalse);
    expect(evaluation.fatal, isFalse);
    expect(evaluation.framePresented, isFalse);
    expect(evaluation.failure, contains('drawable'));
    expect(evaluation.failure, contains('未收到呈现回调'));

    final nilDrawable = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap({
        ..._hdrLayer(presented: false),
        'drawableAcquiredCount': 0,
        'drawableNilCount': 4,
        'presentedCallbackCount': 0,
      }),
    );
    expect(nilDrawable.safe, isFalse);
    expect(nilDrawable.failure, contains('尚未获取 drawable'));
    expect(nilDrawable.failure, contains('nil=4'));
  });

  test('attach requests P010 for VideoToolbox and forwards vf', () async {
    expect(
      await surface.attach(
        42,
        hwdec: 'videotoolbox',
        vf: 'format=dolbyvision=yes',
      ),
      isTrue,
    );
    final options = (calls[1].arguments as Map)['options'] as List<dynamic>;
    expect(options, contains(equals(['hwdec', 'videotoolbox'])));
    expect(options, contains(equals(['hwdec-image-format', 'p010'])));
    expect(options, contains(equals(['vf', 'format=dolbyvision=yes'])));
    final formatIndex = options.indexWhere(
      (option) =>
          option is List &&
          option.isNotEmpty &&
          option[0] == 'hwdec-image-format',
    );
    final scaleIndex = options.indexWhere(
      (option) => option is List && option.isNotEmpty && option[0] == 'scale',
    );
    expect(formatIndex, greaterThanOrEqualTo(0));
    expect(formatIndex, lessThan(scaleIndex));
  });

  test('attach omits hwdec-image-format for software decoding', () async {
    expect(
      await surface.attach(
        42,
        hwdec: 'no',
        vf: 'format=dolbyvision=no',
      ),
      isTrue,
    );
    final options = (calls[1].arguments as Map)['options'] as List<dynamic>;
    expect(options, contains(equals(['hwdec', 'no'])));
    expect(_hasOption(options, 'hwdec-image-format'), isFalse);
    expect(options, contains(equals(['vf', 'format=dolbyvision=no'])));
  });

  test(
    'default mpv mapping sets a fixed peak and disables system metadata',
    () async {
      _setHdrFields(player);
      player.fields.addAll({
        'video-target-params/max-luma': '1000',
        'video-out-params/max-cll': '1600',
        'video-params/max-luma': '500',
        'video-target-params/max-fall': '9000',
      });
      respond = (call) async => switch (call.method) {
        'eligibility' => {'eligible': true},
        'awaitVideoOutput' => {'started': true, 'failed': false},
        'outputEvidence' => {
          ..._hdrLayer(presented: false),
          'metadataMode': 'none',
        },
        _ => null,
      };
      expect(await surface.attach(42, hwdec: 'videotoolbox'), isTrue);
      final attach = calls.firstWhere((call) => call.method == 'attach');
      final options = (attach.arguments as Map)['options'] as List<dynamic>;
      expect(_hasOption(options, 'target-colorspace-hint-mode'), isFalse);
      expect(options, contains(equals(['target-peak', '600'])));
      expect(options, contains(equals(['tone-mapping', 'spline'])));
      expect(options, contains(equals(['gamut-mapping-mode', 'perceptual'])));
      expect(
        options,
        contains(
          equals([
            'target-gamut',
            '0.680,0.320,0.265,0.690,0.150,0.060,0.3127,0.3290',
          ]),
        ),
      );
      expect(options, contains(equals(['hdr-compute-peak', 'auto'])));

      final sample = await surface.inspect();
      expect(sample, isNotNull);
      final evidence = calls.lastWhere(
        (call) => call.method == 'outputEvidence',
      );
      final args = evidence.arguments as Map;
      expect(args['handle'], player.handle);
      expect(args['systemMapping'], isFalse);
      expect(args.containsKey('metadataPeak'), isFalse);
      expect(args.containsKey('peakSource'), isFalse);
      expect(sample!.layer.metadataMode, 'none');
      expect(sample.colors['mapping'], 'mpv');
      expect(sample.colors.containsKey('peakSource'), isFalse);
      expect(errors, isEmpty);
    },
  );

  test('8-bit hardware fallback is detected even without presentation', () {
    final layer = IosLayerEvidence.fromMap({
      ..._hdrLayer(presented: false),
      'wantsExtendedDynamicRangeContent': false,
    });
    _setHdrFields(
      player,
      sourcePixelFormat: 'videotoolbox',
      sourceHwPixelFormat: 'bgra',
      filterPixelFormat: 'videotoolbox',
      filterHwPixelFormat: 'bgra',
    );
    final failed = evaluateIosOutput(player, layer);
    expect(failed.safe, isFalse);
    expect(failed.hardwareBitDepthRejected, isTrue);
    expect(
      failed.markUnsafe('timeout', fatal: true).hardwareBitDepthRejected,
      isTrue,
    );
    _setHdrFields(player);
    final pending = evaluateIosOutput(player, layer);
    expect(pending.safe, isFalse);
    expect(pending.hardwareBitDepthRejected, isFalse);
  });

  test('software decoder is confirmed but still requires 10-bit depth', () {
    _setHdrFields(
      player,
      hwdec: 'no',
      sourcePixelFormat: 'yuv420p10le',
      filterPixelFormat: 'yuv420p10le',
      sourceHwPixelFormat: '',
      filterHwPixelFormat: '',
    );
    final passing = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer()),
    );
    expect(passing.safe, isTrue);
    expect(passing.isSoftwareDecoder, isTrue);
    expect(passing.report, contains('软件解码 (no)'));

    player.fields['video-params/pixelformat'] = 'yuv420p';
    player.fields['video-out-params/pixelformat'] = 'yuv420p';
    final eightBit = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer()),
    );
    expect(eightBit.safe, isFalse);
    expect(eightBit.fatal, isTrue);
    expect(eightBit.hardwareBitDepthRejected, isFalse);
    expect(eightBit.failure, contains('8'));
    expect(eightBit.failure, contains('有损转换'));

    player.fields['video-params/pixelformat'] = 'yuv420p10le';
    player.fields['video-out-params/pixelformat'] = 'yuv420p10le';
    player.fields['hwdec-current'] = '';
    final unknownDecoder = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer()),
    );
    expect(unknownDecoder.safe, isFalse);
    expect(unknownDecoder.fatal, isTrue);
    expect(unknownDecoder.failure, '解码器未确认');
  });

  test('VideoToolbox 8-bit BGRA fallback is rejected by hardware', () {
    _setHdrFields(
      player,
      sourcePixelFormat: 'bgra',
      sourceHwPixelFormat: 'bgra',
    );
    final evaluation = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer()),
    );
    expect(evaluation.safe, isFalse);
    expect(evaluation.fatal, isTrue);
    expect(evaluation.hardwareBitDepthRejected, isTrue);
    expect(evaluation.failure, contains('VideoToolbox'));
    expect(evaluation.failure, contains('bgra'));
    expect(
      evaluation.markUnsafe('test', fatal: true).hardwareBitDepthRejected,
      isTrue,
    );
  });

  test('Profile 5 dynamic mode requires DV matrix and fresh reshaping', () {
    _setHdrFields(
      player,
      sourceMatrix: 'dolbyvision',
      filterMatrix: 'dolbyvision',
    );
    final missingPass = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer()),
      mode: DolbyPlayback.profile5,
    );
    expect(missingPass.safe, isFalse);
    expect(missingPass.fatal, isFalse);
    expect(missingPass.reshapingVerified, isFalse);
    expect(missingPass.reshapingStatus, IosReshapingStatus.unconfirmed);
    expect(missingPass.failure, contains('重塑'));
    expect(missingPass.report, contains('动态重塑 未确认'));

    player.fields['vo-passes'] = jsonEncode({
      'fresh': [
        {'desc': 'convert, reshaping, dither'},
      ],
    });
    final passing = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer()),
      mode: DolbyPlayback.profile5,
    );
    expect(passing.safe, isTrue);
    expect(passing.reshapingVerified, isTrue);
    expect(passing.reshapingStatus, IosReshapingStatus.verified);
    expect(passing.confirmed, ConfirmedOutput.edrMapped);
    expect(passing.report, contains('动态重塑 已验证'));
  });

  test('Profile 8.4 base layer requires HLG and BT.2020-NCL matrix', () {
    _setHdrFields(
      player,
      sourceGamma: 'pq',
      filterGamma: 'hlg',
      targetGamma: 'hlg',
      sourceMatrix: 'bt.2020-ncl',
      filterMatrix: 'bt.2020-ncl',
    );
    final layerMap = {
      ..._hdrLayer(),
      'colorspace': 'kCGColorSpaceITUR_2100_HLG',
    };
    final passing = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(layerMap),
      mode: DolbyPlayback.hlg,
    );
    expect(passing.safe, isTrue);
    expect(passing.reshapingVerified, isNull);
    expect(passing.reshapingStatus, IosReshapingStatus.notApplicable);
    expect(passing.confirmed, ConfirmedOutput.hlg);

    player.fields['video-out-params/colormatrix'] = 'dolbyvision';
    final dvMatrix = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(layerMap),
      mode: DolbyPlayback.hlg,
    );
    expect(dvMatrix.safe, isFalse);
    expect(dvMatrix.failure, contains('兼容层'));

    player.fields['video-out-params/colormatrix'] = 'bt.2020-ncl';
    player.fields['video-out-params/gamma'] = 'pq';
    final wrongGamma = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(layerMap),
      mode: DolbyPlayback.hlg,
    );
    expect(wrongGamma.safe, isFalse);
    expect(wrongGamma.failure, contains('兼容层'));
  });

  test('layer evidence reports new diagnostics and keeps presented gate', () {
    final evidence = IosLayerEvidence.fromMap({
      ..._hdrLayer(presented: false),
      'drawableAcquiredCount': 2,
      'drawableNilCount': 0,
      'drawableLiveCount': 1,
      'presentedCallbackCount': 0,
      'positivePresentedTimeCount': 3,
      'staleCallbackCount': 1,
      'presentationSource': 'timestamp',
    });
    expect(evidence.drawableLiveCount, 1);
    expect(evidence.positivePresentedTimeCount, 3);
    expect(evidence.staleCallbackCount, 1);
    expect(evidence.presentationSource, 'timestamp');
    expect(evidence.report, contains('drawable 存活 1'));
    expect(evidence.report, contains('呈现时间戳 3'));
    expect(evidence.report, contains('陈旧回调 1'));
    expect(evidence.report, contains('呈现来源 timestamp'));
    expect(evidence.report, contains('Metal 指令提交/GPU 完成 不可观测'));

    final invalid = IosLayerEvidence.fromMap({
      'presentationSource': 'guess',
      'drawableLiveCount': double.infinity,
    });
    expect(invalid.presentationSource, isNull);
    expect(invalid.drawableLiveCount, isNull);
  });

  test('layer evidence bounds timing and metadata fields', () {
    final evidence = IosLayerEvidence.fromMap({
      ..._hdrLayer(),
      'firstDrawableMs': 125.5,
      'firstPresentedMs': 480,
      'metadataPeak': 1000,
      'metadataMode': ' System-PQ ',
    });
    expect(evidence.firstDrawableMs, 125.5);
    expect(evidence.firstPresentedMs, 480);
    expect(evidence.metadataPeak, 1000);
    expect(evidence.metadataMode, 'system-pq');
    expect(evidence.report, contains('首个 drawable 125.5ms'));
    expect(evidence.report, contains('首次呈现 480ms'));
    expect(evidence.report, contains('元数据峰值 1000 nit'));
    expect(evidence.report, contains('元数据模式 system-pq'));

    final boundaries = IosLayerEvidence.fromMap({
      ..._hdrLayer(),
      'firstDrawableMs': 0,
      'metadataPeak': 203,
      'metadataMode': 'SYSTEM-HLG',
    });
    expect(boundaries.firstDrawableMs, 0);
    expect(boundaries.metadataPeak, 203);
    expect(boundaries.metadataMode, 'system-hlg');
    expect(boundaries.report, contains('首个 drawable 0ms'));
    expect(boundaries.report, contains('元数据峰值 203 nit'));

    final upper = IosLayerEvidence.fromMap({'metadataPeak': 10000});
    expect(upper.metadataPeak, 10000);
    expect(upper.report, contains('元数据峰值 10000 nit'));

    final malformed = IosLayerEvidence.fromMap({
      ..._hdrLayer(),
      'firstDrawableMs': -1,
      'firstPresentedMs': double.infinity,
      'metadataPeak': 202.9,
      'metadataMode': 'guess',
    });
    expect(malformed.firstDrawableMs, isNull);
    expect(malformed.firstPresentedMs, isNull);
    expect(malformed.metadataPeak, isNull);
    expect(malformed.metadataMode, isNull);
    expect(malformed.report, isNot(contains('首个 drawable')));
    expect(malformed.report, isNot(contains('首次呈现')));
    expect(malformed.report, isNot(contains('元数据峰值')));
    expect(malformed.report, isNot(contains('元数据模式')));

    final tooHigh = IosLayerEvidence.fromMap({
      'metadataPeak': 10000.1,
      'metadataMode': '',
    });
    expect(tooHigh.metadataPeak, isNull);
    expect(tooHigh.metadataMode, isNull);
    expect(tooHigh.report, isNot(contains('元数据峰值')));
    expect(tooHigh.report, isNot(contains('元数据模式')));

    final nonNumeric = IosLayerEvidence.fromMap({
      'metadataPeak': '1000',
      'firstPresentedMs': double.nan,
    });
    expect(nonNumeric.metadataPeak, isNull);
    expect(nonNumeric.firstPresentedMs, isNull);
  });

  test('timestamp count never substitutes for native presented gate', () {
    _setHdrFields(player);
    final evaluation = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap({
        ..._hdrLayer(presented: false),
        'drawableAcquiredCount': 2,
        'drawableLiveCount': 1,
        'presentedCallbackCount': 0,
        'positivePresentedTimeCount': 5,
        'staleCallbackCount': 2,
        'presentationSource': 'timestamp',
      }),
    );
    expect(evaluation.safe, isFalse);
    expect(evaluation.framePresented, isFalse);
    expect(evaluation.failure, contains('未收到呈现回调'));
    expect(evaluation.report, contains('呈现时间戳 5'));
  });

  test('evaluation report collects whitelisted mpv playback evidence', () {
    _setHdrFields(player);
    player.fields.addAll({
      'pause': 'no',
      'paused-for-cache': 'no',
      'time-pos': '12.5',
      'estimated-frame-number': '300',
      'vo-drop-frame-count': '0',
      'frame-drop-count': '1',
      'vo-delayed-frame-count': '2',
      'cache-buffering-state': '99',
      'unlisted-property': 'yes',
    });
    final evaluation = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer()),
    );
    expect(evaluation.safe, isTrue);
    expect(evaluation.playbackEvidence['pause'], 'no');
    expect(evaluation.playbackEvidence['time-pos'], '12.5');
    expect(evaluation.playbackEvidence['estimated-frame-number'], '300');
    expect(evaluation.playbackEvidence['vo-drop-frame-count'], '0');
    expect(evaluation.playbackEvidence['frame-drop-count'], '1');
    expect(evaluation.playbackEvidence['vo-delayed-frame-count'], '2');
    expect(
      evaluation.playbackEvidence.containsKey('cache-buffering-state'),
      isFalse,
    );
    expect(
      evaluation.playbackEvidence.containsKey('unlisted-property'),
      isFalse,
    );
    expect(evaluation.report, contains('pause=no'));
    expect(evaluation.report, contains('time-pos=12.5'));
    expect(evaluation.report, contains('vo-delayed-frame-count=2'));

    final unsafe = evaluation.markUnsafe('timeout');
    expect(unsafe.safe, isFalse);
    expect(unsafe.playbackEvidence, evaluation.playbackEvidence);
    expect(unsafe.report, contains('time-pos=12.5'));
  });

  test('playback evidence tolerates unknown and non-finite values', () {
    _setHdrFields(player);
    player.fields.addAll({
      'pause': 'maybe',
      'time-pos': 'nan',
      'estimated-frame-number': 'inf',
      'frame-drop-count': '-1',
    });
    final evaluation = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer()),
    );
    expect(evaluation.playbackEvidence, {'frame-drop-count': '-1'});
    expect(evaluation.report, contains('frame-drop-count=-1'));
    expect(evaluation.report, isNot(contains('pause=maybe')));
    expect(evaluation.report, isNot(contains('time-pos=nan')));
    expect(
      IosOutputEvaluation.unknown.report,
      contains('播放推进 未确认'),
    );
  });

  test('color evidence keeps whitelisted bounded values and markUnsafe', () {
    _setHdrFields(player);
    player.fields.addAll({
      'video-params/max-luma': '1000',
      'video-params/max-cll': '0',
      'video-params/max-fall': '-5',
      'video-params/colorlevels': 'bogus',
      'video-out-params/max-luma': '',
      'video-out-params/max-cll': '800.5',
      'video-out-params/max-fall': 'Infinity',
      'video-out-params/colorlevels': ' Full ',
      'video-target-params/max-luma': '20000',
      'video-target-params/max-cll': 'NaN',
      'video-target-params/max-fall': '0.05',
      'video-target-params/colorlevels': 'TV',
      'options/target-peak': 'auto',
      'options/tone-mapping': 'Spline',
      'options/gamut-mapping-mode': 'perceptual',
      'options/trc': 'pq',
      'options/target-gamut': 'bt.2020',
      'max-luma': '999',
    });
    final evaluation = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer()),
    );
    expect(evaluation.safe, isTrue);
    expect(evaluation.colorEvidence, {
      'video-params/max-luma': '1000',
      'video-out-params/max-cll': '800.5',
      'video-out-params/colorlevels': 'full',
      'video-target-params/max-fall': '0.05',
      'video-target-params/colorlevels': 'tv',
      'options/target-peak': 'auto',
      'options/tone-mapping': 'spline',
      'options/gamut-mapping-mode': 'perceptual',
    });
    expect(evaluation.report, contains('颜色证据 '));
    expect(evaluation.report, contains('video-params/max-luma=1000'));
    expect(evaluation.report, contains('video-out-params/colorlevels=full'));
    expect(evaluation.report, contains('options/target-peak=auto'));
    expect(evaluation.report, contains('options/tone-mapping=spline'));
    expect(
      evaluation.report,
      contains('options/gamut-mapping-mode=perceptual'),
    );
    expect(evaluation.report, isNot(contains('bogus')));
    expect(evaluation.report, isNot(contains('20000')));
    expect(evaluation.report, isNot(contains('options/trc')));
    expect(evaluation.report, isNot(contains('options/target-gamut')));
    expect(evaluation.report, isNot(contains('max-luma=999')));

    final unsafe = evaluation.markUnsafe('等待超时');
    expect(unsafe.safe, isFalse);
    expect(unsafe.colorEvidence, evaluation.colorEvidence);
    expect(unsafe.colorEvidence['video-out-params/colorlevels'], 'full');
    expect(
      unsafe.colorEvidence.containsKey('video-target-params/max-luma'),
      isFalse,
    );
    expect(unsafe.colorEvidence.containsKey('options/trc'), isFalse);
    expect(unsafe.report, contains('颜色证据 '));
    expect(unsafe.report, contains('video-out-params/colorlevels=full'));
    expect(unsafe.report, contains('原因 等待超时'));

    player.fields.addAll({
      'options/target-peak': '10000.1',
      'options/tone-mapping': 'bogus',
      'options/gamut-mapping-mode': 'guess',
    });
    final invalidOptions = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer()),
    );
    expect(invalidOptions.safe, isTrue);
    expect(
      invalidOptions.colorEvidence.containsKey('options/target-peak'),
      isFalse,
    );
    expect(
      invalidOptions.colorEvidence.containsKey('options/tone-mapping'),
      isFalse,
    );
    expect(
      invalidOptions.colorEvidence.containsKey('options/gamut-mapping-mode'),
      isFalse,
    );
    expect(invalidOptions.colorEvidence['video-params/max-luma'], '1000');
    expect(invalidOptions.report, isNot(contains('options/target-peak')));
    expect(invalidOptions.report, isNot(contains('options/tone-mapping')));
    expect(
      invalidOptions.report,
      isNot(contains('options/gamut-mapping-mode')),
    );
  });

  test('Profile 8.4 dynamic mode requires fresh reshaping and callback', () {
    _setHdrFields(
      player,
      sourceMatrix: 'dolbyvision',
      filterMatrix: 'dolbyvision',
    );
    final missingPass = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer()),
      mode: DolbyPlayback.profile84,
    );
    expect(missingPass.safe, isFalse);
    expect(missingPass.fatal, isFalse);
    expect(missingPass.reshapingVerified, isFalse);
    expect(missingPass.reshapingStatus, IosReshapingStatus.unconfirmed);
    expect(missingPass.failure, contains('重塑'));

    player.fields['vo-passes'] = jsonEncode({
      'stale': [
        {'desc': 'convert, reshaping, dither'},
      ],
    });
    final stalePass = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer()),
      mode: DolbyPlayback.profile84,
    );
    expect(stalePass.safe, isFalse);
    expect(stalePass.reshapingVerified, isFalse);

    player.fields['vo-passes'] = jsonEncode({
      'fresh': [
        {'desc': 'convert, reshaping, dither'},
      ],
    });
    final missingCallback = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer(presented: false)),
      mode: DolbyPlayback.profile84,
    );
    expect(missingCallback.safe, isFalse);
    expect(missingCallback.framePresented, isFalse);
    expect(missingCallback.reshapingStatus, IosReshapingStatus.unchecked);

    final passing = evaluateIosOutput(
      player,
      IosLayerEvidence.fromMap(_hdrLayer()),
      mode: DolbyPlayback.profile84,
    );
    expect(passing.safe, isTrue);
    expect(passing.reshapingVerified, isTrue);
    expect(passing.reshapingStatus, IosReshapingStatus.verified);
    expect(passing.confirmed, ConfirmedOutput.edrMapped);
    expect(passing.report, contains('播放推进 未确认'));
  });

  test('real-time first frame waits for mute and presented evidence', () async {
    _setHdrFields(player);
    player.fields.addAll({
      'pause': 'yes',
      'mute': 'no',
      'track-list/count': '2',
    });
    late final IosVideoMount mount;
    mount = IosVideoMount(Object(), 1, errors.add);
    var presented = false;
    final unverifiedPresented = <bool>[];
    respond = (call) async => switch (call.method) {
      'eligibility' => {'eligible': true},
      'awaitVideoOutput' => {'started': true, 'failed': false},
      'outputEvidence' => () {
        if (!presented &&
            player.fields['pause'] == 'no' &&
            player.fields['mute'] == 'yes') {
          presented = true;
        }
        if (!presented) {
          unverifiedPresented.add(mount.presented);
        }
        return {
          ..._hdrLayer(presented: presented),
          'drawableAcquiredCount': 2,
          'drawableNilCount': 0,
          'presentedCallbackCount': presented ? 1 : 0,
          'droppedCallbackCount': 0,
        };
      }(),
      _ => null,
    };
    IosVideoOutput? output;
    try {
      final view = (mount.buildView() as IgnorePointer).child as UiKitView;
      view.onPlatformViewCreated!(42);
      output = await mount.bind(player, 'videotoolbox');
      final preroll = IosPreroll(
        player,
        isCurrent: () => true,
        start: Duration.zero,
        live: false,
      );
      await mount.waitForFrame(
        output,
        preroll: preroll,
        canAdvance: () => true,
      );
      final muteIndex = player.writes.indexOf('mute=yes');
      final unpauseIndex = player.writes.indexOf('pause=no');
      expect(muteIndex, greaterThanOrEqualTo(0));
      expect(unpauseIndex, greaterThan(muteIndex));
      expect(unverifiedPresented, isNotEmpty);
      expect(unverifiedPresented, everyElement(isFalse));
      expect(player.fields['pause'], 'yes');
      expect(player.fields['mute'], 'no');
      expect(preroll.started, isFalse);
      expect(mount.presented, isTrue);
      expect(errors, isEmpty);
    } finally {
      await mount.detach();
      output?.dispose();
    }
  });

  test(
    'real-time preroll extends after unready start without early reveal or seek',
    () async {
      _setHdrFields(player);
      player.fields.addAll({
        'pause': 'yes',
        'mute': 'no',
        'vo-configured': 'no',
        'seeking': 'yes',
        'track-list/count': '2',
        'time-pos': '44.200',
        'estimated-frame-number': '1105',
      });
      late final IosVideoMount mount;
      mount = IosVideoMount(Object(), 1, errors.add);
      final clock = Stopwatch()..start();
      Stopwatch? advancingSince;
      var presented = false;
      var pauseNoWhileUnready = false;
      final unverifiedPresented = <bool>[];
      respond = (call) async => switch (call.method) {
        'eligibility' => {'eligible': true},
        'awaitVideoOutput' => {'started': true, 'failed': false},
        'outputEvidence' => () {
          final unready =
              player.fields['vo-configured'] != 'yes' ||
              player.fields['seeking'] == 'yes';
          if (unready && player.fields['pause'] == 'no') {
            pauseNoWhileUnready = true;
          }
          if (clock.elapsedMilliseconds >= 300) {
            player.fields['vo-configured'] = 'yes';
          }
          if (clock.elapsedMilliseconds >= 500) {
            player.fields['seeking'] = 'no';
          }
          if (player.fields['pause'] == 'no' &&
              player.fields['mute'] == 'yes') {
            advancingSince ??= Stopwatch()..start();
          }
          if (advancingSince != null &&
              advancingSince!.elapsedMilliseconds >= 1700) {
            presented = true;
          }
          if (!presented) {
            unverifiedPresented.add(mount.presented);
          }
          return {
            ..._hdrLayer(presented: presented),
            'drawableAcquiredCount': presented ? 2 : 0,
            'drawableNilCount': 0,
            'presentedCallbackCount': presented ? 1 : 0,
            'droppedCallbackCount': 0,
          };
        }(),
        _ => null,
      };
      IosVideoOutput? output;
      try {
        final view = (mount.buildView() as IgnorePointer).child as UiKitView;
        view.onPlatformViewCreated!(42);
        output = await mount.bind(player, 'videotoolbox');
        final preroll = IosPreroll(
          player,
          isCurrent: () => true,
          start: const Duration(milliseconds: 44200),
          live: false,
          advanceLimit: const Duration(milliseconds: 2800),
        );
        await mount.waitForFrame(
          output,
          preroll: preroll,
          canAdvance: () => true,
        );
        expect(pauseNoWhileUnready, isFalse);
        expect(unverifiedPresented, isNotEmpty);
        expect(unverifiedPresented, everyElement(isFalse));
        expect(
          player.writes.where((write) => write == 'pause=no'),
          hasLength(1),
        );
        expect(player.seeks, isEmpty);
        expect(preroll.started, isFalse);
        expect(player.fields['pause'], 'yes');
        expect(player.fields['mute'], 'no');
        expect(
          player.writes.lastIndexOf('pause=yes'),
          lessThan(player.writes.lastIndexOf('mute=no')),
        );
        expect(mount.prerollReport, contains('触发=超过原1500ms'));
        expect(mount.prerollReport, contains('原因=尚无有效进展'));
        expect(mount.prerollReport, contains('延长到=2800ms'));
        expect(mount.presented, isTrue);
        expect(errors, isEmpty);
      } finally {
        await mount.detach();
        output?.dispose();
      }
    },
  );

  for (final scenario in ['取消会话', '撤回推进许可', '硬解位深不足']) {
    test('首帧等待中$scenario，不能提前露出画面或重复推进', () async {
      final rejected = scenario == '硬解位深不足';
      final invalidate = scenario == '撤回推进许可';
      _setHdrFields(player, sourceHwPixelFormat: rejected ? 'bgra' : 'p010le');
      player.fields.addAll({
        'pause': 'yes',
        'mute': 'no',
        'track-list/count': '2',
        'time-pos': '44.200',
      });
      final mount = IosVideoMount(Object(), 1, errors.add);
      var advanceAllowed = true;
      var samples = 0;
      respond = (call) async => switch (call.method) {
        'eligibility' => {'eligible': true},
        'awaitVideoOutput' => {'started': true, 'failed': false},
        'outputEvidence' => () {
          samples++;
          if (rejected) {
            if (samples >= 7) mount.cancel();
          } else if (player.fields['pause'] == 'no') {
            if (invalidate) {
              advanceAllowed = false;
            } else {
              mount.cancel();
            }
          } else if (!advanceAllowed) {
            mount.cancel();
          }
          return {..._hdrLayer(presented: false), 'drawableAcquiredCount': 2};
        }(),
        _ => null,
      };
      IosVideoOutput? output;
      try {
        final view = (mount.buildView() as IgnorePointer).child as UiKitView;
        view.onPlatformViewCreated!(42);
        output = await mount.bind(player, 'videotoolbox');
        final preroll = IosPreroll(
          player,
          isCurrent: () => true,
          start: const Duration(milliseconds: 44200),
          live: false,
        );
        await mount.waitForFrame(
          output,
          preroll: preroll,
          canAdvance: () => advanceAllowed,
        );
        expect(preroll.started, isFalse);
        expect(player.fields['pause'], 'yes');
        expect(player.fields['mute'], rejected || invalidate ? 'no' : 'yes');
        expect(
          player.writes.where((write) => write == 'pause=no'),
          hasLength(rejected ? 0 : 1),
        );
        expect(player.seeks, isEmpty);
        if (invalidate) expect(preroll.report, contains('已恢复原静音状态'));
        expect(mount.hardwareBitDepthRejected, rejected);
        expect(mount.presented, isFalse);
        expect(errors, isEmpty);
      } finally {
        await mount.detach();
        output?.dispose();
      }
    });
  }
}
