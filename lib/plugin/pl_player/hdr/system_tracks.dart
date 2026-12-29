import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/system_hdr.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/system_sdr.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/verification_matrix.dart';
import 'package:PiliPlus/plugin/pl_player/models/dash_source.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';

/// The AVPlayer-only route has two gates: advertised capabilities before
/// fetching the init, and the actual sample entries before opening the item.
/// Neither gate establishes what was displayed by the panel.
abstract final class SystemTracks {
  static bool canAttemptDolby(
    PlaybackCapabilities caps,
    DolbyPlayback mode, {
    VerificationContainer container = VerificationContainer.hlsFmp4,
  }) =>
      !caps.windows &&
      (caps.iosMajor ?? 0) >= 15 &&
      caps.avPlayerEligible == true &&
      caps.dolbyVision &&
      mode.isDynamic &&
      caps.verification.statusFor(
            environment: caps.verificationEnvironment,
            profile: mode,
            container: container,
            backend: VerificationBackend.avPlayer,
          ) !=
          VerificationStatus.failed;

  static bool canProbe(
    TrackSelection track,
    PlaybackCapabilities caps, {
    VerificationContainer container = VerificationContainer.hlsFmp4,
  }) {
    if (!track.requiresHdrOutput) return SystemSdr.canProbe(track, caps);
    if (!TrackSelection.dolby(track.video)) {
      return SystemHdr.canProbe(track, caps);
    }
    final mode = track.dolbyMode;
    return mode != null &&
        track.metadata?.hasDvConfigEvidence == true &&
        (mode == DolbyPlayback.profile5 ||
            track.metadata?.hasVerifiedBaseLayer == true) &&
        canAttemptDolby(caps, mode, container: container);
  }

  static bool acceptsSource(
    TrackSelection track,
    PlaybackCapabilities caps,
    DashSource source, {
    required bool audioOnly,
  }) =>
      source.isValid &&
      source.video.id == track.video.id &&
      source.video.codec.trim().toLowerCase() ==
          track.video.codecs?.trim().toLowerCase() &&
      (audioOnly || canProbe(track, caps)) &&
      acceptsAudio(source.audio.codec);

  static bool acceptsAudio(String codec) => const {
    'mp4a',
    'mp4a.40.1',
    'mp4a.40.2',
    'mp4a.40.3',
    'mp4a.40.4',
    'mp4a.40.5',
    'mp4a.40.29',
    'flac',
    'ec-3',
  }.contains(codec.trim().toLowerCase());

  static bool confirmedAudio(Fmp4Track? audio, [String? declared]) {
    if (audio == null ||
        audio.isVideo ||
        audio.segments.firstOrNull?.confirmed != true ||
        (audio.channelCount ?? 0) <= 0 ||
        (audio.sampleRate ?? 0) <= 0 ||
        !acceptsAudio(audio.codec)) {
      return false;
    }
    final expected = declared?.trim().toLowerCase();
    final entry = audio.sampleEntry.toLowerCase();
    if (expected != null && expected.split('.').first != entry) return false;
    return switch (entry) {
      'mp4a' =>
        const {1, 2, 3, 4, 5, 29}.contains(audio.audioObjectType) &&
            (expected == null ||
                expected == 'mp4a' ||
                expected == audio.codec.toLowerCase()),
      'flac' || 'ec-3' => entry == audio.codec.toLowerCase(),
      _ => false,
    };
  }

  static bool matches(
    TrackSelection? selected,
    PlaybackCapabilities caps,
    RegisteredManifestSystemInput input, {
    String? audioCodec,
  }) {
    final v = input.video;
    if (!input.isRegistered ||
        input.isLocalVerification ||
        !confirmedAudio(input.audio, audioCodec) ||
        v == null ||
        !v.isVideo ||
        v.segments.firstOrNull?.confirmed != true) {
      return false;
    }
    if (input.audioOnly) return true;
    if (selected == null) {
      // Older cached SDR items can lack a codec or a quality id. Validate
      // the file itself and never treat an unidentified HDR track as SDR.
      return SystemSdr.isSdr(v);
    }
    if (!canProbe(selected, caps)) return false;
    final item = selected.video;
    if ((item.width ?? 0) > 1 && item.width != v.width ||
        (item.height ?? 0) > 1 && item.height != v.height) {
      return false;
    }
    if (!selected.requiresHdrOutput) {
      return SystemSdr.confirmedVideo(selected, caps, v);
    }
    final mode = selected.dolbyMode;
    if (mode == null) return SystemHdr.confirmedVideo(selected, caps, v);
    final meta = selected.metadata!;
    return v.bitDepth == 10 &&
        v.dolbyProfile == meta.dvProfile &&
        v.compatibilityId == meta.compatibilityId &&
        v.rpuPresentFlag == true &&
        v.blPresentFlag == true &&
        v.elPresentFlag == false &&
        v.videoRange == (mode == DolbyPlayback.profile84 ? 'HLG' : 'PQ') &&
        (VideoDecodeFormatType.tryParse(v.codec) ==
                VideoDecodeFormatType.DVH1 ||
            (mode != DolbyPlayback.profile5 && v.supplementalCodec != null));
  }

  static PlaybackCandidate candidate(
    TrackSelection? selection, {
    SystemPlaybackInput? input,
  }) => PlaybackCandidate(
    selection,
    VideoOutputKind.avPlayerLayer,
    dolbyMode: input?.audioOnly == true ? null : selection?.dolbyMode,
    systemInput: input,
    verificationContainer: input is DirectSystemInput
        ? (input.live ? null : VerificationContainer.mp4)
        : VerificationContainer.hlsFmp4,
  );
}
