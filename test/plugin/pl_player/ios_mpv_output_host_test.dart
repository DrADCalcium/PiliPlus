import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/output/mpv_output_host.dart';
import 'package:flutter_test/flutter_test.dart';

PlaybackCandidate _iosCandidate([DolbyPlayback? mode]) => PlaybackCandidate(
  null,
  VideoOutputKind.iosEdr,
  dolbyMode: mode,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('iOS EDR 仅为 VideoToolbox 请求 P010 图像格式', () {
    for (final requested in const ['videotoolbox', 'auto']) {
      final options = MpvOutputHost.iosEdrOptions(
        _iosCandidate(),
        requested,
      );
      expect(options['vid'], 'no');
      expect(options['gpu-api'], 'vulkan');
      expect(options['gpu-context'], 'moltenvk');
      expect(options['hwdec'], 'videotoolbox');
      expect(options['hwdec-image-format'], 'p010');
      expect(options['target-colorspace-hint'], 'yes');
    }
  });

  test('iOS EDR 软件解码不写入硬件图像格式', () {
    final options = MpvOutputHost.iosEdrOptions(_iosCandidate(), 'no');
    expect(options['hwdec'], 'no');
    expect(options.containsKey('hwdec-image-format'), isFalse);
  });

  test('动态杜比视界 Profile 5 / 8.1 / 8.4 保留动态重塑滤镜', () {
    for (final mode in const [
      DolbyPlayback.profile5,
      DolbyPlayback.profile81,
      DolbyPlayback.profile84,
    ]) {
      final candidate = _iosCandidate(mode);
      final hardware = MpvOutputHost.iosEdrOptions(
        candidate,
        'videotoolbox',
      );
      expect(hardware['vf'], 'format=dolbyvision=yes');
      expect(hardware['hwdec-image-format'], 'p010');

      // 高精度软件解码重试仍保留同一滤镜时序。
      final software = MpvOutputHost.iosEdrOptions(candidate, 'no');
      expect(software['vf'], 'format=dolbyvision=yes');
      expect(software['hwdec'], 'no');
      expect(software.containsKey('hwdec-image-format'), isFalse);
    }
  });

  test('杜比视界兼容层 8.4 HLG 与 8.1 HDR10 禁用动态重塑滤镜', () {
    for (final mode in const [DolbyPlayback.hlg, DolbyPlayback.hdr10]) {
      final candidate = _iosCandidate(mode);
      final hardware = MpvOutputHost.iosEdrOptions(
        candidate,
        'videotoolbox',
      );
      expect(hardware['vf'], 'format=dolbyvision=no');
      expect(hardware['hwdec-image-format'], 'p010');

      final software = MpvOutputHost.iosEdrOptions(candidate, 'no');
      expect(software['vf'], 'format=dolbyvision=no');
      expect(software.containsKey('hwdec-image-format'), isFalse);
    }
  });

  test('普通 HDR 不设置杜比视界滤镜', () {
    final options = MpvOutputHost.iosEdrOptions(
      _iosCandidate(),
      'videotoolbox',
    );
    expect(options.containsKey('vf'), isFalse);
    expect(options['hwdec'], 'videotoolbox');
    expect(options['hwdec-image-format'], 'p010');
  });

  test('普通 SDR 纹理路径的 options 为空且不受 EDR 选项影响', () async {
    for (final candidate in const [
      PlaybackCandidate(null, VideoOutputKind.texture),
      PlaybackCandidate(
        null,
        VideoOutputKind.texture,
        dolbyMode: DolbyPlayback.profile5,
      ),
    ]) {
      final host = await MpvOutputHost.prepare(candidate);
      expect(host.vo, 'null');
      for (final hwdec in const ['videotoolbox', 'auto', 'no', null]) {
        expect(host.options(hwdec), isEmpty);
      }
    }
  });
}
