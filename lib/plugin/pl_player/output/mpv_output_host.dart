import 'package:PiliPlus/plugin/pl_player/hdr/ios_surface.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/windows_output.dart';
import 'package:PiliPlus/plugin/pl_player/output/ios_video_mount.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Owns the pre-open surface until the player takes over. An unsupported
/// candidate must never silently create an SDR texture for a DV stream.
final class MpvOutputHost {
  const MpvOutputHost._(this.candidate, this._hwnd, [this._ios]);

  final PlaybackCandidate candidate;
  final int? _hwnd;
  final IosVideoMount? _ios;

  static Future<MpvOutputHost> prepare(
    PlaybackCandidate candidate, {
    IosVideoMount? ios,
  }) async {
    switch (candidate.output) {
      case VideoOutputKind.texture:
        return MpvOutputHost._(candidate, null);
      case VideoOutputKind.windowsD3d11:
        return MpvOutputHost._(candidate, await WindowsOutput.createHost());
      case VideoOutputKind.iosEdr:
        if (ios == null) throw StateError('Missing iOS video host');
        await ios.waitForHost();
        return MpvOutputHost._(candidate, null, ios);
      case VideoOutputKind.avPlayerLayer:
        throw UnsupportedError('Output not attached: ${candidate.output}');
    }
  }

  String get vo => _hwnd == null && _ios == null ? 'null' : 'gpu-next';

  Map<String, String> options(String? hwdec) => {
    if (_ios != null) ...{
      'vid': 'no',
      'gpu-api': 'vulkan',
      'gpu-context': 'moltenvk',
      'hwdec': IosHdrSurface.hwdecOption(hwdec),
      // Negotiate the EDR swapchain before the first drawable is acquired.
      // The native layer and frame still need independent verification.
      'target-colorspace-hint': 'yes',
      // Dynamic mapping needs libplacebo to receive the Dolby Vision metadata;
      // the base layer explicitly strips it. Neither is revealed until the
      // output checks confirm the actual pass and transfer function.
      if (candidate.dolbyMode != null)
        'vf': candidate.dolbyMode!.useBaseLayer
            ? 'format=dolbyvision=no'
            : 'format=dolbyvision=yes',
    },
    if (_hwnd != null) ...{
      'wid': '$_hwnd',
      'gpu-api': 'd3d11',
      'hwdec': hwdec ?? 'no',
      'target-colorspace-hint': 'yes',
      'vid': 'auto',
      if (candidate.dolbyMode?.useBaseLayer == true)
        'vf': 'format=dolbyvision=no',
    },
  };

  Future<VideoController> bind(Player player, String? hwdec) async {
    if (_ios case final mount?) return mount.bind(player, hwdec);
    final hwnd = _hwnd;
    if (hwnd == null) {
      return VideoController.create(
        player,
        configuration: VideoControllerConfiguration(
          enableHardwareAcceleration: hwdec != null,
          androidAttachSurfaceAfterVideoParameters: false,
          hwdec: hwdec,
        ),
      );
    }
    final output = WindowsOutput(player, hwnd);
    player
      ..setProperty('hdr-compute-peak', 'auto')
      ..setProperty('dither', 'fruit');
    return output;
  }

  Future<void> abort() async {
    if (_hwnd case final hwnd?) await WindowsOutput.release(hwnd);
  }
}
