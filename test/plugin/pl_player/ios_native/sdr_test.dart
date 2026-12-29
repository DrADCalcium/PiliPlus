import 'dart:typed_data';

import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/avc_color.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/backend_feature_bounds.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/system_sdr.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/system_tracks.dart';
import 'package:PiliPlus/plugin/pl_player/models/dash_source.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

const screen = PlaybackCapabilities(iosMajor: 15);

TrackSelection select({
  int id = 80,
  int width = 160,
  int? transfer,
  String codec = 'avc1.64000b',
}) => TrackSelection(
  id,
  VideoItem(
    id: id,
    quality: VideoQuality.fromCode(id),
    width: width,
    height: 96,
    codecs: codec,
  ),
  metadata: transfer == null ? null : StreamMetadata(transfer: transfer),
);

void main() {
  test('AVPlayer SDR does not require HDR display support', () {
    expect(SystemSdr.canProbe(select(codec: 'av01'), screen), isTrue);
    expect(SystemSdr.canProbe(select(), screen), isTrue);
    for (final item in [
      select(id: 125),
      select(id: 126),
      select(codec: 'vp09'),
      select(transfer: 16),
      select(transfer: 18),
    ]) {
      expect(SystemSdr.canProbe(item, screen), isFalse);
    }
    expect(
      SystemSdr.canProbe(select(), PlaybackCapabilities.windowsDesktop),
      isFalse,
    );
    for (final backend in [
      PlaybackBackend.avPlayerFormal,
      PlaybackBackend.avPlayerVerification,
    ]) {
      for (final hdr in [true, false]) {
        final bounds = BackendFeatureBounds.resolve(
          backend: backend,
          systemSdrCapture: true,
          hdrActive: hdr,
        );
        expect(
          bounds.supportsScreenshot,
          backend == PlaybackBackend.avPlayerFormal && !hdr,
        );
      }
    }
  });

  test(
    'SDR accepts episodes, lossless and E-AC-3 but rejects expired sources',
    () {
      DashTrackSource track(int id, String codec) => DashTrackSource(
        id: id,
        codecid: 7,
        codec: codec,
        bandwidth: 65536,
        initialization: '0-300',
        indexRange: '301-355',
        frameRate: 25,
        uris: [Uri.https('test.bilivideo.com', '/path')],
      );
      DashSource source({
        int? episode,
        String codec = 'mp4a.40.2',
        bool valid = true,
      }) => DashSource(
        playbackId: 1,
        cid: 1,
        epId: episode,
        duration: const Duration(seconds: 2),
        video: track(80, 'avc1.64000B'),
        audio: track(30280, codec),
        isSessionValid: () => valid,
        renewPair: () async => throw StateError('unexpected renewal'),
      );
      bool accepts(DashSource value) =>
          SystemTracks.acceptsSource(select(), screen, value, audioOnly: false);
      expect(accepts(source()), isTrue);
      expect(accepts(source(episode: 1)), isTrue);
      expect(accepts(source(codec: 'fLaC')), isTrue);
      expect(accepts(source(codec: 'ec-3')), isTrue);
      expect(accepts(source(codec: 'opus')), isFalse);
      expect(accepts(source(valid: false)), isFalse);
    },
  );
  test(
    'AVC SPS VUI identifies 709 without colr and rejects missing evidence',
    () {
      // First SPS of avc.mp4, including an emulation prevention byte.
      final nal = Uint8List.fromList([
        0x67,
        0x64,
        0x00,
        0x0b,
        0xac,
        0xb6,
        0x14,
        0x6d,
        0x80,
        0xb5,
        1,
        1,
        1,
        0x40,
        0,
        0,
        3,
        0,
        0x40,
        0,
        0,
        0x0c,
        0x83,
        0xc5,
        0x0a,
        0xb8,
      ]);
      expect(readAvcSpsColor(nal, 100), (
        primaries: 1,
        transfer: 1,
        matrix: 1,
        fullRange: false,
      ));
      expect(readAvcSpsColor(nal, 77), isNull);
      for (var n = 0; n < 13; n++) {
        expect(readAvcSpsColor(nal.sublist(0, n), 100), isNull);
      }
      expect(
        readAvcSpsColor(
          Uint8List.fromList([0x67, 100, 0, 11, ...List.filled(64, 0)]),
          100,
        ),
        isNull,
      );
      nal[11] = 16;
      expect(readAvcSpsColor(nal, 100)?.transfer, 16);
      nal[0] = 0x68;
      expect(readAvcSpsColor(nal, 100), isNull);
    },
  );
  test(
    'only the verified AVC and AAC pair admits the SDR capture output',
    () async {
      final transport = DashTransport(
        videoUris: [Uri.https('example.org', '/video')],
        audioUris: [Uri.https('example.org', '/audio')],
      );
      addTearDown(transport.close);
      final url = await transport.serve({
        'master.m3u8': DashResource.bytes([1]),
      });
      final audio = await RangeFixture('aac').inspect();
      final video = await RangeFixture('avc').inspect();
      final pq = await RangeFixture('pq').inspect();
      final hlg = await RangeFixture('hlg').inspect();
      RegisteredManifestSystemInput input({
        double? rate = 25,
        bool verification = false,
        bool paired = true,
        String range = 'sdr',
      }) => RegisteredManifestSystemInput(
        transport: transport,
        manifestUri: url,
        isLocalVerification: verification,
        frameRate: rate,
        video: switch (range) {
          'pq' => pq,
          'hlg' => hlg,
          _ => video,
        },
        audio: paired ? audio : null,
      );
      for (final invalid in [
        input(verification: true),
        input(paired: false),
        input(range: 'pq'),
        input(range: 'hlg'),
        for (final rate in <double?>[
          null,
          0,
          -1,
          double.nan,
          double.infinity,
          121,
        ])
          input(rate: rate),
      ]) {
        expect(invalid.sdrCaptureRate, isNull);
      }
      final formal = input();
      expect(formal.sdrCaptureRate, 25);
      bool matches(TrackSelection track) =>
          SystemTracks.matches(track, screen, formal);
      expect(matches(select()), isTrue);
      expect(
        SystemTracks.candidate(select(), input: formal).output,
        VideoOutputKind.avPlayerLayer,
      );
      expect(matches(select(codec: 'avc1.4d002a')), isFalse);
      expect(matches(select(width: 1920)), isFalse);
      expect(
        SystemTracks.matches(select(), screen, formal, audioCodec: 'fLaC'),
        isFalse,
      );
      await formal.dispose();
      expect(formal.sdrCaptureRate, isNull);
      expect(matches(select()), isFalse);
    },
  );
}
