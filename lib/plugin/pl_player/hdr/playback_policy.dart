import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/system_hdr.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/system_sdr.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/verification_matrix.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';

enum PlaybackEngine { mpv, avPlayer }

/// A surface fixes the engine it can bind to. A candidate is not evidence
/// that the display switched range, or that a frame was presented.
enum VideoOutputKind {
  texture(PlaybackEngine.mpv),
  windowsD3d11(PlaybackEngine.mpv),
  iosEdr(PlaybackEngine.mpv),
  avPlayerLayer(PlaybackEngine.avPlayer);

  const VideoOutputKind(this.engine);
  final PlaybackEngine engine;
}

enum OutputStage {
  detached,
  mounting,
  hostReady,
  attached,
  started,
  firstFrame,
  failed,
}

/// What the application can actually confirm for the currently shown frame.
/// `unknown` is used until mpv colour properties, the native layer state and a
/// presented frame all agree; eligibility or a started output is not enough.
enum ConfirmedOutput {
  unknown('未确认'),
  sdr('SDR'),
  pqBt2020('PQ / BT.2020'),
  hlg('HLG / BT.2020'),
  edrMapped('HDR EDR 映射');

  const ConfirmedOutput(this.label);
  final String label;
}

typedef PlaybackOutputState = ({
  int session,
  VideoOutputKind? output,
  OutputStage stage,
  bool? hdrConfirmed,
  bool safeOutput,
  ConfirmedOutput confirmed,
  String? failure,
  String? sourcePrimaries,
  String? sourceGamma,
  String? filterPrimaries,
  String? filterGamma,
  String? targetPrimaries,
  String? targetGamma,
  String? decoder,
  String? sourcePixelFormat,
  String? filterPixelFormat,
  int? sourceBitDepth,
  int? filterBitDepth,
  String? layerPixelFormat,
  String? layerColorspace,
  bool? layerEdr,
  bool? framePresented,
  bool? reshapingVerified,
});

/// Established support is required for system playback and verified mapping;
/// [trialProfiles] only allows a masked mpv/EDR attempt whose output is not
/// revealed until frame evidence succeeds. System playback also requires a
/// compatible input for this particular audio/video pair.
class PlaybackCapabilities {
  const PlaybackCapabilities({
    this.windows = false,
    this.iosMajor,
    this.edrAvailable,
    this.avPlayerEligible,
    this.nativeProfiles = const {},
    this.mappedProfiles = const {},
    this.trialProfiles = const {},
    this.pq = false,
    this.hlg = false,
    this.verification = VerificationMatrix.empty,
    this.verificationEnvironment,
    this.container,
    this._capabilityVersion,
  });

  static const texture = PlaybackCapabilities();
  static const windowsDesktop = PlaybackCapabilities(windows: true);

  final bool windows;
  final int? iosMajor;
  final bool? edrAvailable;
  final bool? avPlayerEligible;

  /// 由验证矩阵或受控入口提供的已记录 Profile。仅用于展示与能力版本，
  /// 不能替代精确矩阵或正式输入来放行自动 AVPlayer 路线。
  final Set<DolbyPlayback> nativeProfiles;

  /// Profiles whose mapping/EDR path was positively verified.
  final Set<DolbyPlayback> mappedProfiles;

  /// Profiles that may be attempted as masked candidates because the bundled
  /// mpv/libplacebo path can request the reshaping pass. This is not evidence
  /// of device support or a verified real-device result: the output stays
  /// hidden until the actual reshaping pass, precision, layer and EDR checks
  /// all succeed for a presented frame.
  final Set<DolbyPlayback> trialProfiles;
  final bool pq;
  final bool hlg;

  /// 真机验证矩阵与当前设备/显示/封装上下文；缺省为空，不会放行自动原生。
  final VerificationMatrix verification;
  final VerificationEnvironment? verificationEnvironment;

  /// Apple mpv 直接播放时的源封装（在线 DASH 分轨为 [VerificationContainer.dashFmp4]）。
  /// 系统 HLS 路线固定使用 [VerificationContainer.hlsFmp4]，不受该字段影响。
  final VerificationContainer? container;
  final String? _capabilityVersion;

  /// 能力版本用于失败记录和路由重算。只由稳定能力字段组成，不包含 EDR
  /// 余量或由余量派生的试播集合，避免亮度短暂波动导致重复放行。
  String get capabilityVersion {
    final explicit = _capabilityVersion;
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final native = nativeProfiles.map((e) => e.name).toList()..sort();
    final mapped = mappedProfiles.map((e) => e.name).toList()..sort();
    return [
      'windows=${windows ? 1 : 0}',
      'ios=${iosMajor ?? "-"}',
      'eligible=${avPlayerEligible ?? "-"}',
      'pq=${pq ? 1 : 0}',
      'hlg=${hlg ? 1 : 0}',
      'native=${native.join(",")}',
      'mapped=${mapped.join(",")}',
      if (verificationEnvironment case final environment?)
        'env=${environment.token}',
      if (container case final value?) 'container=${value.name}',
    ].join('|');
  }

  /// 准备系统输入前的资格检查。必须在准备 HLS 清单之前调用，用它判断
  /// 当前设备、系统版本、显示能力、Profile 与精确验证记录是否允许
  /// AVPlayer 路线。即使返回 true 也不能直接生成系统播放候选：实际候选
  /// 仍要求传入真实未失效、非本地验证的 [RegisteredManifestSystemInput]。
  bool canPrepareSystemPlayback(DolbyPlayback mode) {
    final environment = verificationEnvironment;
    if (environment == null || !environment.isComplete) return false;
    if (!environment.display.dolbyVision) return false;
    if (!environment.display.avPlayerEligible || avPlayerEligible != true) {
      return false;
    }
    // iOS 15 可以使用通过验证的系统播放路径，但没有插件 EDR。
    if ((iosMajor ?? 0) < 15) return false;
    return verification.isSystemVerified(
      environment: environment,
      profile: mode,
    );
  }

  /// 原生系统路线（AVPlayer）是否有精确匹配的验证记录。
  /// 只接受已登记 HLS 封装、设备/系统/显示/Profile 精确匹配的成功记录；
  /// 缺少环境、缺少输入或只给出旧的 [nativeProfiles] 集合都不会放行。
  bool allowsNative(
    DolbyPlayback mode, {
    VerificationContainer? container,
  }) {
    final selected = container ?? VerificationContainer.hlsFmp4;
    if (selected != VerificationContainer.hlsFmp4) return false;
    return canPrepareSystemPlayback(mode);
  }

  /// 当前 mpv EDR 组合的验证结论。失败记录优先于任何显式集合；
  /// 未知组合保持 [VerificationStatus.unknown]，由试播集合决定是否允许
  /// 遮罩试播。Apple 在线 mpv 默认对应 DASH fMP4 封装，与系统 HLS 分开。
  VerificationStatus mappingStatus(
    DolbyPlayback mode, {
    VerificationContainer? container,
  }) {
    final selected =
        container ?? this.container ?? VerificationContainer.dashFmp4;
    final environment = verificationEnvironment;
    if (environment == null || !environment.isComplete) {
      return mappedProfiles.contains(mode)
          ? VerificationStatus.verified
          : VerificationStatus.unknown;
    }
    return verification.statusFor(
      environment: environment,
      profile: mode,
      container: selected,
      backend: VerificationBackend.mpvEdr,
    );
  }

  /// mpv EDR 映射路线是否有精确匹配的验证记录。
  bool allowsMapping(
    DolbyPlayback mode, {
    VerificationContainer? container,
  }) =>
      mappingStatus(mode, container: container) ==
      VerificationStatus.verified;

  bool get canUseEdr => (iosMajor ?? 0) >= 16 && edrAvailable == true;
}

class PlaybackCandidate {
  const PlaybackCandidate(
    this.track,
    this.output, {
    this.dolbyMode,
    this.systemInput,
    this.verificationContainer,
  });

  final TrackSelection? track;
  final VideoOutputKind output;
  final DolbyPlayback? dolbyMode;

  /// AVPlayer 系统路线对应的真实可准备输入；其它输出为 null。
  final SystemPlaybackInput? systemInput;

  /// 系统路线实际使用的封装，用于精确匹配验证记录。
  final VerificationContainer? verificationContainer;
  PlaybackEngine get engine => output.engine;
}

/// Order only outputs for the selected representation. Selecting another
/// quality or changing the audio stream is a separate user/policy decision.
abstract final class PlaybackPolicy {
  static bool _isFormalSystemInput(
    SystemPlaybackInput input,
    VerificationContainer container,
  ) {
    if (container != VerificationContainer.hlsFmp4) return false;
    if (input.isLocalVerification) return false;
    if (input is! RegisteredManifestSystemInput) return false;
    try {
      final args = input.channelArguments;
      final manifest = args['manifestUrl'];
      return manifest is String && manifest.isNotEmpty;
    } on Object {
      // 传输层关闭或清单登记失效后不能再作为自动系统路线的输入。
      return false;
    }
  }

  /// Enabling additional gain must not change quality, HDR transfer or
  /// Dolby mapping. Never silently substitute a base layer for a dynamic track.
  static PlaybackCandidate? matchingIosMpv(
    TrackSelection track,
    PlaybackCapabilities capabilities,
  ) {
    if (SystemSdr.canProbe(track, capabilities)) {
      return PlaybackCandidate(track, VideoOutputKind.texture);
    }
    return candidates(track, capabilities).where((candidate) =>
        candidate.output == VideoOutputKind.iosEdr &&
        candidate.dolbyMode == track.dolbyMode).firstOrNull;
  }

  static Iterable<PlaybackCandidate> candidates(
    TrackSelection? track,
    PlaybackCapabilities capabilities, {
    SystemPlaybackInput? systemInput,
    VerificationContainer? systemContainer,
    bool enableSystemHdr = false,
    bool enableSystemSdr = false,
    bool audioOnly = false,
    bool live = false,
  }) sync* {
    if (track != null && !track.requiresHdrOutput && !audioOnly && !live &&
        enableSystemSdr && systemInput != null &&
        _isFormalSystemInput(systemInput, systemContainer ?? VerificationContainer.hlsFmp4) &&
        SystemSdr.confirmedInput(track, capabilities, systemInput)) {
      yield PlaybackCandidate(
        track, VideoOutputKind.avPlayerLayer,
        systemInput: systemInput,
        verificationContainer: VerificationContainer.hlsFmp4,
      );
    }
    if (track == null || audioOnly || live || !track.requiresHdrOutput) {
      yield PlaybackCandidate(track, VideoOutputKind.texture);
      return;
    }
    final mode = track.dolbyMode;
    if (mode == null && TrackSelection.dolby(track.video)) return;
    if (capabilities.windows) {
      // The Windows host checks mapping and handles display changes itself.
      yield PlaybackCandidate(
        track,
        VideoOutputKind.windowsD3d11,
        dolbyMode: mode,
      );
      return;
    }
    // Windows can validate a missing transfer behind its hidden surface.
    // Do not offer such a provisional base layer on Apple.
    if (mode != null &&
        mode != DolbyPlayback.profile5 &&
        track.metadata?.hasVerifiedBaseLayer != true) {
      return;
    }
    if (mode == null && enableSystemHdr && systemInput != null &&
        _isFormalSystemInput(systemInput, systemContainer ?? VerificationContainer.hlsFmp4) &&
        SystemHdr.confirmedInput(track, capabilities, systemInput)) {
      yield PlaybackCandidate(
        track, VideoOutputKind.avPlayerLayer,
        systemInput: systemInput,
        verificationContainer: VerificationContainer.hlsFmp4,
      );
    }
    if (mode != null && !mode.useBaseLayer) {
      final container = systemContainer ?? VerificationContainer.hlsFmp4;
      if (systemInput != null &&
          _isFormalSystemInput(systemInput, container) &&
          capabilities.allowsNative(mode, container: container)) {
        yield PlaybackCandidate(
          track,
          VideoOutputKind.avPlayerLayer,
          dolbyMode: mode,
          systemInput: systemInput,
          verificationContainer: container,
        );
      }
    }
    // iOS 15 及以下不开放 mpv EDR；已通过精确验证的系统路线仍可单独使用。
    if (!capabilities.canUseEdr) return;
    if (mode == null) {
      final supported = switch (track.metadata?.transfer) {
        18 => capabilities.hlg,
        16 || null => capabilities.pq,
        _ => false,
      };
      if (supported) {
        yield PlaybackCandidate(track, VideoOutputKind.iosEdr);
      }
      return;
    }
    if (mode.transfer == 'pq' ? !capabilities.pq : !capabilities.hlg) return;
    final mpvContainer =
        capabilities.container ?? VerificationContainer.dashFmp4;
    final modeStatus = capabilities.mappingStatus(
      mode,
      container: mpvContainer,
    );
    // 动态映射明确失败时不能再用试播集合重试同一模式，但可以继续评估
    // 本轨道带真实兼容层证据的基础层；具体放行条件见下方基础层判断。
    if (!mode.useBaseLayer &&
        modeStatus != VerificationStatus.failed &&
        (modeStatus == VerificationStatus.verified ||
            capabilities.trialProfiles.contains(mode))) {
      yield PlaybackCandidate(track, VideoOutputKind.iosEdr, dolbyMode: mode);
    }
    final base = mode.useBaseLayer ? mode : mode.baseFallback;
    if (base == null) return;
    final metadata = track.metadata;
    final hasBaseEvidence =
        mode != DolbyPlayback.profile5 &&
        metadata?.hasVerifiedBaseLayer == true &&
        switch (base) {
          DolbyPlayback.hdr10 => metadata!.isHdr10Compatible,
          DolbyPlayback.hlg => metadata!.isHlgCompatible,
          _ => false,
        };
    if (!hasBaseEvidence) return;
    final baseStatus = capabilities.mappingStatus(
      base,
      container: mpvContainer,
    );
    // 基础层自身明确失败时永不作为候选。动态映射未明确失败时，只要基础层
    // 未被明确否决就允许遮罩试播，最终仍由运行期真实输出证据确认；动态
    // 映射明确失败时，只可独立尝试矩阵明确验证通过的兼容层。
    final baseAllowed =
        baseStatus != VerificationStatus.failed &&
        (modeStatus != VerificationStatus.failed ||
            baseStatus == VerificationStatus.verified);
    if (baseAllowed) {
      yield PlaybackCandidate(track, VideoOutputKind.iosEdr, dolbyMode: base);
    }
  }
}
