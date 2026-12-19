import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/hls_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  test('unsupported field order is never treated as progressive', () async {
    final source = RangeFixture('pq');
    final field = latin1.decode(source.bytes).indexOf('fiel');
    expect(field, isPositive);
    source.bytes[field + 4] = 2;
    await expectLater(source.inspect(), throwsA(isA<Fmp4Exception>()));
  });
  for (final name in ['pq', 'hlg']) {
    test(
      'real HEVC Main 10 $name and AAC have valid first and last fragments',
      () async {
        final picture = RangeFixture(name);
        final sound = RangeFixture('aac');
        final video = await picture.inspect();
        final audio = await sound.inspect();
        expect(video.videoRange, name.toUpperCase());
        expect(video.bitDepth, 10);
        expect(video.colorPrimaries, 9);
        expect(video.transferCharacteristics, name == 'pq' ? 16 : 18);
        expect(video.dolbyProfile, isNull);
        expect(audio.codec, 'mp4a.40.2');
        for (final (track, source) in [(video, picture), (audio, sound)]) {
          expect(track.segments, hasLength(greaterThanOrEqualTo(2)));
          for (final fragment in track.segments) {
            final confirmed = await track.validateSegment(
              fragment,
              read: source.read,
              cancelled: () => false,
            );
            expect(confirmed.confirmed, isTrue);
            expect(confirmed.pts, fragment.pts);
          }
        }
        final lists = buildHlsManifests(
          video: video,
          audio: audio,
          videoBandwidth: 24000,
          audioBandwidth: 32000,
          frameRate: 25,
          audioFrameDurationTicks: audio.audioFrameDurationTicks,
        );
        for (final name in ['video.m3u8', 'audio.m3u8']) {
          expect(
            lists[name],
            File('test/fixtures/ios/$name')
                .readAsStringSync()
                .replaceAll('\r\n', '\n'),
          );
        }
        expect(
          lists['master.m3u8'],
          contains('VIDEO-RANGE=${name.toUpperCase()}'),
        );
      },
    );
  }
}
