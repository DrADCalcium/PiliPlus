import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

/// Native facts reported by the bound `VideoMetalLayer`. Layered evidence is
/// kept separate from mpv's colour properties so neither side can turn a
/// single flag (eligibility, a started output or a drawable) into HDR proof.
final class IosLayerEvidence {
  const IosLayerEvidence({
    required this.presented,
    required this.inWindow,
    required this.pixelFormat,
    required this.pixelFormatRaw,
    required this.bitsPerComponent,
    required this.colorspace,
    required this.wantsExtendedDynamicRangeContent,
    required this.hasEdrMetadata,
    required this.edrHeadroom,
    required this.potentialHeadroom,
  });

  factory IosLayerEvidence.fromMap(Object? raw) {
    final map = raw is Map ? raw : const {};
    T? read<T>(String key) => map[key] is T ? map[key] as T : null;
    double? number(String key) {
      final value = map[key];
      if (value is! num) return null;
      final result = value.toDouble();
      return result.isFinite ? result : null;
    }

    return IosLayerEvidence(
      presented: read<bool>('presented') == true,
      inWindow: read<bool>('inWindow') == true,
      pixelFormat: read<String>('pixelFormat'),
      pixelFormatRaw: read<num>('pixelFormatRaw')?.toInt(),
      bitsPerComponent: read<num>('bitsPerComponent')?.toInt(),
      colorspace: read<String>('colorspace'),
      wantsExtendedDynamicRangeContent:
          read<bool>('wantsExtendedDynamicRangeContent') == true,
      hasEdrMetadata: read<bool>('hasEdrMetadata') == true,
      edrHeadroom: number('edrHeadroom'),
      potentialHeadroom: number('potentialHeadroom'),
    );
  }

  final bool presented;
  final bool inWindow;
  final String? pixelFormat;
  final int? pixelFormatRaw;
  final int? bitsPerComponent;
  final String? colorspace;
  final bool wantsExtendedDynamicRangeContent;
  final bool hasEdrMetadata;
  final double? edrHeadroom;
  final double? potentialHeadroom;

  bool get highPrecision =>
      bitsPerComponent != null && bitsPerComponent! >= 10;

  String get report {
    final edr = wantsExtendedDynamicRangeContent ? '是' : '否';
    final headroom = potentialHeadroom?.toStringAsFixed(2) ?? '未知';
    return '图层 ${pixelFormat ?? "未确认"} '
        '${bitsPerComponent ?? "?"}bit · ${colorspace ?? "未知"} · '
        'EDR $edr · 潜在余量 $headroom · '
        '已呈现帧 ${presented && inWindow ? "是" : "否"}';
  }
}

/// Colour and decoder evidence for one current video frame.
final class IosOutputEvaluation {
  const IosOutputEvaluation({
    required this.safe,
    required this.fatal,
    required this.confirmed,
    required this.failure,
    required this.sourcePrimaries,
    required this.sourceGamma,
    required this.filterPrimaries,
    required this.filterGamma,
    required this.targetPrimaries,
    required this.targetGamma,
    required this.decoder,
    required this.sourcePixelFormat,
    required this.filterPixelFormat,
    required this.sourceBitDepth,
    required this.filterBitDepth,
    required this.layer,
    required this.reshapingVerified,
  });

  static const unknown = IosOutputEvaluation(
    safe: false,
    fatal: false,
    confirmed: ConfirmedOutput.unknown,
    failure: '尚未确认输出',
    sourcePrimaries: null,
    sourceGamma: null,
    filterPrimaries: null,
    filterGamma: null,
    targetPrimaries: null,
    targetGamma: null,
    decoder: null,
    sourcePixelFormat: null,
    filterPixelFormat: null,
    sourceBitDepth: null,
    filterBitDepth: null,
    layer: null,
    reshapingVerified: null,
  );

  final bool safe;
  final bool fatal;
  final ConfirmedOutput confirmed;
  final String? failure;
  final String? sourcePrimaries;
  final String? sourceGamma;
  final String? filterPrimaries;
  final String? filterGamma;
  final String? targetPrimaries;
  final String? targetGamma;
  final String? decoder;
  final String? sourcePixelFormat;
  final String? filterPixelFormat;
  final int? sourceBitDepth;
  final int? filterBitDepth;
  final IosLayerEvidence? layer;
  final bool? reshapingVerified;

  String get layerPixelFormat => layer?.pixelFormat ?? '';
  String get layerColorspace => layer?.colorspace ?? '';
  bool? get layerEdr => layer?.wantsExtendedDynamicRangeContent;
  bool? get framePresented => layer?.presented;

  IosOutputEvaluation markUnsafe(String reason, {bool fatal = false}) =>
      IosOutputEvaluation(
        safe: false,
        fatal: fatal,
        confirmed: ConfirmedOutput.unknown,
        failure: reason,
        sourcePrimaries: sourcePrimaries,
        sourceGamma: sourceGamma,
        filterPrimaries: filterPrimaries,
        filterGamma: filterGamma,
        targetPrimaries: targetPrimaries,
        targetGamma: targetGamma,
        decoder: decoder,
        sourcePixelFormat: sourcePixelFormat,
        filterPixelFormat: filterPixelFormat,
        sourceBitDepth: sourceBitDepth,
        filterBitDepth: filterBitDepth,
        layer: layer,
        reshapingVerified: reshapingVerified,
      );

  String get report => [
    '已确认输出 ${confirmed.label}${safe ? '' : '（未安全输出）'}',
    '源 ${sourcePrimaries ?? "未确认"} / ${sourceGamma ?? "未确认"} · '
        '${sourcePixelFormat ?? "未确认"} '
        '${sourceBitDepth != null ? '${sourceBitDepth}bit' : "色深未知"}',
    '滤镜后 ${filterPrimaries ?? "未确认"} / ${filterGamma ?? "未确认"} · '
        '${filterPixelFormat ?? "未确认"} '
        '${filterBitDepth != null ? '${filterBitDepth}bit' : "色深未知"}',
    '目标 ${targetPrimaries ?? "未确认"} / ${targetGamma ?? "未确认"}',
    '解码 ${decoder ?? "未确认"} · 动态重塑 '
        '${reshapingVerified == true ? "已验证" : reshapingVerified == false ? "未确认" : "不适用"}',
    if (layer != null) layer!.report,
    if (failure != null) '原因 $failure',
  ].join('\n');
}

String? _nonEmpty(String value) => value.isEmpty ? null : value;

int? _lowestKnownBits(int? a, int? b) {
  if (a == null) return b;
  if (b == null) return a;
  return a <= b ? a : b;
}

/// Bit depth of the named mpv pixel format, or null when it is not one of the
/// recognised high/precision formats. Unknown formats are never assumed safe.
int? pixelFormatBitDepth(String? format) {
  final value = format?.trim().toLowerCase();
  if (value == null || value.isEmpty) return null;

  // P010/P210/P410 are 10-bit and P016/P216/P416 are 16-bit; the digits
  // describe the layout, not the bit depth itself.
  final p = RegExp(
    r'^p(010|012|016|210|216|410|416)(?:le|be)?$',
  ).firstMatch(value);
  if (p != null) {
    return switch (p.group(1)) {
      '012' => 12,
      '016' || '216' || '416' => 16,
      _ => 10,
    };
  }

  if (RegExp(r'^nv(?:12|21|16|61|24|42)(?:le|be)?$').hasMatch(value)) {
    return 8;
  }
  if (RegExp(r'^(?:rgb|bgr)(?:24|8|0)$').hasMatch(value) ||
      RegExp(r'^(?:rgb|bgr|rgba|bgra|argb|abgr)0?$').hasMatch(value) ||
      value == '0rgb' ||
      value == '0bgr') {
    return 8;
  }
  if (RegExp(r'^(?:rgb|bgr)48(?:le|be)?$').hasMatch(value) ||
      RegExp(r'^(?:rgba|bgra|argb|abgr)64(?:le|be)?$').hasMatch(value)) {
    return 16;
  }
  if (RegExp(r'^(?:rgb|bgr)10a2(?:le|be)?$').hasMatch(value) ||
      RegExp(r'^x2(?:rgb|bgr)10(?:le|be)?$').hasMatch(value)) {
    return 10;
  }
  if (RegExp(r'^(?:yuvj?[0-9]*p|gbrp|gbrap|gray|ya|xyz)8?$').hasMatch(value)) {
    return 8;
  }
  final suffix = RegExp(
    r'^(?:yuvj?[0-9]*p|gbrp|gbrap|gray|ya[0-9]*|xyz)(9|10|12|14|16)(?:le|be)?$',
  ).firstMatch(value);
  if (suffix != null) return int.tryParse(suffix.group(1)!);
  if (value == 'f32' || value == '16f' || value == 'float') return 16;
  if (RegExp(
    r'^(?:rgb|bgr|rgba|bgra|argb|abgr|gbrp|gbrap|gray|ya|yuv)[a-z0-9]*(?:f32|16f|float)(?:le|be)?$',
  ).hasMatch(value)) {
    return 16;
  }
  return null;
}

bool _isSdrGamma(String? gamma) =>
    gamma == 'gamma2.2' ||
    gamma == 'srgb' ||
    gamma == 'bt.1886' ||
    gamma == 'gamma2.4';

bool _isSdrPrimaries(String? primaries) =>
    primaries == 'bt.709' ||
    primaries == 'bt.601-525' ||
    primaries == 'bt.601-625' ||
    primaries == 'bt.470bg' ||
    primaries == 'bt.470m';

bool _layerGamutMatches(String value, String? targetPrimaries) {
  switch (targetPrimaries) {
    case 'bt.2020':
      return value.contains('2020') || value.contains('2100');
    case 'bt.709':
      return !value.contains('2020') &&
          !value.contains('2100') &&
          !value.contains('p3') &&
          (value.contains('srgb') ||
              value.contains('709') ||
              value.contains('rgb'));
    default:
      return false;
  }
}

bool _isExtendedLinearColorspace(String value) =>
    value.contains('extendedlinear') ||
    (value.contains('extended') && value.contains('linear'));

bool _isSdrLayerColorspace(String? colorspace, String? targetPrimaries) {
  final value = colorspace?.trim().toLowerCase();
  if (value == null || value.isEmpty || value == 'none') return false;
  if (value.contains('2020') ||
      value.contains('2100') ||
      value.contains('pq') ||
      value.contains('2084') ||
      value.contains('hlg') ||
      value.contains('dolby') ||
      value.contains('linear')) {
    return false;
  }
  return _layerGamutMatches(value, targetPrimaries);
}

/// Only a fresh pass reported for the current frame is evidence that the
/// renderer actually reshaped Dolby Vision; a config flag is never enough.
bool _hasReshapingPass(NativePlayer player) {
  try {
    final passes = jsonDecode(player.getProperty('vo-passes'));
    if (passes case {'fresh': final List fresh}) {
      return fresh.any(
        (pass) =>
            pass is Map &&
            pass['desc'] is String &&
            (pass['desc'] as String).split(', ').contains('reshaping'),
      );
    }
  } on Object {
    return false;
  }
  return false;
}

/// Decide whether the currently bound iOS output is safe to reveal. All
/// evidence comes from mpv's current properties and the native layer report;
/// missing evidence stays unknown instead of being treated as success.
IosOutputEvaluation evaluateIosOutput(
  NativePlayer player,
  IosLayerEvidence? layer, {
  DolbyPlayback? mode,
}) {
  String read(String key) {
    try {
      return player.getProperty(key).trim();
    } on Object {
      return '';
    }
  }

  final sourcePrimaries = _nonEmpty(read('video-params/primaries'));
  final sourceGamma = _nonEmpty(read('video-params/gamma'));
  final sourceColormatrix = _nonEmpty(read('video-params/colormatrix'));
  final sourcePixelFormat = _nonEmpty(read('video-params/pixelformat'));
  final sourceHwPixelFormat = _nonEmpty(read('video-params/hw-pixelformat'));
  final filterPrimaries = _nonEmpty(read('video-out-params/primaries'));
  final filterGamma = _nonEmpty(read('video-out-params/gamma'));
  final filterColormatrix = _nonEmpty(read('video-out-params/colormatrix'));
  final filterPixelFormat = _nonEmpty(read('video-out-params/pixelformat'));
  final filterHwPixelFormat = _nonEmpty(
    read('video-out-params/hw-pixelformat'),
  );
  final targetPrimaries = _nonEmpty(read('video-target-params/primaries'));
  final targetGamma = _nonEmpty(read('video-target-params/gamma'));
  final decoder = _nonEmpty(read('hwdec-current'));
  final sourceBits = _lowestKnownBits(
    pixelFormatBitDepth(sourcePixelFormat),
    pixelFormatBitDepth(sourceHwPixelFormat),
  );
  final filterBits = _lowestKnownBits(
    pixelFormatBitDepth(filterPixelFormat),
    pixelFormatBitDepth(filterHwPixelFormat),
  );
  final currentVo = read('current-vo');
  final configured = read('vo-configured') == 'yes';
  // I/P/B is optional decoder metadata. The bound Metal drawable's
  // presentation callback is the frame evidence, even for VideoToolbox.
  final presented =
      layer != null &&
      layer.inWindow &&
      layer.presented &&
      currentVo == 'gpu-next' &&
      configured;

  IosOutputEvaluation result({
    required bool safe,
    required bool fatal,
    required ConfirmedOutput confirmed,
    String? failure,
    bool? reshaping,
  }) => IosOutputEvaluation(
    safe: safe,
    fatal: fatal,
    confirmed: confirmed,
    failure: failure,
    sourcePrimaries: sourcePrimaries,
    sourceGamma: sourceGamma,
    filterPrimaries: filterPrimaries,
    filterGamma: filterGamma,
    targetPrimaries: targetPrimaries,
    targetGamma: targetGamma,
    decoder: decoder,
    sourcePixelFormat: sourcePixelFormat,
    filterPixelFormat: filterPixelFormat,
    sourceBitDepth: sourceBits,
    filterBitDepth: filterBits,
    layer: layer,
    reshapingVerified: reshaping,
  );

  if (!presented) {
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      failure: layer == null ? '原生视频图层未绑定' : '尚未呈现可确认的视频帧',
    );
  }
  if (decoder == null) {
    return result(
      safe: false,
      fatal: true,
      confirmed: ConfirmedOutput.unknown,
      failure: '解码器未确认',
    );
  }

  final dolbyDynamic = mode != null && !mode.useBaseLayer;
  final sourceHdr = sourceGamma == 'pq' || sourceGamma == 'hlg';
  final filterHdr = filterGamma == 'pq' || filterGamma == 'hlg';
  final targetHdr = targetGamma == 'pq' || targetGamma == 'hlg';
  final expectHdr =
      sourceHdr ||
      filterHdr ||
      targetHdr ||
      sourceColormatrix == 'dolbyvision' ||
      filterColormatrix == 'dolbyvision' ||
      mode != null;

  if (!expectHdr) {
    if (sourceGamma == null ||
        !_isSdrGamma(sourceGamma) ||
        filterGamma == null ||
        !_isSdrGamma(filterGamma) ||
        !_isSdrPrimaries(sourcePrimaries) ||
        !_isSdrPrimaries(filterPrimaries) ||
        !_isSdrGamma(targetGamma) ||
        targetPrimaries != 'bt.709') {
      return result(
        safe: false,
        fatal: false,
        confirmed: ConfirmedOutput.unknown,
        failure: '普通 SDR 缺少已知源、滤镜后或目标证据',
      );
    }
    if (layer.pixelFormat == null || layer.bitsPerComponent == null) {
      return result(
        safe: false,
        fatal: false,
        confirmed: ConfirmedOutput.unknown,
        failure: '图层像素格式未确认',
      );
    }
    if (layer.wantsExtendedDynamicRangeContent || layer.hasEdrMetadata) {
      return result(
        safe: false,
        fatal: false,
        confirmed: ConfirmedOutput.unknown,
        failure: '图层仍启用 EDR，未恢复到 SDR',
      );
    }
    if (!_isSdrLayerColorspace(layer.colorspace, targetPrimaries)) {
      return result(
        safe: false,
        fatal: false,
        confirmed: ConfirmedOutput.unknown,
        failure: '图层色彩空间未恢复到 SDR：${layer.colorspace ?? "未知"}',
      );
    }
    return result(
      safe: true,
      fatal: false,
      confirmed: ConfirmedOutput.sdr,
    );
  }

  // Hardware VideoToolbox must keep 10-bit precision (P010 or better); a
  // software decoder is also acceptable when its output stays 10-bit-or-more.
  if (decoder.contains('videotoolbox')) {
    final hwFormat = sourceHwPixelFormat ?? sourcePixelFormat;
    final hwBits = pixelFormatBitDepth(hwFormat);
    if (hwBits != null && hwBits < 10) {
      return result(
        safe: false,
        fatal: true,
        confirmed: ConfirmedOutput.unknown,
        failure: 'VideoToolbox 输出 $hwFormat 不是 10 位，已拒绝有损转换',
      );
    }
  }
  if (sourceBits != null && sourceBits < 10) {
    return result(
      safe: false,
      fatal: true,
      confirmed: ConfirmedOutput.unknown,
      failure: '解码后色深为 $sourceBits 位，已拒绝有损转换',
    );
  }
  if (filterBits != null && filterBits < 10) {
    return result(
      safe: false,
      fatal: true,
      confirmed: ConfirmedOutput.unknown,
      failure: '滤镜后色深为 $filterBits 位，已拒绝有损转换',
    );
  }
  if (sourceBits == null || filterBits == null) {
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      failure: '源或滤镜后色深未确认',
    );
  }

  if (mode == null &&
      (!sourceHdr ||
          sourcePrimaries != 'bt.2020' ||
          !filterHdr ||
          filterPrimaries != 'bt.2020')) {
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      failure: '非杜比视界 HDR 需要已知的源与滤镜后 BT.2020 PQ 或 HLG',
    );
  }
  if (!filterHdr || filterPrimaries != 'bt.2020') {
    return result(
      safe: false,
      fatal: _isSdrGamma(filterGamma),
      confirmed: ConfirmedOutput.unknown,
      failure: '滤镜后信号不是 HDR BT.2020',
    );
  }

  bool? reshaping;
  if (dolbyDynamic) {
    // The initialization segment's RPU flag only selected this candidate.
    // Reveal requires the current frame to retain the DV matrix through the
    // filter chain and a fresh libplacebo reshaping pass.
    if (sourceColormatrix != 'dolbyvision' ||
        filterColormatrix != 'dolbyvision') {
      return result(
        safe: false,
        fatal: false,
        confirmed: ConfirmedOutput.unknown,
        failure: '杜比视界信号在滤镜后未保留',
      );
    }
    if (!_hasReshapingPass(player)) {
      return result(
        safe: false,
        fatal: false,
        confirmed: ConfirmedOutput.unknown,
        failure: '未确认杜比视界动态重塑',
        reshaping: false,
      );
    }
    reshaping = true;
  } else if (mode != null && mode.useBaseLayer) {
    // A compatible layer must prove its real post-filter transfer function and
    // that Dolby Vision processing was actually disabled (plain BT.2020-NCL
    // matrix, not the DV matrix).
    if (filterGamma != mode.transfer ||
        filterColormatrix != 'bt.2020-ncl') {
      return result(
        safe: false,
        fatal: false,
        confirmed: ConfirmedOutput.unknown,
        failure: '杜比视界兼容层信号与预期不符',
      );
    }
  }

  if (targetPrimaries != 'bt.2020' || !targetHdr) {
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      failure: '渲染目标不是 HDR BT.2020',
      reshaping: reshaping,
    );
  }

  if (!layer.inWindow) {
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      failure: '原生视频图层不在窗口内',
      reshaping: reshaping,
    );
  }
  if (!layer.highPrecision) {
    return result(
      safe: false,
      fatal: true,
      confirmed: ConfirmedOutput.unknown,
      failure: '图层像素格式 ${layer.pixelFormat ?? "未知"} 不是 10 位以上',
      reshaping: reshaping,
    );
  }
  if (!layer.wantsExtendedDynamicRangeContent) {
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      failure: '图层未启用扩展动态范围',
      reshaping: reshaping,
    );
  }
  if (layer.potentialHeadroom == null || layer.potentialHeadroom! <= 1) {
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      failure: '当前屏幕 EDR 余量未确认',
      reshaping: reshaping,
    );
  }

  final colorspace = layer.colorspace?.trim().toLowerCase() ?? '';
  if (colorspace.isEmpty ||
      colorspace == 'none' ||
      !_layerGamutMatches(colorspace, targetPrimaries)) {
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      failure: '图层色域与渲染目标不一致：${layer.colorspace ?? "未知"}',
      reshaping: reshaping,
    );
  }
  final directPq =
      colorspace.contains('pq') ||
      colorspace.contains('2084') ||
      colorspace.contains('smpte2084');
  final directHlg =
      colorspace.contains('hlg') || colorspace.contains('arib-std-b67');
  if (_isExtendedLinearColorspace(colorspace)) {
    // The layer reports an extended linear target while mpv targets BT.2020
    // PQ/HLG. Without evidence of an actual linear conversion, the output
    // transfer function cannot be confirmed from the layer colorspace or a
    // Dolby Vision reshaping pass alone.
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      failure: '图层为扩展线性色彩空间，未确认实际线性转换，无法确认输出传递函数匹配：${layer.colorspace ?? "未知"}',
      reshaping: reshaping,
    );
  }
  if (targetGamma == 'pq' && directPq && !directHlg) {
    // Direct BT.2020 PQ layer.
  } else if (targetGamma == 'hlg' && directHlg && !directPq) {
    // Direct BT.2020 HLG layer.
  } else {
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      failure: '图层传递函数与渲染目标不一致：${layer.colorspace ?? "未知"}',
      reshaping: reshaping,
    );
  }

  final ConfirmedOutput confirmed;
  if (dolbyDynamic && reshaping == true) {
    confirmed = ConfirmedOutput.edrMapped;
  } else if (targetGamma == 'pq') {
    confirmed = ConfirmedOutput.pqBt2020;
  } else {
    confirmed = ConfirmedOutput.hlg;
  }
  return result(
    safe: true,
    fatal: false,
    confirmed: confirmed,
    reshaping: reshaping,
  );
}

/// One native view and one initialized, video-disabled mpv player.
/// Never attach alongside a texture controller. Detach before replacing either.
final class IosHdrSurface {
  IosHdrSurface(this._player, {required this.onError});

  static const viewType = 'media_kit_hdr/surface-view';
  static const _channel = MethodChannel('media_kit_hdr/surface');
  static const _timeout = Duration(seconds: 5);

  static Future<bool> hostReady(int viewId) async =>
      await _channel.invokeMethod<bool>('hostReady', {'viewId': viewId}) ==
      true;

  /// Map the user's hardware-decoding preference to what iOS can run.
  /// Unknown desktop-only values fall back to software decoding.
  static String hwdecOption(String? requested) {
    final value = requested?.trim();
    if (value == null || value.isEmpty || value == 'no') return 'no';
    if (value.contains('videotoolbox')) return value;
    if (value == 'auto' || value == 'auto-safe' || value == 'auto-copy') {
      return 'videotoolbox';
    }
    return 'no';
  }

  final NativePlayer _player;
  final void Function(Object) onError;
  StreamSubscription<VideoParams>? _params;
  int? _handle;
  bool _used = false;
  bool? _hdrHint;
  Future<void> _hintChain = Future.value();
  Future<void>? _detaching;
  bool _evidenceErrorReported = false;

  bool get _cancelled => _detaching != null || _player.disposed;

  /// Call from onPlatformViewCreated. Success means only that mpv accepted
  /// the host. It does not confirm first frame, display headroom or HDR.
  Future<bool> attach(int viewId, {required String? hwdec}) async {
    if (_used || _cancelled) return false;
    _used = true;
    try {
      final info = await _channel
          .invokeMapMethod<String, Object?>('eligibility')
          .timeout(_timeout);
      if (_cancelled || info?['eligible'] != true) return false;

      // This fork exposes a synchronous address after NativePlayer.create.
      // Register cleanup before sending it to the serial native queue.
      final handle = _player.handle;
      if (handle == 0) return false;
      _handle = handle;
      _player.release.add(detach);
      await _channel
          .invokeMethod<void>('attach', {
            'handle': handle,
            'viewId': viewId,
            'options': [
              ['gpu-api', 'vulkan'],
              ['gpu-context', 'moltenvk'],
              ['target-colorspace-hint', 'yes'],
              ['hwdec', hwdecOption(hwdec)],
              // Restore the quality settings disabled by NativePlayer._create
              // for the texture renderer, before the plugin enables video.
              ['scale', 'lanczos'],
              ['dscale', 'hermite'],
              ['dither', 'fruit'],
              ['correct-downscaling', 'yes'],
              ['linear-downscaling', 'yes'],
              ['sigmoid-upscaling', 'yes'],
              ['hdr-compute-peak', 'auto'],
            ],
          })
          .timeout(_timeout);
      if (_cancelled) return false;
      _params = _player.stream.videoParams.listen(_onParams);
      _onParams(_player.state.videoParams);
      return true;
    } on Exception catch (error) {
      final cancelled = _cancelled;
      await detach();
      if (!cancelled) onError(error);
      return false;
    }
  }

  // The pinned fork reports video-out-params, including post-filter gamma.
  void _onParams(VideoParams params) {
    if (_cancelled || _handle == null) return;
    final gamma = params.gamma;
    if (gamma == null || gamma.isEmpty || gamma == 'auto') return;
    final hdr = gamma == 'pq' || gamma == 'hlg';
    if (!hdr && !_isSdrGamma(gamma)) return;
    _scheduleHint(hdr);
  }

  void _scheduleHint(bool enabled) {
    if (_hdrHint == enabled || _cancelled || _handle == null) return;
    _hdrHint = enabled;
    final handle = _handle!;
    _hintChain = _hintChain.then((_) async {
      if (_cancelled || _handle != handle) return;
      try {
        await _channel
            .invokeMethod<void>('setOption', {
              'handle': handle,
              'name': 'target-colorspace-hint',
              'value': enabled ? 'yes' : 'no',
            })
            .timeout(_timeout);
      } on Exception catch (error) {
        if (!_cancelled && _handle == handle) onError(error);
      }
    });
  }

  Future<void> _waitHint() async {
    try {
      await _hintChain.timeout(_timeout);
    } on Exception {
      // A timed-out hint write is followed by the evidence check anyway.
    }
  }

  /// Query after the media tracks are ready. A started output alone does
  /// not prove that a frame has reached the screen.
  Future<bool> awaitVideoOutput() async {
    if (_cancelled || _params == null) return false;
    // Queue the output poll behind the pending colour negotiation, since
    // both use the same serial native queue.
    await _waitHint();
    if (_cancelled || _params == null) return false;
    try {
      final status = await _channel
          .invokeMapMethod<String, bool>('awaitVideoOutput', {
            'handle': _handle,
          })
          .timeout(_timeout);
      return !_cancelled && status?['started'] == true;
    } on Exception catch (error) {
      if (!_cancelled) onError(error);
      return false;
    }
  }

  Future<bool> hasPresentedFrame() async {
    if (_cancelled || _params == null) return false;
    try {
      final presented = await _channel
          .invokeMethod<bool>('hasPresentedFrame', {'handle': _handle})
          .timeout(_timeout);
      return !_cancelled && presented == true;
    } on Exception catch (error) {
      if (!_cancelled) onError(error);
      return false;
    }
  }

  Future<IosLayerEvidence?> layerEvidence() async {
    if (_cancelled || _handle == null) return null;
    try {
      final raw = await _channel
          .invokeMapMethod<String, Object?>('outputEvidence', {
            'handle': _handle,
          })
          .timeout(_timeout);
      if (_cancelled) return null;
      return IosLayerEvidence.fromMap(raw);
    } on Exception catch (error) {
      if (!_cancelled && !_evidenceErrorReported) {
        _evidenceErrorReported = true;
        onError(error);
      }
      return null;
    }
  }

  Future<void> detach() => _detaching ??= _detach();

  Future<void> _detach() async {
    final handle = _handle;
    if (handle == null) return;
    await _params?.cancel();
    _params = null;
    await _waitHint();
    _hdrHint = null;
    try {
      // Do not leave a stale HDR negotiation hint behind for the next output.
      await _channel
          .invokeMethod<void>('setOption', {
            'handle': handle,
            'name': 'target-colorspace-hint',
            'value': 'no',
          })
          .timeout(_timeout);
    } on Exception {
      // The player may already be releasing; detach below is still required.
    }
    try {
      // Native detach is queued behind pending writes and output polling.
      // Keep the release hook until that queue no longer uses the pointer.
      await _channel.invokeMethod<void>('detach', {'handle': handle});
    } on Exception catch (error) {
      onError(error);
    } finally {
      _handle = null;
      if (!_player.disposed) _player.release.remove(detach);
    }
  }
}
