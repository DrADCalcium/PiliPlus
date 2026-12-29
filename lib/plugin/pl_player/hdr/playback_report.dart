import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/backend_feature_bounds.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/diagnostics_sanitizer.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/recovery_ledger.dart';

String? _cleanReportText(String? value, {int max = 160}) {
  if (value == null) return null;
  final cleaned = DiagnosticsSanitizer.sanitize(value)
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (cleaned.isEmpty) return null;
  return cleaned.length > max ? '${cleaned.substring(0, max)}…' : cleaned;
}

String _addressPhaseLabel(RecoveryAddressPhase phase) => switch (phase) {
  RecoveryAddressPhase.initial => '初始地址',
  RecoveryAddressPhase.backup => '备用地址',
  RecoveryAddressPhase.renewed => '续期地址',
};

/// 统一播放报告中的回退原因分类。
enum PlaybackFallbackReason {
  sourceUnavailable('片源不可用', 'sourceUnavailable'),
  invalidContainer('封装或分片校验失败', 'invalidContainer'),
  profileUnsupported('Profile 或格式不受支持', 'profileUnsupported'),
  surfaceRejected('画面宿主或图层被拒绝', 'surfaceRejected'),
  outputTimeout('画面输出启动超时', 'outputTimeout'),
  displayChanged('显示模式或屏幕已变化', 'displayChanged'),
  userForcedSdr('用户强制 SDR', 'userForcedSdr');

  const PlaybackFallbackReason(this.label, this.code);

  final String label;
  final String code;
}

/// 一条带证据说明的回退记录。说明文本在采集和输出时都会脱敏。
final class PlaybackReportReason {
  const PlaybackReportReason(this.reason, {this.detail});

  final PlaybackFallbackReason reason;
  final String? detail;

  String get displayText {
    final cleaned = _cleanReportText(detail);
    final detailText = cleaned == null ? '' : '：$cleaned';
    return '${reason.label}（${reason.code}）$detailText';
  }

  String get exportText {
    final cleaned = _cleanReportText(detail);
    final detailText = cleaned == null ? '' : ' · $cleaned';
    return '${reason.code}（${reason.label}）$detailText';
  }
}

/// 失败发生阶段，用于在报告中区分启动、运行、超时和续期失败。
enum PlaybackAttemptStage {
  startup('启动期', 'startup'),
  runtime('运行期', 'runtime'),
  timeout('超时', 'timeout'),
  renewal('地址续期', 'renewal');

  const PlaybackAttemptStage(this.label, this.code);

  final String label;
  final String code;
}

/// 一次失败尝试的受限记录。
///
/// 只保存尝试编号、失败类型枚举、输出枚举和脱敏后的受限文本，不保存
/// 原始地址、查询参数、凭据、用户标识、原始异常或本机私有路径。
final class PlaybackFailedAttempt {
  const PlaybackFailedAttempt({
    required this.attemptNumber,
    required this.fallbackReason,
    required this.stage,
    this.failure,
    this.addressPhase = RecoveryAddressPhase.initial,
    this.backend,
    this.outputKind,
    this.candidateLabel,
    this.detail,
  });

  final int attemptNumber;
  final RecoveryFailure? failure;
  final PlaybackFallbackReason fallbackReason;
  final PlaybackAttemptStage stage;
  final RecoveryAddressPhase addressPhase;
  final PlaybackBackend? backend;
  final VideoOutputKind? outputKind;
  final String? candidateLabel;
  final String? detail;

  String get displayText {
    final cleaned = _cleanReportText(detail);
    final detailText = cleaned == null ? '' : '：$cleaned';
    final label = _cleanReportText(candidateLabel, max: 80);
    return '尝试 $attemptNumber · ${stage.label}（${stage.code}） · '
        '${_addressPhaseLabel(addressPhase)} · '
        '类型 ${failure?.name ?? '未确认'}/${fallbackReason.code}'
        '（${fallbackReason.label}） · '
        '后端 ${backend?.label ?? '未确认'} · '
        '输出 ${PlaybackReport._outputKindLabel(outputKind)} · '
        '候选 ${label ?? '未确认'}$detailText';
  }

  String get exportText {
    final cleaned = _cleanReportText(detail);
    final detailText = cleaned == null ? '' : ' · 原因 $cleaned';
    final label = _cleanReportText(candidateLabel, max: 80);
    return '尝试 $attemptNumber · 阶段 ${stage.code}（${stage.label}） · '
        '地址 ${addressPhase.name}（${_addressPhaseLabel(addressPhase)}） · '
        '后端 ${backend?.label ?? '未确认'} · '
        '输出 ${PlaybackReport._outputKindLabel(outputKind)} · '
        '失败类型 ${failure?.name ?? '未确认'} · '
        '回退分类 ${fallbackReason.code}（${fallbackReason.label}） · '
        '候选 ${label ?? '未确认'}$detailText';
  }
}

/// 同一在线恢复上下文共享的报告活状态。
///
/// 同一上下文内延续尝试编号、失败尝试、回退原因和单次打开单调时钟；
/// 新内容、新选择或受控验证必须使用新实例隔离。打开耗时只在成功或最终
/// 失败时冻结，不回退计入播放时长。文本在进入上下文时统一脱敏并截断。
final class PlaybackReportContext {
  PlaybackReportContext({
    required this.sessionId,
    this.requestedQuality,
    this.selectedQuality,
  }) : _openWatch = Stopwatch()..start();

  static const int maxFailedAttempts = 8;
  static const int maxFallbackReasons = 8;

  final int sessionId;
  final int? requestedQuality;
  /// Selection at open time, before AVPlayer has decoded or displayed a frame.
  final int? selectedQuality;
  final Stopwatch _openWatch;
  int? _openDurationMs;
  int _attemptSequence = 0;
  int? _activeAttemptNumber;
  PlaybackBackend? _activeBackend;
  VideoOutputKind? _activeOutputKind;
  String? _activeCandidateLabel;
  RecoveryAddressPhase _activeAddressPhase = RecoveryAddressPhase.initial;
  final List<PlaybackFailedAttempt> _failedAttempts = [];
  final List<PlaybackReportReason> _fallbackReasons = [];
  String? _latestFailure;
  String? lastOutputEvidence;

  int? get activeAttemptNumber => _activeAttemptNumber;
  int? get openDurationMs => _openDurationMs;
  PlaybackBackend? get activeBackend => _activeBackend;
  VideoOutputKind? get activeOutputKind => _activeOutputKind;
  String? get activeCandidateLabel => _activeCandidateLabel;
  RecoveryAddressPhase get activeAddressPhase => _activeAddressPhase;
  List<PlaybackFailedAttempt> get failedAttempts =>
      List.unmodifiable(_failedAttempts);
  List<PlaybackReportReason> get fallbackReasons =>
      List.unmodifiable(_fallbackReasons);
  String? get latestFailure => _latestFailure;
  PlaybackFailedAttempt? get lastFailedAttempt =>
      _failedAttempts.isEmpty ? null : _failedAttempts.last;

  int beginAttempt({
    PlaybackBackend? backend,
    VideoOutputKind? outputKind,
    String? candidateLabel,
    RecoveryAddressPhase addressPhase = RecoveryAddressPhase.initial,
  }) {
    _attemptSequence++;
    _activeAttemptNumber = _attemptSequence;
    _activeBackend = backend;
    _activeOutputKind = outputKind;
    _activeCandidateLabel = _cleanReportText(candidateLabel, max: 80);
    _activeAddressPhase = addressPhase;
    return _attemptSequence;
  }

  void updateActiveAttempt({
    PlaybackBackend? backend,
    VideoOutputKind? outputKind,
    String? candidateLabel,
    RecoveryAddressPhase? addressPhase,
  }) {
    if (backend != null) _activeBackend = backend;
    if (outputKind != null) _activeOutputKind = outputKind;
    if (candidateLabel != null) {
      final cleaned = _cleanReportText(candidateLabel, max: 80);
      if (cleaned != null) _activeCandidateLabel = cleaned;
    }
    if (addressPhase != null) _activeAddressPhase = addressPhase;
  }

  void recordFailure(PlaybackFailedAttempt failure) {
    final active = _activeAttemptNumber;
    if (active != null && failure.attemptNumber != active) return;
    if (_failedAttempts.any((e) => e.attemptNumber == failure.attemptNumber)) {
      return;
    }
    final sanitized = PlaybackFailedAttempt(
      attemptNumber: failure.attemptNumber,
      failure: failure.failure,
      fallbackReason: failure.fallbackReason,
      stage: failure.stage,
      addressPhase: failure.addressPhase,
      backend: failure.backend,
      outputKind: failure.outputKind,
      candidateLabel:
          _cleanReportText(failure.candidateLabel, max: 80) ??
          _activeCandidateLabel,
      detail: _cleanReportText(failure.detail),
    );
    _failedAttempts.add(sanitized);
    while (_failedAttempts.length > maxFailedAttempts) {
      _failedAttempts.removeAt(0);
    }
    recordFallback(sanitized.fallbackReason, detail: sanitized.detail);
    final detail = sanitized.detail;
    if (detail != null) _latestFailure = detail;
  }

  void recordFallback(PlaybackFallbackReason reason, {String? detail}) {
    final cleaned = _cleanReportText(detail);
    _fallbackReasons.removeWhere((e) => e.reason == reason);
    _fallbackReasons.add(PlaybackReportReason(reason, detail: cleaned));
    while (_fallbackReasons.length > maxFallbackReasons) {
      _fallbackReasons.removeAt(0);
    }
  }

  void recordLatestFailure(String? detail) {
    final cleaned = _cleanReportText(detail);
    if (cleaned != null) _latestFailure = cleaned;
  }

  void freezeOpenDuration() {
    if (_openDurationMs != null) return;
    _openWatch.stop();
    _openDurationMs = _openWatch.elapsedMilliseconds;
  }

  void restartOpenTimer() {
    _openWatch
      ..reset()
      ..start();
    _openDurationMs = null;
  }
}

/// 一次播放尝试的统一只读报告。
///
/// 报告只使用白名单字段记录请求与实际轨道、源格式与杜比视界配置、
/// 后端/图层/颜色处理、证据来源、已确认与未确认输出、显示余量、
/// 回退原因以及画中画和受限能力。所有对外文本都经过
/// [DiagnosticsSanitizer] 兜底清理，不包含地址、查询参数、签名、
/// 凭据、Cookie、用户标识或本机私有路径；系统播放就绪、资格判断和
/// 编码声明都不会被表述为原生杜比视界生效。
final class PlaybackReport {
  const PlaybackReport({
    required this.sessionId,
    required this.attemptNumber,
    this.backend = PlaybackBackend.none,
    this.outputKind,
    this.outputStage,
    this.verification = false,
    this.localPlayback = false,
    this.live = false,
    this.audioOnly = false,
    this.verificationInputLabel,
    this.requestedQuality,
    this.actualQuality,
    this.actualCodec,
    this.sourceFormat,
    this.container,
    this.sourceEvidence,
    this.dolbyVision = false,
    this.dolbyProfileLabel,
    this.dolbyLevel,
    this.dolbyCompatibility,
    this.dolbyBaseLayer,
    this.dvConfigSummary,
    this.transferLabel,
    this.sourceBitDepth,
    this.colorProcessing,
    this.dynamicMetadataStatus,
    this.confirmedOutput = ConfirmedOutput.unknown,
    this.outputConfirmed = false,
    this.hdrConfirmed,
    this.sourceColor,
    this.filterColor,
    this.targetColor,
    this.decoder,
    this.layerSummary,
    this.framePresented,
    this.reshapingVerified,
    this.displaySummary = '未确认',
    this.displayHeadroom = '未确认',
    this.failureSummary,
    this.finalCandidateLabel,
    this.openDurationMs,
    this.failedAttempts = const [],
    this.fallbackReasons = const [],
    this.unconfirmedItems = const [],
    this.pipSummary = '未确认',
    this.pipActive = false,
    this.pipHolding = false,
    this.restrictedCapabilities = const [],
    this.capabilitySummary = const [],
    this.evidenceSources = const [],
    this.decisionLines = const [],
    this.notes = const [],
  });

  final int sessionId;
  final int attemptNumber;
  final PlaybackBackend backend;
  final VideoOutputKind? outputKind;
  final OutputStage? outputStage;

  /// 受控验证会话（包括本地单文件与在线双轨受控验证）。
  final bool verification;

  /// 本地文件验证输入；不包含本地路径。
  final bool localPlayback;

  final bool live;
  final bool audioOnly;
  final String? verificationInputLabel;

  /// 请求画质档位与实际画质档位。
  final int? requestedQuality;
  final int? actualQuality;

  final String? actualCodec;
  final String? sourceFormat;
  final String? container;
  final String? sourceEvidence;

  final bool? dolbyVision;
  final String? dolbyProfileLabel;
  final int? dolbyLevel;
  final String? dolbyCompatibility;
  final String? dolbyBaseLayer;
  final String? dvConfigSummary;
  final String? transferLabel;
  final int? sourceBitDepth;

  final String? colorProcessing;
  final String? dynamicMetadataStatus;

  final ConfirmedOutput confirmedOutput;
  final bool outputConfirmed;
  final bool? hdrConfirmed;
  final String? sourceColor;
  final String? filterColor;
  final String? targetColor;
  final String? decoder;
  final String? layerSummary;
  final bool? framePresented;
  final bool? reshapingVerified;

  final String displaySummary;
  final String displayHeadroom;
  final String? failureSummary;

  /// 最终尝试的候选名称；没有数据时为 null，对外显示“未确认”。
  final String? finalCandidateLabel;

  /// 单次打开耗时。由单调时钟在打开成功或失败时冻结；null 表示未确认。
  final int? openDurationMs;

  /// 同一在线恢复上下文中已失败尝试的有界记录。
  final List<PlaybackFailedAttempt> failedAttempts;

  final List<PlaybackReportReason> fallbackReasons;
  final List<String> unconfirmedItems;

  final String pipSummary;
  final bool pipActive;
  final bool pipHolding;

  final List<String> restrictedCapabilities;
  final List<String> capabilitySummary;
  final List<String> evidenceSources;
  final List<String> decisionLines;
  final List<String> notes;

  String get backendLabel => switch (backend) {
    PlaybackBackend.none => '无视频输出',
    PlaybackBackend.texture => 'mpv 普通纹理输出',
    PlaybackBackend.iosMpvSdr => 'iOS mpv SDR 原生图层',
    PlaybackBackend.windowsNative => 'Windows 原生 D3D11 输出（mpv）',
    PlaybackBackend.iosMpvEdr => 'iOS mpv EDR 原生图层',
    PlaybackBackend.avPlayerFormal => dolbyVision == true
        ? 'AVPlayer 正式系统播放（DV 处理未确认）'
        : 'AVPlayer 正式系统播放（实际显示待验证）',
    PlaybackBackend.avPlayerVerification => 'AVPlayer 受控验证（不代表已验证）',
  };

  String get modeLabel {
    final flags = <String>[
      if (verification) '受控验证',
      if (localPlayback) '本地输入',
      if (live) '直播',
      if (audioOnly) '纯音频',
    ];
    if (flags.isEmpty) return '普通播放';
    return flags.join(' · ');
  }

  String get openDurationText {
    final ms = openDurationMs;
    if (ms == null) return '未确认';
    return '$ms ms（单调时钟，已冻结，不含播放时长）';
  }

  String get finalCandidateText {
    final cleaned = finalCandidateLabel == null
        ? null
        : DiagnosticsSanitizer.sanitize(finalCandidateLabel!).trim();
    return cleaned == null || cleaned.isEmpty ? '未确认' : cleaned;
  }

  /// 面向播放信息面板的简洁安全文本。
  String toDisplayText() {
    final lines = <String>[
      '会话 $sessionId · 尝试 $attemptNumber · $modeLabel',
      '后端 $backendLabel'
          '${outputKind == null ? '' : ' · 输出 ${_outputKindLabel(outputKind!)}'}'
          '${outputStage == null ? '' : ' · 阶段 ${_stageLabel(outputStage!)}'}',
      '最终候选 $finalCandidateText',
      '打开耗时 $openDurationText',
      if (verificationInputLabel != null)
        '验证输入 ${verificationInputLabel!}（不含路径）',
      if (verification && decisionLines.isNotEmpty)
        '验证记录 ${decisionLines.take(2).join('；')}',
      '轨道 请求 ${_qualityText(requestedQuality)} → 实际 ${_qualityText(actualQuality)}'
          '${actualCodec == null ? '' : ' · 编码 $actualCodec'}',
      if (sourceFormat != null || container != null || transferLabel != null)
        '源格式 ${[
          ?sourceFormat,
          ?container,
          if (transferLabel != null) '传递函数 $transferLabel',
        ].join(' · ')}',
      if (dolbyVision == true)
        '杜比视界 Profile ${dolbyProfileLabel ?? '未确认'} · '
            'Level ${dolbyLevel ?? '未确认'} · '
            '兼容性 ${dolbyCompatibility ?? '未确认'} · '
            '基础层 ${dolbyBaseLayer ?? '未确认'}',
      '颜色处理 ${colorProcessing ?? '未确认'}',
      '动态元数据 ${dynamicMetadataStatus ?? '未确认'}',
      '已确认输出 ${_confirmedText()}',
      '显示 $displaySummary${displayHeadroom == '未确认' ? '' : ' · $displayHeadroom'}',
      if (failedAttempts.isNotEmpty)
        '失败尝试 ${failedAttempts.map((e) => e.displayText).join('；')}',
      if (fallbackReasons.isNotEmpty)
        '回退原因 ${fallbackReasons.map((e) => e.displayText).join('；')}',
      if (failureSummary != null) '失败证据 $failureSummary',
      if (unconfirmedItems.isNotEmpty) '未确认项 ${unconfirmedItems.join('；')}',
      '画中画 $pipSummary',
      if (restrictedCapabilities.isNotEmpty)
        '受限能力 ${restrictedCapabilities.join('；')}',
    ];
    return DiagnosticsSanitizer.sanitize(lines.join('\n')).trim();
  }

  /// 面向复制诊断的完整安全文本。
  String toExportText() {
    final lines = <String>[
      '播放报告（可复制诊断）',
      '会话 $sessionId · 尝试 $attemptNumber · 模式 $modeLabel',
      '后端 $backendLabel · 输出 ${_outputKindLabel(outputKind)} · '
          '阶段 ${_stageLabel(outputStage)}',
      '最终候选 $finalCandidateText',
      '单次打开耗时 $openDurationText',
      '受控验证 ${_flag(verification)} · 本地输入 ${_flag(localPlayback)} · '
          '直播 ${_flag(live)} · 纯音频 ${_flag(audioOnly)}',
      if (verificationInputLabel != null)
        '验证输入 ${verificationInputLabel!}（不含路径）',
      '请求档位 ${_qualityText(requestedQuality)} · '
          '实际档位 ${_qualityText(actualQuality)}',
      '编码 ${actualCodec ?? '未确认'} · 格式 ${sourceFormat ?? '未确认'} · '
          '容器 ${container ?? '未确认'}',
      '源信息证据 ${sourceEvidence ?? '未确认'}',
      '杜比视界 ${_flag(dolbyVision)} · '
          'Profile ${dolbyProfileLabel ?? '未确认'} · '
          'Level ${dolbyLevel ?? '未确认'} · '
          '兼容性 ${dolbyCompatibility ?? '未确认'} · '
          '基础层 ${dolbyBaseLayer ?? '未确认'}',
      'DV 配置 ${dvConfigSummary ?? (dolbyVision == false ? '不适用' : '未确认')}',
      '传递函数 ${transferLabel ?? '未确认'} · 源色深 ${sourceBitDepth == null ? '未确认' : '$sourceBitDepth bit'}',
      '颜色处理 ${colorProcessing ?? '未确认'}',
      '动态元数据 ${dynamicMetadataStatus ?? '未确认'}',
      '已确认输出 ${confirmedOutput.label} · 安全输出 ${_flag(outputConfirmed)} · '
          'HDR 确认 ${_flag(hdrConfirmed)}',
      '源色彩 ${sourceColor ?? '未确认'}',
      '滤镜后色彩 ${filterColor ?? '未确认'}',
      '目标色彩 ${targetColor ?? '未确认'}',
      '解码器 ${decoder ?? '未确认'}',
      '图层 ${layerSummary ?? '未确认'} · 首帧 ${_flag(framePresented)} · '
          '动态重塑 ${_flag(reshapingVerified)}',
      '显示能力 $displaySummary',
      '显示余量 $displayHeadroom',
      '失败尝试 ${failedAttempts.isEmpty ? '无' : ''}',
      if (failedAttempts.isNotEmpty)
        ...failedAttempts.map((e) => '- ${e.exportText}'),
      '回退原因 ${fallbackReasons.isEmpty ? '无' : fallbackReasons.map((e) => e.exportText).join('；')}',
      '失败证据 ${failureSummary ?? '无'}',
      '未确认项 ${unconfirmedItems.isEmpty ? '无' : unconfirmedItems.join('；')}',
      '画中画 $pipSummary · 已激活 ${_flag(pipActive)} · 保持 ${_flag(pipHolding)}',
      '受限能力 ${restrictedCapabilities.isEmpty ? '无' : restrictedCapabilities.join('；')}',
      '能力边界 ${capabilitySummary.isEmpty ? '未确认' : capabilitySummary.join(' · ')}',
      '证据来源 ${evidenceSources.isEmpty ? '未确认' : evidenceSources.join('；')}',
      if (decisionLines.isNotEmpty)
        '决策记录\n${decisionLines.map((e) => '- $e').join('\n')}',
      if (notes.isNotEmpty) '说明 ${notes.join('；')}',
      if (dolbyVision == false && actualQuality == 125)
        '系统播放就绪与编码声明不能确认实际显示动态范围。'
      else
        '安全说明 仅包含白名单字段并经过脱敏；系统播放就绪、资格判断和编码声明不等于原生杜比视界生效。',
    ];
    return DiagnosticsSanitizer.sanitize(lines.join('\n')).trim();
  }

  String _confirmedText() {
    if (confirmedOutput == ConfirmedOutput.unknown || !outputConfirmed) {
      return confirmedOutput == ConfirmedOutput.unknown
          ? '未确认'
          : '${confirmedOutput.label}（未确认安全输出）';
    }
    return confirmedOutput.label;
  }

  String _qualityText(int? code) {
    if (code == null) return '未确认';
    final quality = VideoQuality.fromCode(code);
    return '$code（${quality.desc}）';
  }

  static String _outputKindLabel(VideoOutputKind? kind) => switch (kind) {
    null => '未确认',
    VideoOutputKind.texture => 'Flutter 纹理',
    VideoOutputKind.windowsD3d11 => 'Windows D3D11 交换链',
    VideoOutputKind.iosEdr => 'iOS 原生 EDR 图层',
    VideoOutputKind.avPlayerLayer => 'AVPlayerLayer',
  };

  static String _stageLabel(OutputStage? stage) => switch (stage) {
    null => '未确认',
    OutputStage.detached => '未挂载',
    OutputStage.mounting => '挂载中',
    OutputStage.hostReady => '宿主就绪',
    OutputStage.attached => '已绑定',
    OutputStage.started => '输出已启动（不代表首帧）',
    OutputStage.firstFrame => '已收到首帧',
    OutputStage.failed => '失败',
  };

  static String _flag(bool? value) => switch (value) {
    true => '是',
    false => '否',
    null => '未确认',
  };
}
