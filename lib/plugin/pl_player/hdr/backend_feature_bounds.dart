import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:flutter/foundation.dart' show immutable;

/// 一次功能可用性检查的结果。不支持时一定给出可展示的中文原因。
@immutable
final class BackendFeatureSupport {
  const BackendFeatureSupport.supported() : supported = true, reason = null;

  const BackendFeatureSupport.unsupported(String value)
    : supported = false,
      reason = value;

  final bool supported;
  final String? reason;
}

/// 实际承载当前画面的后端与输出。
///
/// 不能只看平台或画质：普通纹理、Windows 原生输出、iOS mpv EDR、系统
/// 播放器正式播放和受控验证的能力边界不同。
enum PlaybackBackend {
  none('无视频输出'),
  texture('普通纹理'),
  windowsNative('Windows 原生输出'),
  iosMpvEdr('iOS mpv EDR'),
  iosMpvSdr('iOS mpv SDR'),
  avPlayerFormal('系统播放器'),
  avPlayerVerification('系统播放器验证');

  const PlaybackBackend(this.label);

  final String label;

  bool get isMpv =>
      this == texture ||
      this == windowsNative ||
      this == iosMpvEdr ||
      this == iosMpvSdr;

  bool get isAvPlayer => this == avPlayerFormal || this == avPlayerVerification;

  bool get isIosNative => this == iosMpvEdr || this == iosMpvSdr || isAvPlayer;
}

/// 当前后端与输出能做什么、不能做什么。
///
/// 画面适配、音频增益与归一化、Anime4K、截图和动态 WebP 都从这里取边界。
/// 能力缺失时返回明确原因，不再让按钮或底层静默失效。
@immutable
final class BackendFeatureBounds {
  const BackendFeatureBounds._({
    required this.backend,
    required this.audioOnly,
    required this.hdrActive,
    required this.audioNormalizationEnabled,
    required this.hdrShadersVerified,
    required this.nativeGeometry,
    required this.systemSdrCapture,
  });

  factory BackendFeatureBounds.resolve({
    required PlaybackBackend backend,
    bool audioOnly = false,
    bool hdrActive = false,
    bool audioNormalizationEnabled = false,
    bool? hdrShadersVerified,
    bool nativeGeometry = false,
    bool systemSdrCapture = false,
  }) {
    return BackendFeatureBounds._(
      backend: backend,
      nativeGeometry: nativeGeometry && backend.isIosNative,
      systemSdrCapture: systemSdrCapture && backend == PlaybackBackend.avPlayerFormal &&
          !hdrActive && !audioOnly,
      audioOnly: audioOnly,
      hdrActive: hdrActive,
      audioNormalizationEnabled: audioNormalizationEnabled,
      hdrShadersVerified:
          hdrShadersVerified ?? backend == PlaybackBackend.windowsNative,
    );
  }

  final PlaybackBackend backend;
  final bool nativeGeometry;
  final bool systemSdrCapture;

  /// 纯听模式没有可截取、可导出的视频画面。
  final bool audioOnly;

  /// 当前是否处于 HDR 输出（或尚未确认的 iOS EDR 输出）。
  final bool hdrActive;

  /// 当前平台或设置是否允许 mpv 音量均衡滤镜。
  final bool audioNormalizationEnabled;

  /// 该后端的 HDR 着色器是否已实测验证。Windows 已验证，iOS EDR 未验证。
  final bool hdrShadersVerified;

  bool get hasVideoLayer => !audioOnly && backend != PlaybackBackend.none;
  bool get isAvPlayer => backend.isAvPlayer;
  bool get isVerification => backend == PlaybackBackend.avPlayerVerification;

  // 画面适配

  Set<VideoFitType> get supportedFits {
    if (!hasVideoLayer) return const {};
    if (nativeGeometry) return VideoFitType.values.toSet();
    return switch (backend) {
      PlaybackBackend.texture ||
      PlaybackBackend.iosMpvSdr => VideoFitType.values.toSet(),
      PlaybackBackend.windowsNative => VideoFitType.values.toSet(),
      PlaybackBackend.iosMpvEdr => const {VideoFitType.contain},
      PlaybackBackend.avPlayerFormal ||
      PlaybackBackend.avPlayerVerification => const {
        VideoFitType.fill,
        VideoFitType.contain,
        VideoFitType.cover,
      },
      PlaybackBackend.none => const {},
    };
  }

  bool supportsFit(VideoFitType type) => supportedFits.contains(type);

  String? fitBlockedReason(VideoFitType type) {
    if (supportsFit(type)) return null;
    if (!hasVideoLayer) {
      return audioOnly ? '纯音频播放没有视频画面' : '当前没有可用的视频画面';
    }
    return switch (backend) {
      PlaybackBackend.iosMpvEdr => 'iOS HDR 原生输出仅支持「自动」画面比例，无法应用「${type.desc}」',
      PlaybackBackend.avPlayerFormal || PlaybackBackend.avPlayerVerification =>
        '系统播放器仅支持「拉伸」「自动」「裁剪」，无法应用「${type.desc}」',
      _ => '当前输出不支持「${type.desc}」画面比例',
    };
  }

  /// 当前输出实际能生效的画面比例；不支持的偏好按自动适配显示。
  VideoFitType effectiveFit(VideoFitType requested) =>
      supportsFit(requested) ? requested : VideoFitType.contain;

  bool get supportsFlip => hasVideoLayer;

  String? get flipBlockedReason {
    if (supportsFlip) return null;
    return audioOnly ? '纯音频播放没有视频画面' : '当前没有可用的视频画面';
  }

  bool get supportsRotation =>
      hasVideoLayer && (nativeGeometry || backend.isMpv);

  String? get rotationBlockedReason {
    if (supportsRotation) return null;
    if (!hasVideoLayer) {
      return audioOnly ? '纯音频播放没有视频画面' : '当前没有可用的视频画面';
    }
    return '系统播放器不支持画面旋转';
  }

  bool get supportsZoomPan =>
      hasVideoLayer && (nativeGeometry || backend.isMpv);

  String? get zoomPanBlockedReason {
    if (supportsZoomPan) return null;
    if (!hasVideoLayer) {
      return audioOnly ? '纯音频播放没有视频画面' : '当前没有可用的视频画面';
    }
    return '系统播放器暂不支持画面缩放和平移';
  }

  // 音频

  /// 播放增益上限（百分比）。AVPlayer 只能到 100%，mpv 沿用原 300% 上限。
  double get maxGainPercent => backend.isAvPlayer ? 100 : 300;

  bool get supportsGainBoost => backend.isMpv;

  String get gainLimitHint => backend.isAvPlayer
      ? '系统播放器仅支持 0 至 100% 音量，不支持 mpv 增益或音量均衡，且不叠加增益'
      : '当前音频输出不支持该增益范围';

  String? gainLimitReason(double percent) {
    if (!percent.isFinite || percent <= maxGainPercent) return null;
    if (backend.isAvPlayer) {
      return '系统播放器音量上限为 100%，已限制在 100% 以内，不叠加 mpv 增益';
    }
    if (backend == PlaybackBackend.none) return '当前没有可用的音频输出';
    return '音量超出当前输出允许范围，最高 ${maxGainPercent.toInt()}%';
  }

  double clampGainPercent(double percent) {
    if (!percent.isFinite || percent <= 0) return 0;
    return percent > maxGainPercent ? maxGainPercent : percent;
  }

  /// [gain] 为线性倍数，1.0 即 100%。
  double clampGain(double gain) {
    if (!gain.isFinite || gain <= 0) return 0;
    final max = maxGainPercent / 100;
    return gain > max ? max : gain;
  }

  bool get supportsMpvAudioFilters => backend.isMpv;

  BackendFeatureSupport get audioNormalization {
    if (backend == PlaybackBackend.none) {
      return const BackendFeatureSupport.unsupported('当前没有可用的音频输出');
    }
    if (!backend.isMpv) {
      return const BackendFeatureSupport.unsupported(
        '系统播放器不支持 mpv 音量均衡滤镜，未应用且不叠加增益',
      );
    }
    if (!audioNormalizationEnabled) {
      return const BackendFeatureSupport.unsupported(
        '当前平台或设置未启用 mpv 音量均衡滤镜',
      );
    }
    return const BackendFeatureSupport.supported();
  }

  // Anime4K / 超分辨率

  bool get supportsAnime4K => backend.isMpv && hasVideoLayer;

  /// HDR 着色器未验证的后端在 HDR 输出时自动暂挂。
  bool get suspendsAnime4KForHdr =>
      supportsAnime4K && hdrActive && !hdrShadersVerified;

  bool get anime4kAvailableNow => supportsAnime4K && !suspendsAnime4KForHdr;

  String? get anime4kUnavailableReason {
    if (audioOnly) return '纯音频播放没有视频画面';
    if (backend == PlaybackBackend.none) return '当前没有可用的视频画面';
    if (backend.isAvPlayer) return '系统播放器不支持超分辨率着色器，设置已保留';
    if (suspendsAnime4KForHdr) {
      return '当前 HDR 输出暂未验证超分辨率着色器，已自动暂挂，恢复 SDR 后按原设置重新应用';
    }
    if (!supportsAnime4K) return '当前输出不支持超分辨率着色器，设置已保留';
    return null;
  }

  // 截图

  BackendFeatureSupport get screenshot {
    if (systemSdrCapture) return const BackendFeatureSupport.supported();
    if (audioOnly) {
      return const BackendFeatureSupport.unsupported('纯音频播放没有可截取画面');
    }
    return switch (backend) {
      PlaybackBackend.texture ||
      PlaybackBackend.iosMpvSdr => const BackendFeatureSupport.supported(),
      PlaybackBackend.windowsNative => const BackendFeatureSupport.supported(),
      PlaybackBackend.iosMpvEdr => const BackendFeatureSupport.unsupported(
        'iOS EDR 输出暂无经核实的 SDR 取帧转换，已阻止截图以避免黑图或偏色',
      ),
      PlaybackBackend.avPlayerFormal || PlaybackBackend.avPlayerVerification =>
        const BackendFeatureSupport.unsupported(
          '系统播放器不提供原视频取帧接口，无法截图',
        ),
      PlaybackBackend.none => const BackendFeatureSupport.unsupported(
        '当前没有可用的视频画面',
      ),
    };
  }

  bool get supportsScreenshot => screenshot.supported;

  // 动态 WebP

  BackendFeatureSupport webpExport({bool sourceHdr = false}) {
    if (audioOnly) {
      return const BackendFeatureSupport.unsupported('纯音频播放没有可导出的画面');
    }
    switch (backend) {
      case PlaybackBackend.texture:
      case PlaybackBackend.iosMpvSdr:
        if (sourceHdr) {
          return const BackendFeatureSupport.unsupported(
            '所选片源为 HDR/杜比视界，暂无经核实的 SDR 转码路径，已阻止导出以避免黑图或偏色',
          );
        }
        return const BackendFeatureSupport.supported();
      case PlaybackBackend.windowsNative:
      case PlaybackBackend.iosMpvEdr:
        return const BackendFeatureSupport.unsupported(
          '当前 HDR 输出暂无经核实的 SDR 转码路径，已阻止导出以避免黑图或偏色',
        );
      case PlaybackBackend.avPlayerFormal:
      case PlaybackBackend.avPlayerVerification:
        return const BackendFeatureSupport.unsupported(
          '系统播放器会话无法取得可安全转换为 SDR 的帧，已阻止导出以避免黑图或偏色',
        );
      case PlaybackBackend.none:
        return const BackendFeatureSupport.unsupported('当前没有可用的视频画面');
    }
  }

  bool get supportsWebpExport => webpExport().supported;

  String get report {
    final normalized = audioNormalization;
    final screenshotSupport = screenshot;
    final webp = webpExport();
    final fitText = nativeGeometry
        ? '全部模式'
        : switch (backend) {
            PlaybackBackend.texture ||
            PlaybackBackend.iosMpvSdr ||
            PlaybackBackend.windowsNative => '全部模式',
            PlaybackBackend.iosMpvEdr => '仅自动',
            PlaybackBackend.avPlayerFormal ||
            PlaybackBackend.avPlayerVerification => '仅拉伸/自动/裁剪',
            PlaybackBackend.none => '无',
          };
    final shaderText = anime4kAvailableNow
        ? '可用'
        : (anime4kUnavailableReason ?? '不可用');
    return [
      '输出后端 ${backend.label}'
          '${audioOnly ? ' · 纯音频' : ''}'
          '${hdrActive ? ' · HDR 输出' : ' · SDR 或未确认输出'}',
      '画面比例 $fitText · 翻转 ${supportsFlip ? '可用' : '不可用'} · '
          '旋转 ${supportsRotation ? '可用' : '不可用'} · '
          '缩放平移 ${supportsZoomPan ? '可用' : '不可用'}',
      '音频增益上限 ${maxGainPercent.toInt()}% · '
          '音量均衡 ${normalized.supported ? '可用' : normalized.reason}',
      '超分辨率 $shaderText',
      screenshotSupport.supported
          ? '截图 可用'
          : '截图 不可用：${screenshotSupport.reason}',
      webp.supported ? '动态 WebP 可用' : '动态 WebP 不可用：${webp.reason}',
    ].join('\n');
  }
}
