import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';

/// Non-Dolby HDR. This is input evidence only. Neither the quality ID nor
/// AVPlayerLayer.isReadyForDisplay is evidence of the actual output range.
abstract final class SystemHdr {
  static bool eligible(PlaybackCapabilities caps) =>
      !caps.windows &&
      (caps.iosMajor ?? 0) >= 15 &&
      caps.avPlayerEligible == true &&
      (caps.pq || caps.hlg);

  static bool canProbe(TrackSelection track, PlaybackCapabilities caps) {
    final item = track.video;
    final metadata = track.metadata;
    if (!eligible(caps) ||
        item.id != VideoQuality.hdr.code ||
        TrackSelection.dolby(item) ||
        metadata?.dvProfile != null ||
        metadata?.hasDvConfigEvidence == true ||
        VideoDecodeFormatType.tryParse(item.codecs) !=
            VideoDecodeFormatType.HEVC) {
      return false;
    }
    return switch (metadata?.transfer) {
      16 => caps.pq,
      18 => caps.hlg,
      null => true, // The init segment still has to prove one of these.
      _ => false,
    };
  }

  static bool confirmedVideo(
    TrackSelection track,
    PlaybackCapabilities caps,
    Fmp4Track video,
  ) {
    if (!canProbe(track, caps) ||
        !video.isVideo ||
        video.segments.firstOrNull?.confirmed != true ||
        video.dolbyProfile != null ||
        video.supplementalCodec != null ||
        video.compatibilityId != null ||
        !const {'hvc1', 'hev1'}.contains(video.sampleEntry) ||
        video.bitDepth != 10 ||
        video.colorPrimaries != 9 ||
        !const {9, 10}.contains(video.matrixCoefficients)) {
      return false;
    }
    final selected = track.video;
    if ((selected.width ?? 0) > 1 && selected.width != video.width ||
        (selected.height ?? 0) > 1 && selected.height != video.height) {
      return false;
    }
    final transfer = video.transferCharacteristics;
    if (track.metadata?.transfer case final expected?
        when expected != transfer) {
      return false;
    }
    return switch (transfer) {
      16 => video.videoRange == 'PQ' && caps.pq,
      18 => video.videoRange == 'HLG' && caps.hlg,
      _ => false,
    };
  }
}
