import 'package:PiliPlus/plugin/pl_player/hdr/backend_feature_bounds.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('普通纹理保留原有画面、音频、着色器与截图能力', () {
    final bounds = BackendFeatureBounds.resolve(
      backend: PlaybackBackend.texture,
      audioNormalizationEnabled: true,
    );

    for (final fit in VideoFitType.values) {
      expect(bounds.supportsFit(fit), isTrue);
      expect(bounds.fitBlockedReason(fit), isNull);
    }
    expect(bounds.supportsFlip, isTrue);
    expect(bounds.supportsRotation, isTrue);
    expect(bounds.supportsZoomPan, isTrue);
    expect(bounds.maxGainPercent, 300);
    expect(bounds.clampGainPercent(250), 250);
    expect(bounds.audioNormalization.supported, isTrue);
    expect(bounds.anime4kAvailableNow, isTrue);
    expect(bounds.screenshot.supported, isTrue);
    expect(bounds.webpExport().supported, isTrue);
    expect(bounds.webpExport(sourceHdr: true).supported, isFalse);
  });

  test('iOS mpv EDR 在 HDR 期间暂挂着色器并阻止截图和 WebP', () {
    final bounds = BackendFeatureBounds.resolve(
      backend: PlaybackBackend.iosMpvEdr,
      hdrActive: true,
    );

    expect(bounds.supportsFit(VideoFitType.contain), isTrue);
    expect(bounds.supportsFit(VideoFitType.fill), isFalse);
    expect(bounds.fitBlockedReason(VideoFitType.fill), isNotNull);
    expect(bounds.effectiveFit(VideoFitType.fill), VideoFitType.contain);
    expect(bounds.supportsFlip, isTrue);
    expect(bounds.supportsRotation, isTrue);
    expect(bounds.supportsZoomPan, isTrue);
    expect(bounds.zoomPanBlockedReason, isNull);
    expect(bounds.supportsGainBoost, isTrue);
    expect(bounds.audioNormalization.supported, isFalse);
    expect(bounds.audioNormalization.reason, isNotEmpty);
    expect(bounds.supportsAnime4K, isTrue);
    expect(bounds.suspendsAnime4KForHdr, isTrue);
    expect(bounds.anime4kAvailableNow, isFalse);
    expect(bounds.anime4kUnavailableReason, isNotEmpty);
    expect(bounds.screenshot.supported, isFalse);
    expect(bounds.screenshot.reason, isNotEmpty);
    expect(bounds.webpExport().supported, isFalse);
    expect(bounds.webpExport(sourceHdr: true).supported, isFalse);
  });

  test('iOS mpv 纯音频或未绑定视频层时禁用缩放和平移', () {
    final bounds = BackendFeatureBounds.resolve(
      backend: PlaybackBackend.iosMpvEdr,
      audioOnly: true,
    );
    expect(bounds.supportsZoomPan, isFalse);
    expect(bounds.zoomPanBlockedReason, contains('纯音频'));
  });

  test('iOS mpv EDR 恢复 SDR 后着色器可重新应用', () {
    final bounds = BackendFeatureBounds.resolve(
      backend: PlaybackBackend.iosMpvEdr,
      hdrActive: false,
    );

    expect(bounds.suspendsAnime4KForHdr, isFalse);
    expect(bounds.anime4kAvailableNow, isTrue);
    // EDR 取帧路径仍未核实，截图和 WebP 保持阻止。
    expect(bounds.screenshot.supported, isFalse);
    expect(bounds.webpExport().supported, isFalse);
  });

  test('AVPlayer 正式与验证都限制为 100% 增益和三种画面比例', () {
    for (final backend in [
      PlaybackBackend.avPlayerFormal,
      PlaybackBackend.avPlayerVerification,
    ]) {
      final bounds = BackendFeatureBounds.resolve(backend: backend);

      expect(bounds.supportsFit(VideoFitType.fill), isTrue);
      expect(bounds.supportsFit(VideoFitType.contain), isTrue);
      expect(bounds.supportsFit(VideoFitType.cover), isTrue);
      expect(bounds.supportsFit(VideoFitType.ratio_16x9), isFalse);
      expect(bounds.fitBlockedReason(VideoFitType.ratio_16x9), isNotEmpty);
      expect(bounds.supportsFlip, isTrue);
      expect(bounds.supportsRotation, isFalse);
      expect(bounds.supportsZoomPan, isFalse);
      expect(bounds.maxGainPercent, 100);
      expect(bounds.clampGainPercent(200), 100);
      expect(bounds.clampGain(2), 1);
      expect(bounds.gainLimitReason(200), isNotEmpty);
      expect(bounds.supportsGainBoost, isFalse);
      expect(bounds.audioNormalization.supported, isFalse);
      expect(bounds.supportsAnime4K, isFalse);
      expect(bounds.anime4kUnavailableReason, isNotEmpty);
      expect(bounds.screenshot.supported, isFalse);
      expect(bounds.screenshot.reason, isNotEmpty);
      expect(bounds.webpExport().supported, isFalse);
      expect(bounds.report, contains(backend.label));
    }
  });

  test('Windows 已验证 HDR 着色器，不因 HDR 暂挂', () {
    final bounds = BackendFeatureBounds.resolve(
      backend: PlaybackBackend.windowsNative,
      hdrActive: true,
    );

    expect(bounds.suspendsAnime4KForHdr, isFalse);
    expect(bounds.anime4kAvailableNow, isTrue);
    expect(bounds.screenshot.supported, isTrue);
    expect(bounds.webpExport().supported, isFalse);
  });

  test('纯音频没有可截取或导出的画面', () {
    final bounds = BackendFeatureBounds.resolve(
      backend: PlaybackBackend.texture,
      audioOnly: true,
    );

    expect(bounds.supportsFlip, isFalse);
    expect(bounds.flipBlockedReason, isNotEmpty);
    expect(bounds.screenshot.supported, isFalse);
    expect(bounds.screenshot.reason, isNotEmpty);
    expect(bounds.webpExport().supported, isFalse);
    expect(bounds.anime4kAvailableNow, isFalse);
  });
}
