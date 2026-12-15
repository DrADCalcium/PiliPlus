import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/ios_hdr_mapping.dart';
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
    this.drawableAcquiredCount,
    this.drawableNilCount,
    this.drawableLiveCount,
    this.presentedCallbackCount,
    this.positivePresentedTimeCount,
    this.staleCallbackCount,
    this.presentationSource,
    this.droppedCallbackCount,
    this.layerGeneration,
    this.boundsWidth,
    this.boundsHeight,
    this.drawableWidth,
    this.drawableHeight,
    this.contentsScale,
    this.edrCommitCount,
    this.firstDrawableMs,
    this.firstPresentedMs,
    this.metadataPeak,
    this.metadataMode,
  });

  factory IosLayerEvidence.fromMap(Object? raw) {
    final map = raw is Map ? raw : const {};
    T? read<T>(String key) => map[key] is T ? map[key] as T : null;
    int? integer(String key) {
      final value = map[key];
      if (value is! num || !value.isFinite) return null;
      return value.toInt();
    }

    double? number(String key) {
      final value = map[key];
      if (value is! num) return null;
      final result = value.toDouble();
      return result.isFinite ? result : null;
    }

    double? nonNegative(String key) {
      final value = number(key);
      return value != null && value >= 0 ? value : null;
    }

    double? metadataPeak(String key) {
      final value = number(key);
      return value != null && value >= 203 && value <= 10000 ? value : null;
    }

    return IosLayerEvidence(
      presented: read<bool>('presented') == true,
      inWindow: read<bool>('inWindow') == true,
      pixelFormat: read<String>('pixelFormat'),
      pixelFormatRaw: integer('pixelFormatRaw'),
      bitsPerComponent: integer('bitsPerComponent'),
      colorspace: read<String>('colorspace'),
      wantsExtendedDynamicRangeContent:
          read<bool>('wantsExtendedDynamicRangeContent') == true,
      hasEdrMetadata: read<bool>('hasEdrMetadata') == true,
      edrHeadroom: nonNegative('edrHeadroom'),
      potentialHeadroom: nonNegative('potentialHeadroom'),
      drawableAcquiredCount: integer('drawableAcquiredCount'),
      drawableNilCount: integer('drawableNilCount'),
      drawableLiveCount: integer('drawableLiveCount'),
      presentedCallbackCount: integer('presentedCallbackCount'),
      positivePresentedTimeCount: integer('positivePresentedTimeCount'),
      staleCallbackCount: integer('staleCallbackCount'),
      presentationSource: _presentationSource(
        read<String>('presentationSource'),
      ),
      droppedCallbackCount: integer('droppedCallbackCount'),
      layerGeneration: integer('layerGeneration'),
      boundsWidth: number('boundsWidth'),
      boundsHeight: number('boundsHeight'),
      drawableWidth: number('drawableWidth'),
      drawableHeight: number('drawableHeight'),
      contentsScale: number('contentsScale'),
      edrCommitCount: integer('edrCommitCount'),
      firstDrawableMs: nonNegative('firstDrawableMs'),
      firstPresentedMs: nonNegative('firstPresentedMs'),
      metadataPeak: metadataPeak('metadataPeak'),
      metadataMode: _metadataMode(read<String>('metadataMode')),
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
  final int? drawableAcquiredCount;
  final int? drawableNilCount;
  final int? drawableLiveCount;
  final int? presentedCallbackCount;
  final int? positivePresentedTimeCount;
  final int? staleCallbackCount;
  final String? presentationSource;
  final int? droppedCallbackCount;
  final int? layerGeneration;
  final double? boundsWidth;
  final double? boundsHeight;
  final double? drawableWidth;
  final double? drawableHeight;
  final double? contentsScale;
  final int? edrCommitCount;
  final double? firstDrawableMs;
  final double? firstPresentedMs;
  final double? metadataPeak;
  final String? metadataMode;

  bool get highPrecision => bitsPerComponent != null && bitsPerComponent! >= 10;

  String get report {
    final edr = wantsExtendedDynamicRangeContent ? '是' : '否';
    final headroom = potentialHeadroom?.toStringAsFixed(2) ?? '未知';
    final currentHeadroom = edrHeadroom?.toStringAsFixed(2) ?? '未知';
    final metadata = hasEdrMetadata ? '有' : '无';
    final stats = <String>[
      if (drawableAcquiredCount != null || drawableNilCount != null)
        'drawable 获取 ${drawableAcquiredCount ?? "?"}/nil ${drawableNilCount ?? "?"}',
      if (drawableLiveCount != null) 'drawable 存活 $drawableLiveCount',
      if (presentedCallbackCount != null || droppedCallbackCount != null)
        '回调 ${presentedCallbackCount ?? "?"}/丢弃 ${droppedCallbackCount ?? "?"}',
      if (positivePresentedTimeCount != null)
        '呈现时间戳 $positivePresentedTimeCount',
      if (staleCallbackCount != null) '陈旧回调 $staleCallbackCount',
      if (presentationSource != null) '呈现来源 $presentationSource',
      if (layerGeneration != null) '代次 $layerGeneration',
      if (firstDrawableMs != null)
        '首个 drawable ${_formatMetric(firstDrawableMs)}ms',
      if (firstPresentedMs != null) '首次呈现 ${_formatMetric(firstPresentedMs)}ms',
      if (boundsWidth != null || boundsHeight != null)
        '窗口尺寸 ${_formatMetric(boundsWidth)}×${_formatMetric(boundsHeight)}',
      if (drawableWidth != null || drawableHeight != null)
        'drawable 尺寸 ${_formatMetric(drawableWidth)}×${_formatMetric(drawableHeight)}',
      if (contentsScale != null) '缩放 ${_formatMetric(contentsScale)}',
      if (edrCommitCount != null) 'EDR 提交 $edrCommitCount',
      if (metadataPeak != null) '元数据峰值 ${_formatMetric(metadataPeak)} nit',
      if (metadataMode != null) '元数据模式 $metadataMode',
      'EDR 元数据 $metadata',
    ];
    return [
      '图层 ${pixelFormat ?? "未确认"} ${bitsPerComponent ?? "?"}bit',
      colorspace ?? '未知',
      'EDR $edr',
      '实时余量 $currentHeadroom · 潜在余量 $headroom（余量为倍率，非尼特）',
      '已呈现帧 ${presented && inWindow ? "是" : "否"}',
      ...stats,
      'Metal 指令提交/GPU 完成 不可观测',
    ].join(' · ');
  }
}

const _presentationSources = {'callback', 'timestamp', 'none'};
const _metadataModes = {
  'system-pq',
  'system-hlg',
  'external',
  'none',
  'unavailable',
};

String? _metadataMode(String? value) {
  final normalized = value?.trim().toLowerCase();
  if (normalized == null || !_metadataModes.contains(normalized)) {
    return null;
  }
  return normalized;
}

String? _presentationSource(String? value) {
  final normalized = value?.trim().toLowerCase();
  if (normalized == null || !_presentationSources.contains(normalized)) {
    return null;
  }
  return normalized;
}

String _formatMetric(double? value) {
  if (value == null) return '?';
  if (value == value.roundToDouble()) return value.round().toString();
  return value.toStringAsFixed(1);
}

/// Whether a Dolby Vision dynamic reshaping check was applicable and what it
/// proved. It is kept separate from [IosOutputEvaluation.reshapingVerified]
/// so callers that only read the nullable bool keep their old semantics:
/// unsafe/not-yet-checked dynamic output still exposes null, never true.
enum IosReshapingStatus {
  notApplicable('不适用'),
  unchecked('未检查'),
  verified('已验证'),
  unconfirmed('未确认');

  const IosReshapingStatus(this.label);
  final String label;

  bool? get verifiedValue => switch (this) {
    verified => true,
    unconfirmed => false,
    notApplicable || unchecked => null,
  };

  @override
  String toString() => label;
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
    this.reshapingStatus = IosReshapingStatus.notApplicable,
    this.sourceHwPixelFormat,
    this.filterHwPixelFormat,
    this.sourceColormatrix,
    this.filterColormatrix,
    this.currentVo,
    this.voConfigured = false,
    this.hardwareBitDepthRejected = false,
    this.playbackEvidence = const {},
    this.colorEvidence = const {},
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
  final String? sourceHwPixelFormat;
  final String? filterHwPixelFormat;
  final String? sourceColormatrix;
  final String? filterColormatrix;
  final String? currentVo;
  final bool voConfigured;
  final int? sourceBitDepth;
  final int? filterBitDepth;
  final IosLayerEvidence? layer;
  final IosReshapingStatus reshapingStatus;

  /// Whitelisted mpv playback progression facts as bounded `名字=值` entries.
  /// Unknown, missing or non-finite values are omitted instead of guessed.
  final Map<String, String> playbackEvidence;

  /// 白名单内的颜色相关属性，只保留合法数值或枚举，未知与异常文本省略。
  final Map<String, String> colorEvidence;
  bool? get reshapingVerified => reshapingStatus.verifiedValue;

  /// True only when VideoToolbox hardware decoding was rejected because its
  /// output dropped below 10-bit (for example an 8-bit BGRA fallback). Upper
  /// layers can use this to retry with controlled high-precision software
  /// decoding without treating every output failure as a bit-depth fallback.
  final bool hardwareBitDepthRejected;

  bool get isSoftwareDecoder => decoder == 'no';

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
        reshapingStatus: reshapingStatus,
        sourceHwPixelFormat: sourceHwPixelFormat,
        filterHwPixelFormat: filterHwPixelFormat,
        sourceColormatrix: sourceColormatrix,
        filterColormatrix: filterColormatrix,
        currentVo: currentVo,
        voConfigured: voConfigured,
        hardwareBitDepthRejected: hardwareBitDepthRejected,
        playbackEvidence: playbackEvidence,
        colorEvidence: colorEvidence,
      );

  String get _decoderText => decoder == null
      ? '未确认'
      : decoder == 'no'
      ? '软件解码 (no)'
      : decoder!;

  String get _playbackText => playbackEvidence.isEmpty
      ? '未确认'
      : playbackEvidence.entries
            .map((entry) => '${entry.key}=${entry.value}')
            .join(' · ');

  String get colorEvidenceText => colorEvidence.isEmpty
      ? '未确认'
      : colorEvidence.entries
            .map((entry) => '${entry.key}=${entry.value}')
            .join(' · ');

  String get report => [
    '已确认输出 ${confirmed.label}${safe ? '' : '（未安全输出）'}',
    '源 ${sourcePrimaries ?? "未确认"} / ${sourceGamma ?? "未确认"} · '
        'pixelformat=${sourcePixelFormat ?? "未确认"} · '
        'hw-pixelformat=${sourceHwPixelFormat ?? "未确认"} · '
        'colormatrix=${sourceColormatrix ?? "未确认"} · '
        '${sourceBitDepth != null ? '${sourceBitDepth}bit' : "色深未知"}',
    '滤镜后 ${filterPrimaries ?? "未确认"} / ${filterGamma ?? "未确认"} · '
        'pixelformat=${filterPixelFormat ?? "未确认"} · '
        'hw-pixelformat=${filterHwPixelFormat ?? "未确认"} · '
        'colormatrix=${filterColormatrix ?? "未确认"} · '
        '${filterBitDepth != null ? '${filterBitDepth}bit' : "色深未知"}',
    '目标 ${targetPrimaries ?? "未确认"} / ${targetGamma ?? "未确认"}',
    'current-vo=${currentVo ?? "未确认"} · '
        'vo-configured=${voConfigured ? "yes" : "no"}',
    '解码 $_decoderText · 动态重塑 ${reshapingStatus.label}',
    '播放推进 $_playbackText',
    '颜色证据 $colorEvidenceText',
    if (layer != null) layer!.report,
    if (failure != null) '原因 $failure',
  ].join('\n');
}

String? _nonEmpty(String value) => value.isEmpty ? null : value;

const _playbackEvidenceKeys = <String>[
  'pause',
  'paused-for-cache',
  'time-pos',
  'estimated-frame-number',
  'vo-drop-frame-count',
  'frame-drop-count',
  'vo-delayed-frame-count',
  'seeking',
  'core-idle',
];

const _yesNoEvidenceValues = {'yes', 'no'};
const _yesNoPlaybackEvidenceKeys = {'seeking', 'core-idle'};

/// Keep only finite numbers and yes/no answers from whitelisted mpv
/// properties; anything unrecognised stays unknown.
String? _playbackEvidenceValue(String raw) {
  final value = raw.trim();
  if (value.isEmpty || value.length > 24) return null;
  final lower = value.toLowerCase();
  if (lower == 'yes' || lower == 'no') return lower;
  final number = double.tryParse(value);
  if (number != null && number.isFinite) return value;
  return null;
}

const _colorEvidenceKeys = <String>[
  'video-params/max-luma',
  'video-params/max-cll',
  'video-params/max-fall',
  'video-params/colorlevels',
  'video-out-params/max-luma',
  'video-out-params/max-cll',
  'video-out-params/max-fall',
  'video-out-params/colorlevels',
  'video-target-params/max-luma',
  'video-target-params/max-cll',
  'video-target-params/max-fall',
  'video-target-params/colorlevels',
  'options/target-peak',
  'options/tone-mapping',
  'options/gamut-mapping-mode',
];

const _colorLevelsEvidenceValues = {'auto', 'limited', 'full', 'tv', 'pc'};
const _toneMappingEvidenceValues = {
  'auto',
  'clip',
  'mobius',
  'reinhard',
  'hable',
  'gamma',
  'linear',
  'spline',
  'bt.2390',
  'bt.2446a',
  'st2094-40',
  'st2094-10',
};
const _gamutMappingEvidenceValues = {
  'auto',
  'clip',
  'perceptual',
  'relative',
  'saturation',
  'absolute',
  'desaturate',
  'darken',
  'warn',
  'linear',
};

String? _enumEvidenceValue(String raw, Set<String> allowed) {
  final value = raw.trim().toLowerCase();
  if (value.length > 24) return null;
  return allowed.contains(value) ? value : null;
}

String? _boundedPositiveEvidenceNumber(String raw) {
  final value = raw.trim();
  if (value.isEmpty || value.length > 24) return null;
  final number = double.tryParse(value);
  if (number == null || !number.isFinite || number <= 0 || number > 10000) {
    return null;
  }
  return value;
}

String? _colorEvidenceValue(String key, String raw) {
  if (key.endsWith('/colorlevels')) {
    return _enumEvidenceValue(raw, _colorLevelsEvidenceValues);
  }
  if (key == 'options/target-peak') {
    final value = raw.trim().toLowerCase();
    if (value == 'auto') return 'auto';
    return _boundedPositiveEvidenceNumber(raw);
  }
  if (key == 'options/tone-mapping') {
    return _enumEvidenceValue(raw, _toneMappingEvidenceValues);
  }
  if (key == 'options/gamut-mapping-mode') {
    return _enumEvidenceValue(raw, _gamutMappingEvidenceValues);
  }
  return _boundedPositiveEvidenceNumber(raw);
}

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

String _notPresentedFailure({
  required IosLayerEvidence? layer,
  required String currentVo,
  required String voConfiguredRaw,
}) {
  if (layer == null) return '原生视频图层未绑定';
  final boundsInvalid =
      (layer.boundsWidth != null && layer.boundsWidth! <= 0) ||
      (layer.boundsHeight != null && layer.boundsHeight! <= 0);
  final drawableInvalid =
      (layer.drawableWidth != null && layer.drawableWidth! <= 0) ||
      (layer.drawableHeight != null && layer.drawableHeight! <= 0);
  if (!layer.inWindow || boundsInvalid || drawableInvalid) {
    final details = <String>[
      if (layer.boundsWidth != null || layer.boundsHeight != null)
        'bounds ${_formatMetric(layer.boundsWidth)}×${_formatMetric(layer.boundsHeight)}',
      if (layer.drawableWidth != null || layer.drawableHeight != null)
        'drawable ${_formatMetric(layer.drawableWidth)}×${_formatMetric(layer.drawableHeight)}',
    ];
    return '原生视频图层不在窗口或尺寸无效'
        '${details.isEmpty ? '' : '（${details.join('，')}）'}';
  }
  if (currentVo != 'gpu-next') {
    return 'VO 未就绪(current-vo=${currentVo.isEmpty ? "未确认" : currentVo})';
  }
  if (voConfiguredRaw != 'yes') {
    return '视频输出未配置'
        '(vo-configured=${voConfiguredRaw.isEmpty ? "未确认" : voConfiguredRaw})';
  }
  final acquired = layer.drawableAcquiredCount;
  final nilCount = layer.drawableNilCount;
  final presentedCallbacks = layer.presentedCallbackCount;
  final dropped = layer.droppedCallbackCount;
  if (acquired != null && acquired > 0) {
    if (presentedCallbacks == null || presentedCallbacks == 0) {
      final extras = <String>[
        if (nilCount != null && nilCount > 0) 'drawable nil=$nilCount次',
        if (layer.drawableLiveCount != null)
          '存活 drawable=${layer.drawableLiveCount}次',
        if (layer.staleCallbackCount != null && layer.staleCallbackCount! > 0)
          '陈旧回调=${layer.staleCallbackCount}次',
        if (layer.presentationSource != null)
          '呈现来源=${layer.presentationSource}',
        if (dropped != null && dropped > 0) '丢弃回调=$dropped次',
      ];
      return '已获取 drawable($acquired次)但未收到呈现回调'
          '${extras.isEmpty ? '' : '（${extras.join('，')}）'}';
    }
    final extras = <String>[
      '呈现回调=$presentedCallbacks次',
      if (dropped != null) '丢弃回调=$dropped次',
    ];
    return '已获取 drawable($acquired次)但当前帧未呈现'
        '（${extras.join('，')}）';
  }
  if (nilCount != null && nilCount > 0) {
    return '尚未获取 drawable(nil=$nilCount次)';
  }
  if (acquired != null) {
    return '尚未获取 drawable(获取=$acquired次'
        '${nilCount != null ? '，nil=$nilCount次' : ''})';
  }
  return '尚未呈现可确认的视频帧（未收到呈现回调）';
}

Map<String, String> _readColorEvidence(NativePlayer player) {
  final evidence = <String, String>{};
  for (final key in _colorEvidenceKeys) {
    try {
      final value = _colorEvidenceValue(key, player.getProperty(key));
      if (value != null) evidence[key] = value;
    } on Object {
      // 旧版输出可能没有某一项可选属性。
    }
  }
  return evidence;
}

/// Decide whether the currently bound iOS output is safe to reveal. All
/// evidence comes from mpv's current properties and the native layer report;
/// missing evidence stays unknown instead of being treated as success.
IosOutputEvaluation evaluateIosOutput(
  NativePlayer player,
  IosLayerEvidence? layer, {
  DolbyPlayback? mode,
  Map<String, String>? colorSample,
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
  final voConfiguredRaw = read('vo-configured');
  final configured = voConfiguredRaw == 'yes';
  final playbackEvidence = <String, String>{};
  for (final key in _playbackEvidenceKeys) {
    final raw = read(key);
    final value = _yesNoPlaybackEvidenceKeys.contains(key)
        ? _enumEvidenceValue(raw, _yesNoEvidenceValues)
        : _playbackEvidenceValue(raw);
    if (value != null) playbackEvidence[key] = value;
  }
  final colorEvidence = colorSample ?? _readColorEvidence(player);
  final dolbyDynamic = mode != null && !mode.useBaseLayer;
  var dynamicStatus = dolbyDynamic
      ? IosReshapingStatus.unchecked
      : IosReshapingStatus.notApplicable;
  // I/P/B is optional decoder metadata. Only the native presented boolean is
  // the frame evidence, even for VideoToolbox; drawable acquisition counts or
  // timestamp counters never substitute for it.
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
    IosReshapingStatus? reshapingStatus,
    bool hardwareRejected = false,
  }) {
    final status = reshapingStatus ?? dynamicStatus;
    return IosOutputEvaluation(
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
      sourceHwPixelFormat: sourceHwPixelFormat,
      filterHwPixelFormat: filterHwPixelFormat,
      sourceColormatrix: sourceColormatrix,
      filterColormatrix: filterColormatrix,
      currentVo: currentVo,
      voConfigured: configured,
      sourceBitDepth: sourceBits,
      filterBitDepth: filterBits,
      layer: layer,
      reshapingStatus: status,
      hardwareBitDepthRejected: hardwareRejected,
      playbackEvidence: playbackEvidence,
      colorEvidence: colorEvidence,
    );
  }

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

  // Track a measured precision loss even when the same frame never reaches
  // the screen. A presentation timeout alone must not trigger software decode.
  if (!presented) {
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      hardwareRejected:
          expectHdr &&
          decoder?.contains('videotoolbox') == true &&
          ((sourceBits != null && sourceBits < 10) ||
              (filterBits != null && filterBits < 10)),
      failure: _notPresentedFailure(
        layer: layer,
        currentVo: currentVo,
        voConfiguredRaw: voConfiguredRaw,
      ),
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
  // software decoder (hwdec-current=no) is also acceptable when its output
  // stays 10-bit-or-more. Requesting a format is never proof by itself.
  if (decoder.contains('videotoolbox')) {
    final hwFormat = sourceHwPixelFormat ?? sourcePixelFormat;
    final hwBits = pixelFormatBitDepth(hwFormat);
    if (hwBits != null && hwBits < 10) {
      return result(
        safe: false,
        fatal: true,
        confirmed: ConfirmedOutput.unknown,
        failure: 'VideoToolbox 输出 $hwFormat 不是 10 位，已拒绝有损转换',
        hardwareRejected: true,
      );
    }
  }
  if (sourceBits != null && sourceBits < 10) {
    return result(
      safe: false,
      fatal: true,
      confirmed: ConfirmedOutput.unknown,
      failure: '解码后色深为 $sourceBits 位，已拒绝有损转换',
      hardwareRejected: decoder.contains('videotoolbox'),
    );
  }
  if (filterBits != null && filterBits < 10) {
    return result(
      safe: false,
      fatal: true,
      confirmed: ConfirmedOutput.unknown,
      failure: '滤镜后色深为 $filterBits 位，已拒绝有损转换',
      hardwareRejected: decoder.contains('videotoolbox'),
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

  if (dolbyDynamic) {
    // The initialization segment's RPU flag only selected this candidate.
    // Reveal requires the current frame to retain the DV matrix through the
    // filter chain and a fresh libplacebo reshaping pass.
    if (sourceColormatrix != 'dolbyvision' ||
        filterColormatrix != 'dolbyvision') {
      dynamicStatus = IosReshapingStatus.unconfirmed;
      return result(
        safe: false,
        fatal: false,
        confirmed: ConfirmedOutput.unknown,
        failure:
            '杜比视界信号在滤镜后未保留'
            '（源 ${sourceColormatrix ?? "未确认"}，'
            '滤镜后 ${filterColormatrix ?? "未确认"}）',
      );
    }
    if (!_hasReshapingPass(player)) {
      dynamicStatus = IosReshapingStatus.unconfirmed;
      return result(
        safe: false,
        fatal: false,
        confirmed: ConfirmedOutput.unknown,
        failure: '未确认杜比视界动态重塑',
      );
    }
    dynamicStatus = IosReshapingStatus.verified;
  } else if (mode != null && mode.useBaseLayer) {
    // A compatible layer must prove its real post-filter transfer function and
    // that Dolby Vision processing was actually disabled (plain BT.2020-NCL
    // matrix, not the DV matrix). Never fabricate a base-layer signal.
    if (filterColormatrix == 'dolbyvision') {
      return result(
        safe: false,
        fatal: false,
        confirmed: ConfirmedOutput.unknown,
        failure:
            '杜比视界兼容层仍保留杜比视界矩阵，信号与预期不符'
            '（需 ${mode.transfer}/bt.2020-ncl，'
            '实际 ${filterGamma ?? "未确认"}/$filterColormatrix）',
      );
    }
    if (filterGamma != mode.transfer || filterColormatrix != 'bt.2020-ncl') {
      return result(
        safe: false,
        fatal: false,
        confirmed: ConfirmedOutput.unknown,
        failure:
            '杜比视界兼容层信号与预期不符'
            '（需 ${mode.transfer}/bt.2020-ncl，'
            '实际 ${filterGamma ?? "未确认"}/'
            '${filterColormatrix ?? "未确认"}）',
      );
    }
  }

  if (targetPrimaries != 'bt.2020' || !targetHdr) {
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      failure: '渲染目标不是 HDR BT.2020',
    );
  }

  if (!layer.inWindow) {
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      failure: '原生视频图层不在窗口内',
    );
  }
  if (!layer.highPrecision) {
    return result(
      safe: false,
      fatal: true,
      confirmed: ConfirmedOutput.unknown,
      failure: '图层像素格式 ${layer.pixelFormat ?? "未知"} 不是 10 位以上',
    );
  }
  if (!layer.wantsExtendedDynamicRangeContent) {
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      failure: '图层未启用扩展动态范围（EDR）',
    );
  }
  if (layer.potentialHeadroom == null || layer.potentialHeadroom! <= 1) {
    return result(
      safe: false,
      fatal: false,
      confirmed: ConfirmedOutput.unknown,
      failure: '当前屏幕 EDR 余量未确认',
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
    );
  }

  final ConfirmedOutput confirmed;
  if (dolbyDynamic && dynamicStatus == IosReshapingStatus.verified) {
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
  );
}

/// One native view and one initialized, video-disabled mpv player.
/// Never attach alongside a texture controller. Detach before replacing either.
final class IosHdrSurface {
  IosHdrSurface(this._player, {required this.onError});

  static const _mapping = IosHdrMapping();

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
  ///
  /// Request P010 only for VideoToolbox. Measured precision is checked separately.
  /// [vf] is applied in the same pre-output option list so Dolby Vision
  /// filter timing is in place before `vid=auto` enables the output.
  Future<bool> attach(
    int viewId, {
    required String? hwdec,
    String? vf,
  }) async {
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
      final effectiveHwdec = hwdecOption(hwdec);
      final effectiveVf = vf?.trim();
      await _channel
          .invokeMethod<void>('attach', {
            'handle': handle,
            'viewId': viewId,
            'options': [
              ['gpu-api', 'vulkan'],
              ['gpu-context', 'moltenvk'],
              ['target-colorspace-hint', 'yes'],
              ..._mapping.options,
              ['hwdec', effectiveHwdec],
              if (effectiveHwdec.contains('videotoolbox'))
                ['hwdec-image-format', 'p010'],
              if (effectiveVf != null && effectiveVf.isNotEmpty)
                ['vf', effectiveVf],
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

  // 同一次采样用于设置图层元数据与报告，避免重复查询 mpv。
  Future<({IosLayerEvidence layer, Map<String, String> colors})?>
  inspect() async {
    if (_cancelled || _handle == null) return null;
    final colors = _readColorEvidence(_player);
    final mapping = _mapping.metadataArguments(colors);
    try {
      final raw = await _channel
          .invokeMapMethod<String, Object?>('outputEvidence', {
            'handle': _handle,
            ...mapping,
          })
          .timeout(_timeout);
      if (_cancelled) return null;
      final layer = IosLayerEvidence.fromMap(raw);
      colors['mapping'] = _mapping.useMpv ? 'mpv' : 'system';
      if (layer.metadataMode == 'system-pq' &&
          mapping['peakSource'] is String) {
        colors['peakSource'] = mapping['peakSource']! as String;
      }
      return (layer: layer, colors: colors);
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
