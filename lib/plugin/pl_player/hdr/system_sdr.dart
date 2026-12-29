import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';

/// Playback accepts compatible SDR tracks. Screenshot eligibility is a
/// separate, intentionally narrower check on the registered input.
abstract final class SystemSdr {
  static bool canProbe(TrackSelection track, PlaybackCapabilities caps) {
    final metadata = track.metadata;
    return !caps.windows &&
        (caps.iosMajor ?? 0) >= 15 &&
        !track.requiresHdrOutput &&
        track.video.id > 0 &&
        metadata?.dvProfile == null &&
        metadata?.hasDvConfigEvidence != true &&
        const {null, 1, 2, 6, 7}.contains(metadata?.transfer) &&
        const {
          VideoDecodeFormatType.AVC,
          VideoDecodeFormatType.HEVC,
          VideoDecodeFormatType.AV1,
        }.contains(VideoDecodeFormatType.tryParse(track.video.codecs));
  }

  static bool isSdr(Fmp4Track v) =>
      v.isVideo &&
      v.segments.firstOrNull?.confirmed == true &&
      const {'avc1', 'avc3', 'hvc1', 'hev1', 'av01'}.contains(v.sampleEntry) &&
      const {null, 'SDR'}.contains(v.videoRange) &&
      const {null, 1, 2, 6, 7}.contains(v.transferCharacteristics) &&
      v.dolbyProfile == null &&
      v.compatibilityId == null &&
      v.supplementalCodec == null &&
      (v.width ?? 0) > 0 &&
      (v.height ?? 0) > 0;

  static bool confirmedVideo(
    TrackSelection track,
    PlaybackCapabilities caps,
    Fmp4Track video,
  ) {
    if (!canProbe(track, caps) || !isSdr(video)) return false;
    final selected = track.video;
    final codec = selected.codecs!.trim().toLowerCase();
    final expected = VideoDecodeFormatType.tryParse(codec);
    final actual = video.sampleEntry == 'avc3'
        ? VideoDecodeFormatType.AVC
        : VideoDecodeFormatType.tryParse(video.sampleEntry);
    return actual == expected &&
        (expected != VideoDecodeFormatType.AVC ||
            codec == 'avc1' ||
            codec == video.codec.toLowerCase()) &&
        ((selected.width ?? 0) <= 1 || selected.width == video.width) &&
        ((selected.height ?? 0) <= 1 || selected.height == video.height);
  }
}
