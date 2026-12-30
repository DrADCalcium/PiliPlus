import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';

/// 播放恢复失败的分类。
///
/// 网络、地址过期、地址续期和分片一致性属于取流问题，不代表设备或格式不支持。解码、
/// 封装、输出和显示属于候选组合本身的问题。两类问题分开计数，互不覆盖。
enum RecoveryFailure {
  network,
  expired,
  renewal,
  integrity,
  decode,
  container,
  output,
  display;

  bool get isTransport =>
      this == RecoveryFailure.network ||
      this == RecoveryFailure.expired ||
      this == RecoveryFailure.renewal ||
      this == RecoveryFailure.integrity;

  bool get isFormat => !isTransport;

  static RecoveryFailure fromDash(DashFailureKind kind, int? statusCode) =>
      switch (kind) {
        DashFailureKind.renewalFailed => .renewal,
        DashFailureKind.contentMismatch => .integrity,
        DashFailureKind.upstreamStatus when statusCode == 416 => .integrity,
        DashFailureKind.upstreamStatus
            when const {401, 403, 404, 410}.contains(statusCode) =>
          .expired,
        DashFailureKind.resource => .container,
        DashFailureKind.upstreamStatus ||
        DashFailureKind.invalidResponse ||
        DashFailureKind.requestInvalid ||
        DashFailureKind.upstreamTimeout ||
        DashFailureKind.upstreamUnavailable ||
        DashFailureKind.limit ||
        DashFailureKind.localServer ||
        DashFailureKind.closed ||
        DashFailureKind.cancelled => .network,
      };

  String get message => switch (this) {
    RecoveryFailure.network => '网络不可用，播放地址无法连接',
    RecoveryFailure.expired => '播放地址已过期',
    RecoveryFailure.renewal => '播放地址续期失败或权限不足',
    RecoveryFailure.integrity => '分片内容校验失败',
    RecoveryFailure.decode => '当前设备无法解码该视频轨道',
    RecoveryFailure.container => '音视频封装或分片校验失败',
    RecoveryFailure.output => '视频输出启动失败',
    RecoveryFailure.display => '未能确认画面色彩输出',
  };
}

/// 一次失败回调后账本给出的下一步动作。
enum RecoveryAction {
  /// 回调来自旧会话、旧候选或旧尝试，已忽略且不会修改账本。
  stale,

  /// 同一候选切换到备用地址，不算新的候选尝试。
  switchBackupAddress,

  /// 同一轨道主动续期播放地址，整条轨道最多主动续期一次。
  refreshAddress,

  /// 淘汰当前失败组合，尝试回退链中的下一个候选项。
  nextCandidate,

  /// 已停止自动恢复，只能显式重试、换画质或等待有效能力变化。
  exhausted,
}

/// 同一候选尝试中地址所处的阶段。
enum RecoveryAddressPhase { initial, backup, renewed }

/// 轨道身份。
///
/// 同一画质可能对应多种编码，因此不能只用画质 ID；音视频组合也必须进入
/// 标识，避免只换音轨时错误复用视频轨的失败记录。
class RecoveryTrack {
  const RecoveryTrack({
    required this.videoTrackId,
    required this.videoCodec,
    this.videoCodeId = '',
    this.audioTrackId = '',
    this.audioCodec = '',
  });

  factory RecoveryTrack.fromCandidate(
    PlaybackCandidate candidate, {
    String audioTrackId = '',
    String audioCodec = '',
  }) {
    final video = candidate.track?.video;
    return RecoveryTrack(
      videoTrackId: video == null ? 'none' : '${video.id}',
      videoCodec: (video?.codecs ?? '').trim().toLowerCase(),
      videoCodeId: video?.codecid?.toString() ?? '',
      audioTrackId: audioTrackId.trim(),
      audioCodec: audioCodec.trim().toLowerCase(),
    );
  }

  final String videoTrackId;
  final String videoCodec;
  final String videoCodeId;
  final String audioTrackId;
  final String audioCodec;

  @override
  bool operator ==(Object other) =>
      other is RecoveryTrack &&
      other.videoTrackId == videoTrackId &&
      other.videoCodec == videoCodec &&
      other.videoCodeId == videoCodeId &&
      other.audioTrackId == audioTrackId &&
      other.audioCodec == audioCodec;

  @override
  int get hashCode => Object.hash(
    videoTrackId,
    videoCodec,
    videoCodeId,
    audioTrackId,
    audioCodec,
  );
}

/// 账本使用的候选项。
///
/// 复用现有 [PlaybackCandidate]，额外补齐音轨和颜色处理两个维度。这里只保存
/// 标识和展示名，不能传入真实播放地址、签名参数或凭据。
class RecoveryCandidate {
  const RecoveryCandidate({
    required this.playback,
    this.track,
    this.audioTrackId = '',
    this.audioCodec = '',
    this.colorProcessing,
    this.label,
  });

  factory RecoveryCandidate.fromPlayback(
    PlaybackCandidate playback, {
    RecoveryTrack? track,
    String audioTrackId = '',
    String audioCodec = '',
    String? colorProcessing,
    String? label,
  }) => RecoveryCandidate(
    playback: playback,
    track: track,
    audioTrackId: audioTrackId,
    audioCodec: audioCodec,
    colorProcessing: colorProcessing,
    label: label,
  );

  final PlaybackCandidate playback;
  final RecoveryTrack? track;
  final String audioTrackId;
  final String audioCodec;

  /// 颜色处理标识，例如色调映射或兼容层名称。为空时按杜比模式推导。
  final String? colorProcessing;

  /// 仅供界面显示的安全名称，不要放地址或令牌。
  final String? label;

  RecoveryTrack get resolvedTrack =>
      track ??
      RecoveryTrack.fromCandidate(
        playback,
        audioTrackId: audioTrackId,
        audioCodec: audioCodec,
      );

  String get resolvedColorProcessing {
    final explicit = colorProcessing?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return playback.dolbyMode?.name ?? 'default';
  }

  String get displayName {
    final explicit = label?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final dolby = playback.dolbyMode;
    if (dolby != null) return dolby.label;
    return switch (playback.output) {
      VideoOutputKind.texture => '普通纹理输出',
      VideoOutputKind.windowsD3d11 => 'Windows HDR 输出',
      VideoOutputKind.iosEdr => 'iOS EDR 输出',
      VideoOutputKind.avPlayerLayer => '系统原生输出',
    };
  }
}

/// 失败记录的组合标识：内容、轨道、内核、输出、颜色处理和能力版本。
class RecoveryKey {
  const RecoveryKey({
    required this.contentId,
    required this.track,
    required this.engine,
    required this.output,
    required this.colorProcessing,
    required this.capabilityVersion,
  });

  final String contentId;
  final RecoveryTrack track;
  final PlaybackEngine engine;
  final VideoOutputKind output;
  final String colorProcessing;
  final int capabilityVersion;

  @override
  bool operator ==(Object other) =>
      other is RecoveryKey &&
      other.contentId == contentId &&
      other.track == track &&
      other.engine == engine &&
      other.output == output &&
      other.colorProcessing == colorProcessing &&
      other.capabilityVersion == capabilityVersion;

  @override
  int get hashCode => Object.hash(
    contentId,
    track,
    engine,
    output,
    colorProcessing,
    capabilityVersion,
  );

  @override
  String toString() =>
      'RecoveryKey($contentId, ${track.videoTrackId}/${track.videoCodec}, '
      'audio=${track.audioTrackId}/${track.audioCodec}, ${engine.name}, '
      '${output.name}, $colorProcessing, v$capabilityVersion)';
}

/// 对外只读的尝试与失败快照，不包含任何地址或凭据。
class RecoveryRecordView {
  RecoveryRecordView({
    required this.key,
    required this.candidateAttempts,
    required this.addressAttempts,
    required Map<RecoveryFailure, int> failures,
    required this.lastFailure,
  }) : failures = Map.unmodifiable(failures);

  final RecoveryKey key;

  /// 进入该候选的次数。一次回退链内同一候选项最多一次。
  final int candidateAttempts;

  /// 同候选切换备用地址或续期地址的次数，与候选尝试分开计数。
  final int addressAttempts;

  final Map<RecoveryFailure, int> failures;
  final RecoveryFailure? lastFailure;

  /// 只有解码、封装、输出或显示失败会淘汰该组合；网络失败不会。
  bool get blocked => failures.keys.any((failure) => failure.isFormat);

  bool get attempted => candidateAttempts + addressAttempts > 0;
}

/// 一次候选尝试的凭据。所有异步回调都必须带回对应的凭据。
///
/// 初始化阶段由 [RecoveryLedger.startChain]、[RecoveryLedger.recordFailure]
/// 或 [RecoveryLedger.retry] 返回；首帧成功后必须改用
/// [RecoveryLedger.markStable] 返回的运行期凭据。旧初始化凭据随即失效，
/// 运行期凭据可继续用于 [RecoveryLedger.recordFailure] 和
/// [RecoveryLedger.cancel]。
class RecoveryTicket {
  const RecoveryTicket._({
    required this.key,
    required this.candidate,
    required this.attemptNumber,
    required this.addressPhase,
    required this._session,
    required this._chain,
    required this._attempt,
    this._stable = false,
  });

  final RecoveryKey key;
  final RecoveryCandidate candidate;
  final int attemptNumber;
  final RecoveryAddressPhase addressPhase;
  final int _session;
  final int _chain;
  final int _attempt;
  final bool _stable;
}

/// [RecoveryLedger.recordFailure] 的结果。
class RecoveryDecision {
  const RecoveryDecision._({
    required this.action,
    this.next,
    this.reason,
    this.downgradeNotice,
    this.terminal = false,
  });

  final RecoveryAction action;

  /// 下一步应使用的新尝试初始化凭据；[RecoveryAction.stale] 和耗尽时为空。
  /// 新尝试首帧成功后需再调用 [RecoveryLedger.markStable] 换取运行期凭据。
  final RecoveryTicket? next;

  /// 本次失败的原因说明。
  final String? reason;

  /// 仅在第一次自动降级时给出，界面最多提示一次。
  final String? downgradeNotice;

  final bool terminal;

  bool get accepted => action != RecoveryAction.stale;
}

/// 纯内存的播放恢复账本。
///
/// 账本按内容、轨道、内核、输出、颜色处理和能力版本记录尝试与失败，
/// 协调单回退链中的候选、同轨备用地址/续期、显式重试和旧异步回调失效。
/// 首帧成功后通过 [markStable] 将初始化凭据换成运行期凭据，以便运行中的
/// 网络、地址过期或格式失败继续走同一回退链；旧初始化凭据随即失效。
/// 不持久化，也不保存任何真实 URL、签名参数或凭据。
class RecoveryLedger {
  RecoveryLedger({
    int capabilityVersion = 0,
    this.maxTrackRenewals = 1,
    this.maxBackupSwitches = 1,
    this.maxCapabilityResets = 2,
    int capabilityStableObservations = 2,
    int maxRememberedKeys = 256,
  }) : assert(maxTrackRenewals >= 0),
       assert(maxBackupSwitches >= 0),
       assert(maxCapabilityResets >= 0),
       _capabilityVersion = capabilityVersion,
       _lastObservedCapabilityVersion = capabilityVersion,
       capabilityStableObservations = capabilityStableObservations < 1
           ? 1
           : capabilityStableObservations,
       maxRememberedKeys = maxRememberedKeys < 1 ? 1 : maxRememberedKeys;

  /// 同一轨道组合最多主动续期播放地址的次数，首版为一次。
  final int maxTrackRenewals;

  /// 同一轨道组合最多切换备用 CDN 地址的次数。
  final int maxBackupSwitches;

  /// 同一内容会话中，能力版本最多触发几次自动重算，防止能力抖动无限重试。
  final int maxCapabilityResets;

  /// 新能力版本连续出现多少次才视为稳定。
  final int capabilityStableObservations;

  /// 内存中最多保留多少条失败记录和轨道计数。
  final int maxRememberedKeys;

  String? _contentId;
  int _capabilityVersion;
  int _lastObservedCapabilityVersion;
  int? _pendingCapabilityVersion;
  int _pendingCapabilityCount = 0;
  int _capabilityResets = 0;

  int _session = 0;
  int _chain = 0;
  int _attemptSeq = 0;

  List<RecoveryCandidate> _candidates = const [];
  final Set<RecoveryKey> _chainTried = {};
  RecoveryTicket? _active;
  bool _terminal = false;
  String? _terminalReason;
  bool _downgradeNotified = false;

  final Map<RecoveryKey, _RecoveryRecord> _records = {};
  final Map<_TrackScope, int> _renewals = {};
  final Map<_TrackScope, int> _addressSwitches = {};

  String? get contentId => _contentId;
  int get capabilityVersion => _capabilityVersion;
  int get capabilityResetCount => _capabilityResets;
  bool get isTerminal => _terminal;
  String? get terminalReason => _terminalReason;
  bool get hasActiveAttempt => _active != null;

  /// 当前尝试凭据；首帧成功后为 [markStable] 签发的运行期凭据。
  RecoveryTicket? get activeTicket => _active;

  /// 开始或切换内容会话。旧会话的所有异步凭据立即失效。
  ///
  /// 内容标识由调用方提供，只使用稳定的内容 ID 或本地文件标识，不能放 URL。
  /// [capabilityVersion] 仅在内容切换时传入，用于直接采用当前能力版本。
  void beginContent(String contentId, {int? capabilityVersion}) {
    if (contentId.trim().isEmpty) {
      throw ArgumentError.value(contentId, 'contentId', '内容标识不能为空');
    }
    _contentId = contentId;
    _session++;
    _chain++;
    _active = null;
    _terminal = false;
    _terminalReason = null;
    _candidates = const [];
    _chainTried.clear();
    _downgradeNotified = false;
    _capabilityResets = 0;
    _pendingCapabilityVersion = null;
    _pendingCapabilityCount = 0;
    if (capabilityVersion != null) {
      _capabilityVersion = capabilityVersion;
      _lastObservedCapabilityVersion = capabilityVersion;
    }
  }

  /// 报告当前能力版本。返回 true 表示采用了新版本并作废当前链，需要重新
  /// 计算候选后调用 [startChain]。
  ///
  /// 没有经过调用方侧防抖时，请对每次通知都调用本方法，账本要求同一新版本
  /// 连续出现 [capabilityStableObservations] 次才采用；如果调用方已经完成
  /// 稳定判断，可传 [confirmed] 为 true。即使能力持续来回变化，也会受
  /// [maxCapabilityResets] 限制，不会无限重算。
  bool observeCapabilityVersion(int version, {bool confirmed = false}) {
    _lastObservedCapabilityVersion = version;
    if (_contentId == null) {
      final changed = version != _capabilityVersion;
      _capabilityVersion = version;
      _pendingCapabilityVersion = null;
      _pendingCapabilityCount = 0;
      return changed;
    }
    if (version == _capabilityVersion) {
      _pendingCapabilityVersion = null;
      _pendingCapabilityCount = 0;
      return false;
    }
    if (!confirmed) {
      if (_pendingCapabilityVersion == version) {
        _pendingCapabilityCount++;
      } else {
        _pendingCapabilityVersion = version;
        _pendingCapabilityCount = 1;
      }
      if (_pendingCapabilityCount < capabilityStableObservations) {
        return false;
      }
    }
    return _adoptCapabilityVersion(version);
  }

  bool _adoptCapabilityVersion(int version) {
    if (version == _capabilityVersion) {
      _pendingCapabilityVersion = null;
      _pendingCapabilityCount = 0;
      return false;
    }
    if (_capabilityResets >= maxCapabilityResets) {
      // 保留旧版本作为有效版本，避免能力抖动不断产生新组合而无限重试。
      _pendingCapabilityVersion = null;
      _pendingCapabilityCount = 0;
      return false;
    }
    _capabilityVersion = version;
    _capabilityResets++;
    _pendingCapabilityVersion = null;
    _pendingCapabilityCount = 0;
    // 能力变化后旧候选列表可能已不适用，由调用方按新能力重新计算。
    _candidates = const [];
    _chain++;
    _active = null;
    _chainTried.clear();
    _terminal = false;
    _terminalReason = null;
    return true;
  }

  /// 开始一条回退链并返回首个可尝试候选的凭据；无可用候选时返回 null 并
  /// 进入终态。链内每个候选组合最多尝试一次。
  RecoveryTicket? startChain(List<RecoveryCandidate> candidates) {
    if (_contentId == null) {
      throw StateError('调用 startChain 前需要先调用 beginContent');
    }
    _chain++;
    _active = null;
    _terminal = false;
    _terminalReason = null;
    _chainTried.clear();
    _candidates = List.unmodifiable(candidates);
    for (final candidate in candidates) {
      final key = keyFor(candidate);
      if (!_chainTried.add(key)) continue;
      if (_hasFormatFailure(key)) continue;
      return _issue(candidate, newCandidateAttempt: true);
    }
    _terminal = true;
    _terminalReason = candidates.isEmpty ? '没有可用的播放候选' : '所有候选播放组合均不可用';
    return null;
  }

  /// 记录当前尝试失败并返回下一步动作。
  ///
  /// 初始化阶段传入当前初始化凭据；首帧成功后必须传入 [markStable] 返回的
  /// 运行期凭据，否则会被视为过期调用并返回 [RecoveryAction.stale]。
  /// [hasBackupAddress] 只对网络和地址过期失败有意义：调用方确认还有备用
  /// CDN 时可先切备用地址；没有备用地址或已用完时，同轨最多主动续期一次。
  /// 只有格式类失败会淘汰当前组合，网络类失败不会禁用设备能力。
  ///
  /// [transportBudgetConsumed] 用于系统播放路线：该路线的备用地址与续期预算
  /// 已由 DashTransport 自行消耗。此时仍按真实的传输失败类型记账，不把失败
  /// 记成格式问题，也不再重复切换备用地址或续期，并消耗同内容同轨的传输
  /// 预算后按回退链有界推进到下一个候选。
  RecoveryDecision recordFailure(
    RecoveryTicket ticket,
    RecoveryFailure failure, {
    bool hasBackupAddress = false,
    bool transportBudgetConsumed = false,
  }) {
    if (!_isActive(ticket)) {
      return const RecoveryDecision._(action: RecoveryAction.stale);
    }
    _active = null;
    final record = _records[ticket.key] ?? _RecoveryRecord(ticket.key);
    _rememberRecord(ticket.key, record);
    record.failures[failure] = (record.failures[failure] ?? 0) + 1;
    record.lastFailure = failure;

    // A rejected segment neither proves codec incompatibility nor calls for
    // refreshing an otherwise valid signed URL.
    if (failure == RecoveryFailure.integrity) return _advanceCandidate(failure);
    if (failure.isTransport) {
      if (transportBudgetConsumed) {
        _consumeTrackTransportBudget(ticket.key.track);
        return _advanceCandidate(failure);
      }
      return _recoverTransport(
        ticket,
        failure,
        hasBackupAddress: hasBackupAddress,
      );
    }
    return _advanceCandidate(failure);
  }

  /// 标记当前尝试首帧成功并签发运行期凭据。
  ///
  /// 首帧成功后旧初始化凭据立即失效，迟到的初始化回调会被忽略；后续运行中
  /// 的失败或取消必须使用本方法返回的运行期凭据。运行期凭据沿用同一候选、
  /// 地址阶段、尝试序号和已尝试集合，不增加候选或地址尝试计数，也不重置
  /// 续期与备用地址限额。对同一运行期凭据重复调用会原样返回该凭据，不会
  /// 反复轮换。传入过期、旧会话或非当前尝试的凭据时返回 null。
  RecoveryTicket? markStable(RecoveryTicket ticket) {
    if (!_isActive(ticket)) return null;
    if (ticket._stable) return ticket;
    return _rotateTicket(ticket, stable: true);
  }

  /// 系统挂起后只重建已出画的同一候选。旧会话的迟到失败不能影响新会话，
  /// 同时保留已消耗的地址、续期与格式回退预算。
  RecoveryTicket? reopenAfterSuspension(RecoveryTicket ticket) {
    if (!_isActive(ticket) || !ticket._stable) return null;
    return _rotateTicket(ticket, stable: false);
  }

  RecoveryTicket _rotateTicket(RecoveryTicket ticket, {required bool stable}) {
    final next = RecoveryTicket._(
      key: ticket.key,
      candidate: ticket.candidate,
      attemptNumber: ticket.attemptNumber,
      addressPhase: ticket.addressPhase,
      session: _session,
      chain: _chain,
      attempt: ++_attemptSeq,
      stable: stable,
    );
    _active = next;
    return next;
  }

  /// 取消当前尝试并停止该链，不写入格式失败记录。
  ///
  /// 首帧成功后需传入 [markStable] 返回的运行期凭据，旧初始化凭据会返回 false。
  bool cancel(RecoveryTicket ticket, {String reason = '已取消'}) {
    if (!_isActive(ticket)) return false;
    _active = null;
    _terminal = true;
    _terminalReason = reason;
    return true;
  }

  /// 离开页面或停止恢复时调用；只终止当前链，不淘汰任何组合。
  void stop({String reason = '已取消'}) {
    _active = null;
    _terminal = true;
    _terminalReason = reason;
  }

  /// 用户显式重试：清空当前内容的失败记录和轨道计数后重新开始回退链。
  ///
  /// 这是唯一会清空地址续期计数的自动恢复入口；地址更新本身不应调用它。
  RecoveryTicket? retry({List<RecoveryCandidate>? candidates}) {
    final content = _contentId;
    if (content == null) return null;
    _clearContentHistory(content);
    _capabilityResets = 0;
    _downgradeNotified = false;
    _pendingCapabilityVersion = null;
    _pendingCapabilityCount = 0;
    _capabilityVersion = _lastObservedCapabilityVersion;
    return startChain(candidates ?? _candidates);
  }

  /// 用户显式重新选择画质或轨道：只清理本次候选对应的失败记录并开启新链。
  ///
  /// 仅移除 [candidates] 命中的失败记录及这些轨道已占用的续期、备用地址计数，
  /// 其他未选中候选的失败记录保持不变。不重置能力版本、待观察能力和自动
  /// 能力重置计数，避免反复手动选择放大自动恢复预算。新链内仍按顺序淘汰每个
  /// 候选；自动恢复路径不应调用本方法，仍使用 [startChain] 防循环。
  RecoveryTicket? retrySelection(List<RecoveryCandidate> candidates) {
    if (_contentId == null) {
      throw StateError('调用 retrySelection 前需要先调用 beginContent');
    }
    for (final candidate in candidates) {
      final key = keyFor(candidate);
      _records.remove(key);
      final scope = _TrackScope(key.contentId, key.track);
      _renewals.remove(scope);
      _addressSwitches.remove(scope);
    }
    _downgradeNotified = false;
    return startChain(candidates);
  }

  /// 生成候选在当前内容与能力版本下的失败记录标识。
  RecoveryKey keyFor(RecoveryCandidate candidate) {
    final content = _contentId;
    if (content == null) {
      throw StateError('调用 beginContent 后才能生成恢复记录标识');
    }
    return RecoveryKey(
      contentId: content,
      track: candidate.resolvedTrack,
      engine: candidate.playback.engine,
      output: candidate.playback.output,
      colorProcessing: candidate.resolvedColorProcessing,
      capabilityVersion: _capabilityVersion,
    );
  }

  /// 当前内容下指定候选是否已被格式类失败淘汰。
  bool isBlocked(RecoveryCandidate candidate) {
    if (_contentId == null) return false;
    return _hasFormatFailure(keyFor(candidate));
  }

  RecoveryRecordView? recordFor(RecoveryCandidate candidate) {
    if (_contentId == null) return null;
    return _records[keyFor(candidate)]?.view;
  }

  RecoveryRecordView? recordForKey(RecoveryKey key) => _records[key]?.view;

  List<RecoveryRecordView> get records => List.unmodifiable(
    _records.values.map((record) => record.view),
  );

  /// 当前内容下某条轨道组合已主动续期的次数。
  int renewalCountFor(RecoveryCandidate candidate) {
    final content = _contentId;
    if (content == null) return 0;
    final scope = _TrackScope(content, candidate.resolvedTrack);
    return _renewals[scope] ?? 0;
  }

  /// 为当前内容下的指定轨道占用一次主动续期预算。
  ///
  /// 系统路线的 DashTransport 续期回调与 mpv 的主动续期共用这份同内容
  /// 同轨预算；没有剩余预算或尚未开始内容会话时返回 false。
  bool consumeTrackRenewal(RecoveryTrack track) {
    final content = _contentId;
    if (content == null) return false;
    final scope = _TrackScope(content, track);
    final used = _renewals[scope] ?? 0;
    if (used >= maxTrackRenewals) return false;
    _renewals[scope] = used + 1;
    _trimTrackMap(_renewals);
    return true;
  }

  RecoveryDecision _recoverTransport(
    RecoveryTicket ticket,
    RecoveryFailure failure, {
    required bool hasBackupAddress,
  }) {
    final scope = _TrackScope(ticket.key.contentId, ticket.key.track);
    final blocked = _hasFormatFailure(ticket.key);
    final canRotate =
        failure == RecoveryFailure.network ||
        failure == RecoveryFailure.expired;
    if (canRotate &&
        !blocked &&
        hasBackupAddress &&
        ticket.addressPhase != RecoveryAddressPhase.renewed) {
      final used = _addressSwitches[scope] ?? 0;
      if (used < maxBackupSwitches) {
        _addressSwitches[scope] = used + 1;
        _trimTrackMap(_addressSwitches);
        final next = _issue(
          ticket.candidate,
          newCandidateAttempt: false,
          addressPhase: RecoveryAddressPhase.backup,
        );
        return RecoveryDecision._(
          action: RecoveryAction.switchBackupAddress,
          next: next,
          reason: failure.message,
        );
      }
    }
    if (canRotate && !blocked) {
      final used = _renewals[scope] ?? 0;
      if (used < maxTrackRenewals) {
        _renewals[scope] = used + 1;
        _trimTrackMap(_renewals);
        final next = _issue(
          ticket.candidate,
          newCandidateAttempt: false,
          addressPhase: RecoveryAddressPhase.renewed,
        );
        return RecoveryDecision._(
          action: RecoveryAction.refreshAddress,
          next: next,
          reason: failure.message,
        );
      }
    }
    _terminal = true;
    _terminalReason = failure == RecoveryFailure.renewal
        ? failure.message
        : '${failure.message}，已停止自动重试';
    return RecoveryDecision._(
      action: RecoveryAction.exhausted,
      reason: _terminalReason,
      terminal: true,
    );
  }

  RecoveryDecision _advanceCandidate(RecoveryFailure failure) {
    for (final candidate in _candidates) {
      final key = keyFor(candidate);
      if (!_chainTried.add(key)) continue;
      if (_hasFormatFailure(key)) continue;
      final next = _issue(candidate, newCandidateAttempt: true);
      String? notice;
      if (!_downgradeNotified) {
        _downgradeNotified = true;
        notice = '${failure.message}，正在尝试${next.candidate.displayName}';
      }
      return RecoveryDecision._(
        action: RecoveryAction.nextCandidate,
        next: next,
        reason: failure.message,
        downgradeNotice: notice,
      );
    }
    _terminal = true;
    _terminalReason = '${failure.message}，已无可用候选';
    return RecoveryDecision._(
      action: RecoveryAction.exhausted,
      reason: _terminalReason,
      terminal: true,
    );
  }

  void _consumeTrackTransportBudget(RecoveryTrack track) {
    final content = _contentId;
    if (content == null) return;
    final scope = _TrackScope(content, track);
    if (maxBackupSwitches > 0) {
      _addressSwitches[scope] = maxBackupSwitches;
      _trimTrackMap(_addressSwitches);
    }
    if (maxTrackRenewals > 0) {
      _renewals[scope] = maxTrackRenewals;
      _trimTrackMap(_renewals);
    }
  }

  RecoveryTicket _issue(
    RecoveryCandidate candidate, {
    required bool newCandidateAttempt,
    RecoveryAddressPhase addressPhase = RecoveryAddressPhase.initial,
  }) {
    final key = keyFor(candidate);
    final record = _records[key] ?? _RecoveryRecord(key);
    if (newCandidateAttempt) {
      record.candidateAttempts++;
    } else {
      record.addressAttempts++;
    }
    _rememberRecord(key, record);
    final ticket = RecoveryTicket._(
      key: key,
      candidate: candidate,
      attemptNumber: record.candidateAttempts + record.addressAttempts,
      addressPhase: addressPhase,
      session: _session,
      chain: _chain,
      attempt: ++_attemptSeq,
    );
    _active = ticket;
    return ticket;
  }

  bool _isActive(RecoveryTicket ticket) {
    final active = _active;
    return active != null &&
        active._session == ticket._session &&
        active._chain == ticket._chain &&
        active._attempt == ticket._attempt &&
        ticket._session == _session &&
        ticket._chain == _chain;
  }

  bool _hasFormatFailure(RecoveryKey key) =>
      _records[key]?.hasFormatFailure == true;

  void _rememberRecord(RecoveryKey key, _RecoveryRecord record) {
    _records.remove(key);
    _records[key] = record;
    while (_records.length > maxRememberedKeys) {
      final oldest = _records.keys.first;
      if (oldest == key) break;
      _records.remove(oldest);
    }
  }

  void _trimTrackMap(Map<_TrackScope, int> map) {
    while (map.length > maxRememberedKeys) {
      map.remove(map.keys.first);
    }
  }

  void _clearContentHistory(String content) {
    _records.removeWhere((key, value) => key.contentId == content);
    _renewals.removeWhere((key, value) => key.contentId == content);
    _addressSwitches.removeWhere((key, value) => key.contentId == content);
  }
}

class _RecoveryRecord {
  _RecoveryRecord(this.key);

  final RecoveryKey key;
  int candidateAttempts = 0;
  int addressAttempts = 0;
  final Map<RecoveryFailure, int> failures = {};
  RecoveryFailure? lastFailure;

  bool get hasFormatFailure => failures.keys.any((failure) => failure.isFormat);

  RecoveryRecordView get view => RecoveryRecordView(
    key: key,
    candidateAttempts: candidateAttempts,
    addressAttempts: addressAttempts,
    failures: failures,
    lastFailure: lastFailure,
  );
}

class _TrackScope {
  const _TrackScope(this.contentId, this.track);

  final String contentId;
  final RecoveryTrack track;

  @override
  bool operator ==(Object other) =>
      other is _TrackScope &&
      other.contentId == contentId &&
      other.track == track;

  @override
  int get hashCode => Object.hash(contentId, track);
}
