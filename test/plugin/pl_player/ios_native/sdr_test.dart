import 'dart:typed_data';

import 'package:PiliPlus/plugin/pl_player/hdr/avc_color.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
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
      await formal.dispose();
      expect(formal.sdrCaptureRate, isNull);
    },
  );
}
