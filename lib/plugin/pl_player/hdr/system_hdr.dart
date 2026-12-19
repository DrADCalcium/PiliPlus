import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/models/dash_source.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';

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

  static bool acceptsSource(TrackSelection track, DashSource source) =>
      source.isValid &&
      source.video.id == track.video.id &&
      VideoDecodeFormatType.tryParse(source.video.codec) ==
          VideoDecodeFormatType.HEVC &&
      const {
        'mp4a',
        'mp4a.40.2',
        'mp4a.40.5',
        'mp4a.40.29',
      }.contains(source.audio.codec.toLowerCase().trim());

  static bool confirmedInput(
    TrackSelection track,
    PlaybackCapabilities caps,
    SystemPlaybackInput input,
  ) {
    if (input is! RegisteredManifestSystemInput ||
        input.isLocalVerification ||
        !canProbe(track, caps)) {
      return false;
    }
    final video = input.video;
    final audio = input.audio;
    if (video == null ||
        audio == null ||
        !video.isVideo ||
        audio.isVideo ||
        video.segments.firstOrNull?.confirmed != true ||
        audio.segments.firstOrNull?.confirmed != true ||
        video.dolbyProfile != null ||
        video.supplementalCodec != null ||
        video.compatibilityId != null ||
        !const {'hvc1', 'hev1'}.contains(video.sampleEntry) ||
        video.bitDepth != 10 ||
        video.colorPrimaries != 9 ||
        !const {9, 10}.contains(video.matrixCoefficients) ||
        audio.sampleEntry != 'mp4a' ||
        !const {2, 5, 29}.contains(audio.audioObjectType) ||
        (audio.channelCount ?? 0) <= 0 ||
        (audio.sampleRate ?? 0) <= 0) {
      return false;
    }
    final selected = track.video;
    if ((selected.width ?? 0) > 0 && selected.width != video.width ||
        (selected.height ?? 0) > 0 && selected.height != video.height) {
      return false;
    }
    final transfer = video.transferCharacteristics;
    if (track.metadata?.transfer case final expected? when expected != transfer) {
      return false;
    }
    return switch (transfer) {
      16 => video.videoRange == 'PQ' && caps.pq,
      18 => video.videoRange == 'HLG' && caps.hlg,
      _ => false,
    };
  }
}
