import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/models/dash_source.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';

/// The AVC path must be able to take a screenshot without replacing the
/// item. Keep the complete mpv path for anime shaders and other codecs.
abstract final class SystemSdr {
  static bool canProbe(TrackSelection track, PlaybackCapabilities caps) {
    final metadata = track.metadata;
    return !caps.windows &&
        (caps.iosMajor ?? 0) >= 15 &&
        !track.requiresHdrOutput &&
        track.video.id > 0 &&
        metadata?.dvProfile == null &&
        metadata?.hasDvConfigEvidence != true &&
        (metadata?.transfer == null || metadata?.transfer == 1) &&
        VideoDecodeFormatType.tryParse(track.video.codecs) ==
            VideoDecodeFormatType.AVC;
  }

  static bool acceptsSource(TrackSelection track, DashSource source) {
    final rate = source.video.frameRate;
    return source.isValid &&
        source.epId == null &&
        source.seasonId == null &&
        source.video.id == track.video.id &&
        rate != null &&
        rate >= 1 &&
        rate <= 120 &&
        source.video.codec.trim().toLowerCase() ==
            track.video.codecs?.trim().toLowerCase() &&
        const {
          'mp4a',
          'mp4a.40.2',
        }.contains(source.audio.codec.trim().toLowerCase());
  }

  static bool confirmedInput(
    TrackSelection track,
    PlaybackCapabilities caps,
    SystemPlaybackInput input,
  ) {
    if (input is! RegisteredManifestSystemInput ||
        input.sdrCaptureRate == null ||
        !canProbe(track, caps)) {
      return false;
    }
    final video = input.video!;
    final selected = track.video;
    final codec = selected.codecs!.trim().toLowerCase();
    return (codec == 'avc1' || codec == video.codec.toLowerCase()) &&
        ((selected.width ?? 0) <= 0 || selected.width == video.width) &&
        ((selected.height ?? 0) <= 0 || selected.height == video.height);
  }
}
