import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dv_probe.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/system_tracks.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/verification_matrix.dart';
import 'package:PiliPlus/plugin/pl_player/models/dash_source.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../dv_fixture.dart' as fixture;
import 'fixtures.dart';

const display = DisplayCapabilityKey(
  hdr10: true,
  hlg: true,
  dolbyVision: true,
  avPlayerEligible: true,
  edrAvailable: true,
  kind: DisplayKind.builtIn,
);
const environment = VerificationEnvironment(
  device: 'iPhone',
  osVersion: '16.0',
  display: display,
);

PlaybackCapabilities caps({
  bool dv = true,
  bool eligible = true,
  VerificationMatrix matrix = VerificationMatrix.empty,
}) => PlaybackCapabilities(
  iosMajor: 16,
  avPlayerEligible: eligible,
  dolbyVision: dv,
  pq: true,
  hlg: true,
  verification: matrix,
  verificationEnvironment: environment,
);

void main() {
  test('DASH frame rates preserve fractional NTSC time bases', () {
    expect(
      DashTrackSource.parseFrameRate('60000/1001'),
      closeTo(59.94006, .00001),
    );
    expect(DashTrackSource.parseFrameRate(' 24 '), 24);
    for (final value in [
      null,
      '',
      '0',
      '0/1',
      '2/0',
      'NaN',
      '1/2/3',
      '-1',
      'Infinity',
    ]) {
      expect(DashTrackSource.parseFrameRate(value), isNull);
    }
  });

  for (final (profile, compatibility, transfer, mode) in [
    (5, 0, null, DolbyPlayback.profile5),
    (8, 1, 16, DolbyPlayback.profile81),
    (8, 4, 18, DolbyPlayback.profile84),
  ]) {
    test(
      '$mode requires matching Dolby configuration and never chooses a base layer',
      () async {
        final track = TrackSelection(
          126,
          VideoItem(
            id: 126,
            quality: VideoQuality.fromCode(126),
            codecs: profile == 5 ? 'dvhe.05.06' : 'dvh1.08.06',
          ),
          metadata: readDvEntry(
            fixture.initSegment(
              configProfile: profile,
              compatibility: compatibility,
              transfer: transfer,
            ),
          ),
        );
        expect(track.dolbyMode, mode);
        expect(SystemTracks.canProbe(track, caps()), isTrue);
        expect(SystemTracks.canProbe(track, caps(dv: false)), isFalse);
        expect(SystemTracks.canProbe(track, caps(eligible: false)), isFalse);
        expect(
          SystemTracks.canProbe(TrackSelection(126, track.video), caps()),
          isFalse,
        );
        final failed = caps(
          matrix: VerificationMatrix([
            VerificationRecord(
              environment: environment,
              profile: mode,
              container: VerificationContainer.hlsFmp4,
              backend: VerificationBackend.avPlayer,
              status: VerificationStatus.failed,
            ),
          ]),
        );
        expect(SystemTracks.canProbe(track, failed), isFalse);
        expect(
          SystemTracks.canProbe(
            track,
            failed,
            container: VerificationContainer.mp4,
          ),
          isTrue,
        );
        expect(PlaybackPolicy.candidates(track, failed), isEmpty);
        final transport = DashTransport(
          videoUris: [Uri.https('example.org', '/video')],
          audioUris: [Uri.https('example.org', '/audio')],
        );
        addTearDown(transport.close);
        final uri = await transport.serve({
          'master.m3u8': DashResource.bytes([1]),
        });
        final name = transfer == 18 ? 'hlg' : 'pq';
        final video = RangeFixture(name)
          ..addDolbyConfig(profile, compatibility);
        final audio = await RangeFixture('aac').inspect();
        Future<RegisteredManifestSystemInput> input(
          RangeFixture source,
        ) async => RegisteredManifestSystemInput(
          transport: transport,
          manifestUri: uri,
          video: await source.inspect(),
          audio: audio,
          isLocalVerification: false,
        );
        expect(
          SystemTracks.matches(track, caps(), await input(RangeFixture(name))),
          isFalse,
        );
        final formal = await input(video);
        expect(SystemTracks.matches(track, caps(), formal), isTrue);
        expect(SystemTracks.matches(track, failed, formal), isFalse);
        final candidate = SystemTracks.candidate(track, input: formal);
        expect(candidate.output, VideoOutputKind.avPlayerLayer);
        expect(candidate.dolbyMode, mode);
        expect(candidate.systemInput, same(formal));
        expect(candidate.verificationContainer, VerificationContainer.hlsFmp4);
        await formal.dispose();
        expect(SystemTracks.matches(track, caps(), formal), isFalse);
      },
    );
  }

  for (final (name, audio, codec) in [
    ('av1', 'flac', 'av01'),
    ('av110', 'eac3', 'av01'),
    ('hevc', 'eac36', 'hev1'),
  ]) {
    test(
      'SDR $name with $audio uses AVPlayer without enabling AVC capture',
      () async {
        final transport = DashTransport(
          videoUris: [Uri.https('example.org', '/video')],
          audioUris: [Uri.https('example.org', '/audio')],
        );
        addTearDown(transport.close);
        final uri = await transport.serve({
          'master.m3u8': DashResource.bytes([1]),
        });
        final formal = RegisteredManifestSystemInput(
          transport: transport,
          manifestUri: uri,
          video: await RangeFixture(name).inspect(),
          audio: await RangeFixture(audio).inspect(),
          frameRate: 25,
          isLocalVerification: false,
        );
        final selected = TrackSelection(
          80,
          VideoItem(id: 80, quality: VideoQuality.fromCode(80), codecs: codec),
        );
        expect(SystemTracks.matches(selected, caps(), formal), isTrue);
        expect(formal.sdrCaptureRate, isNull);
        expect(
          SystemTracks.candidate(selected, input: formal).engine,
          PlaybackEngine.avPlayer,
        );
      },
    );
  }
}
