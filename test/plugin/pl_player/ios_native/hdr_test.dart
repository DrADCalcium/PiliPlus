import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/system_hdr.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

TrackSelection select({
  int id = 125,
  int? transfer,
  String codec = 'hev1.2.4.L30',
  int? width,
}) => TrackSelection(
  id,
  VideoItem(
    id: id,
    quality: VideoQuality.fromCode(id),
    codecs: codec,
    width: width,
  ),
  metadata: transfer == null ? null : StreamMetadata(transfer: transfer),
);

void main() {
  const screen = PlaybackCapabilities(
    iosMajor: 17,
    edrAvailable: true,
    avPlayerEligible: true,
    pq: true,
    hlg: true,
  );
  test('higher gain needs a same-track EDR path before releasing AVPlayer', () {
    final track = select(transfer: 16);
    final choice = PlaybackPolicy.matchingIosMpv(track, screen);
    expect(choice?.track, same(track));
    expect(choice?.output, VideoOutputKind.iosEdr);
    expect(
      PlaybackPolicy.matchingIosMpv(track, PlaybackCapabilities.texture),
      isNull,
    );
    expect(
      PlaybackPolicy.matchingIosMpv(
        track,
        const PlaybackCapabilities(
          iosMajor: 15,
          avPlayerEligible: true,
          pq: true,
          edrAvailable: true,
        ),
      ),
      isNull,
    );
    expect(PlaybackPolicy.matchingIosMpv(select(id: 80), screen), isNull);
    expect(PlaybackPolicy.matchingIosMpv(select(id: 126), screen), isNull);
  });
  test(
    'ordinary HDR eligibility never enables Dolby, HDR Vivid, AV1 or SDR',
    () {
      for (final track in [
        select(id: 80),
        select(id: 126),
        select(id: 129),
        select(codec: 'dvh1.08.07'),
        select(codec: 'av01'),
        select(transfer: 1),
      ]) {
        expect(SystemHdr.canProbe(track, screen), isFalse);
      }
      for (final caps in [
        PlaybackCapabilities.windowsDesktop,
        PlaybackCapabilities.texture,
        const PlaybackCapabilities(
          iosMajor: 14,
          avPlayerEligible: true,
          pq: true,
        ),
        const PlaybackCapabilities(iosMajor: 16, pq: true),
        const PlaybackCapabilities(
          iosMajor: 16,
          avPlayerEligible: true,
          hlg: true,
        ),
      ]) {
        expect(SystemHdr.canProbe(select(transfer: 16), caps), isFalse);
      }
    },
  );

  for (final name in ['pq', 'hlg']) {
    test(
      '$name requires a live inspected manifest and keeps same-track EDR fallback',
      () async {
        final video = await RangeFixture(name).inspect();
        final audio = await RangeFixture('aac').inspect();
        final transport = DashTransport(
          videoUris: [Uri.https('example.org', '/video')],
          audioUris: [Uri.https('example.org', '/audio')],
        );
        addTearDown(transport.close);
        final url = await transport.serve({
          'master.m3u8': DashResource.bytes([1]),
        });
        RegisteredManifestSystemInput build({
          bool local = false,
          bool hasAudio = true,
        }) => RegisteredManifestSystemInput(
          transport: transport,
          manifestUri: url,
          isLocalVerification: local,
          video: video,
          audio: hasAudio ? audio : null,
        );
        final selected = select();
        final formal = build();
        List<VideoOutputKind> routes({
          SystemPlaybackInput? input,
          TrackSelection? track,
          bool enabled = true,
          bool live = false,
          bool audioOnly = false,
        }) => PlaybackPolicy.candidates(
          track ?? selected,
          screen,
          systemInput: input,
          enableSystemHdr: enabled,
          audioOnly: audioOnly,
          live: live,
        ).map((e) => e.output).toList();
        const edr = [VideoOutputKind.iosEdr];
        expect(routes(), edr);
        expect(routes(input: formal, enabled: false), edr);
        expect(routes(input: build(local: true)), edr);
        expect(routes(input: build(hasAudio: false)), edr);
        expect(routes(input: formal, track: select(width: 3840)), edr);
        expect(
          routes(
            input: formal,
            track: select(transfer: name == 'pq' ? 18 : 16),
          ),
          edr,
        );
        expect(routes(input: formal, live: true), [VideoOutputKind.texture]);
        expect(routes(input: formal, audioOnly: true), [
          VideoOutputKind.texture,
        ]);
        expect(routes(input: formal, track: select(id: 80)), [
          VideoOutputKind.texture,
        ]);
        expect(routes(input: formal), [VideoOutputKind.avPlayerLayer, ...edr]);
        final systemOnly = PlaybackPolicy.candidates(
          selected,
          const PlaybackCapabilities(
            iosMajor: 15,
            avPlayerEligible: true,
            pq: true,
            hlg: true,
          ),
          systemInput: formal,
          enableSystemHdr: true,
        ).single;
        expect(systemOnly.output, VideoOutputKind.avPlayerLayer);
        expect(systemOnly.dolbyMode, isNull);
        expect(systemOnly.track, same(selected));
        await formal.dispose();
        expect(routes(input: formal), edr);
      },
    );
  }
}
