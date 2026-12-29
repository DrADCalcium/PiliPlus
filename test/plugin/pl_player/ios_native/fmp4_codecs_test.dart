import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/hls_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

// FFmpeg 8.1, 0.96 s of blue BT.709 frames at 25 fps or 48/96 kHz
// silence, delay_moov + global_sidx, closed GOP / 480 ms fragments.
// Like tool/generate_ios_hdr_fixtures.py, pad udta and specify SAP 1
// only after verifying every fragment starts with a sync packet.
Future<Fmp4Track> _inspect(String name) async {
  final fixture = RangeFixture(name);
  final track = await fixture.inspect();
  expect(track.segments, hasLength(2));
  expect(track.segments.first.confirmed, isTrue);
  expect(track.segments.last.confirmed, isFalse);
  final last = await track.validateSegment(
    track.segments.last,
    read: fixture.read,
    cancelled: () => false,
  );
  expect(last.confirmed, isTrue);
  expect(last.pts, track.segments.last.pts);
  expect(latin1.decode(track.initBytes), contains(track.sampleEntry));
  return track;
}

Map<String, String> _lists(
  Fmp4Track video,
  Fmp4Track audio, {
  bool audioOnly = false,
}) => buildHlsManifests(
  video: video,
  audio: audio,
  videoBandwidth: 24000,
  audioBandwidth: 1,
  audioOnly: audioOnly,
  audioFrameDurationTicks: audio.audioFrameDurationTicks,
);

int _payload(RangeFixture fixture, String box) {
  final offset = latin1.decode(fixture.bytes).indexOf(box);
  expect(offset, isPositive);
  return offset + 4;
}

void main() {
  for (final (name, codec, depth) in [
    ('av1', 'av01.0.00M.08', 8),
    ('av110', 'av01.0.00M.10', 10),
    ('hevc', 'hvc1.', 8),
  ]) {
    test('$name retains the source codec and verified SDR color', () async {
      final video = await _inspect(name);
      expect(video.videoRange, 'SDR');
      expect(video.bitDepth, depth);
      expect(video.colorPrimaries, 1);
      expect(video.transferCharacteristics, 1);
      expect(video.matrixCoefficients, 1);
      expect(video.fullRange, isFalse);
      expect(video.codec, startsWith(codec));
      final audio = await _inspect('flac');
      final master = _lists(video, audio)['master.m3u8']!;
      expect(master, contains('CODECS="${video.codec},fLaC"'));
      expect(master, contains('VIDEO-RANGE=SDR'));
      expect(master, isNot(contains('SUPPLEMENTAL-CODECS')));
    });
  }

  for (final (name, codec, rate, channels, depth) in [
    ('flac', 'fLaC', 48000, 2, 16),
    ('flac96', 'fLaC', 96000, 2, 24),
    ('eac3', 'ec-3', 48000, 2, null),
    ('eac36', 'ec-3', 48000, 6, null),
  ]) {
    test('$name emits real channels, codec and audio-only peak', () async {
      final audio = await _inspect(name);
      final video = await _inspect('av1');
      expect(audio.sampleEntry, codec);
      expect(audio.codec, codec);
      expect(audio.sampleRate, rate);
      expect(audio.channelCount, channels);
      expect(audio.bitDepth, depth);
      expect(audio.audioObjectType, isNull);
      expect(audio.jocComplexity, isNull);
      final lists = _lists(video, audio);
      final master = lists['master.m3u8']!;
      expect(master, contains('CODECS="av01.0.00M.08,$codec"'));
      expect(master, contains('CHANNELS="$channels",URI="audio.m3u8"'));
      final only = _lists(video, audio, audioOnly: true);
      expect(only.keys, unorderedEquals(lists.keys));
      for (final name in ['video.m3u8', 'audio.m3u8']) {
        expect(only[name], lists[name]);
      }
      final peak = audio.segments
          .map(
            (segment) =>
                (segment.length * 8 * audio.timescale / segment.duration)
                    .ceil(),
          )
          .reduce((a, b) => a > b ? a : b);
      expect(
        only['master.m3u8'],
        '#EXTM3U\n#EXT-X-VERSION:7\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=$peak,CODECS="$codec"\naudio.m3u8\n',
      );
    });
  }

  test('AAC audio-only leaves both media playlists intact', () async {
    final video = await RangeFixture('avc').inspect();
    final audio = await RangeFixture('aac').inspect();
    final only = _lists(video, audio, audioOnly: true);
    expect(only['master.m3u8'], endsWith('CODECS="mp4a.40.2"\naudio.m3u8\n'));
    expect(only['master.m3u8'], isNot(contains('video')));
    expect(only, hasLength(3));
  });

  test('AV1 without config OBUs derives SDR from the sync sample', () async {
    final fixture = RangeFixture('av1');
    final p = _payload(fixture, 'av1C');
    final colr = _payload(fixture, 'colr');
    // Leave the mandatory four av1C bytes, replacing the OBUs with free.
    ByteData.sublistView(fixture.bytes)
      ..setUint32(p - 8, 12)
      ..setUint32(p + 4, 15);
    fixture.bytes
      ..setRange(p + 8, p + 12, 'free'.codeUnits)
      ..setRange(colr - 4, colr, 'free'.codeUnits);
    final video = await fixture.inspect();
    expect(video.codec, 'av01.0.00M.08');
    expect(video.transferCharacteristics, 1);
    expect(video.videoRange, 'SDR');
    fixture.bytes[_payload(fixture, 'mdat') + 12] = 2;
    await expectLater(fixture.inspect(), throwsA(isA<Fmp4Exception>()));
  });

  for (final name in ['av1', 'flac', 'eac3']) {
    test('$name rechecks later fragment headers before serving', () async {
      final fixture = RangeFixture(name);
      final track = await fixture.inspect();
      final p = latin1.decode(fixture.bytes).lastIndexOf('mdat') + 4;
      expect(p, greaterThan(track.segments.last.start));
      fixture.bytes[p] = 0;
      await expectLater(
        track.validateSegment(
          track.segments.last,
          read: fixture.read,
          cancelled: () => false,
        ),
        throwsA(isA<Fmp4Exception>()),
      );
    });
  }

  // Synthetic configuration records exercise Dolby signaling only.
  for (final (profile, compatibility, range, brand) in [
    (5, 0, 'PQ', null),
    (8, 1, 'PQ', 'db1p'),
    (8, 4, 'HLG', 'db4h'),
  ]) {
    test(
      'Dolby Vision $profile.$compatibility retains its HLS declaration',
      () async {
        final fixture = RangeFixture(range.toLowerCase())
          ..addDolbyConfig(profile, compatibility);
        final video = await fixture.inspect();
        final master = _lists(
          video,
          await RangeFixture('aac').inspect(),
        )['master.m3u8']!;
        expect(master, contains('VIDEO-RANGE=$range'));
        expect(
          master,
          contains(
            brand == null
                ? 'CODECS="dvh1.05.06,mp4a.40.2"'
                : 'SUPPLEMENTAL-CODECS="dvh1.08.06/$brand"',
          ),
        );
      },
    );
  }

  test(
    'JOC uses complexity, not channel count, in the audio rendition',
    () async {
      final source = RangeFixture('eac36');
      final p = _payload(source, 'dec3');
      // Extend dec3 by two bytes and replace the remaining btrt area by free.
      ByteData.sublistView(source.bytes)
        ..setUint32(p - 8, 15)
        ..setUint16(p + 5, 0x0110)
        ..setUint32(p + 7, 18);
      source.bytes.setRange(p + 11, p + 15, 'free'.codeUnits);
      final audio = await source.inspect();
      expect(audio.channelCount, 6);
      expect(audio.jocComplexity, 16);
      final lists = _lists(await _inspect('av1'), audio);
      expect(lists['master.m3u8'], contains('CHANNELS="16/JOC"'));
      expect(lists['master.m3u8'], contains(',ec-3"'));
      source.bytes[p + 6] = 0;
      await expectLater(source.inspect(), throwsA(isA<Fmp4Exception>()));
    },
  );

  for (final (name, box, offset, value) in [
    ('av1', 'av1C', 0, 0x01), // marker
    ('av1', 'av1C', 1, 0x20), // unsupported profile
    ('av1', 'av1C', 2, 0x4c), // conflicting depth
    ('av1', 'av1C', 3, 0x80), // reserved
    ('av1', 'av1C', 5, 0xff), // truncated OBU
    ('av1', 'colr', 7, 16), // PQ
    ('av1', 'colr', 10, 128), // full-range conflict
    ('av1', 'mdat', 12, 18), // in-band HLG
    ('av1', 'mdat', 17, 0x30), // inter frame
    ('flac', 'dfLa', 0, 1), // full-box version
    ('flac', 'dfLa', 4, 0), // no last metadata block
    ('flac', 'dfLa', 7, 33), // STREAMINFO length
    ('flac', 'dfLa', 18, 0), // rate mismatch
    ('flac', 'dfLa', 21, 0), // bit depth mismatch
    ('flac', 'mdat', 0, 0), // sync
    ('eac3', 'dec3', 1, 1), // multiple independent substreams
    ('eac3', 'dec3', 2, 0x60), // sample rate mismatch
    ('eac3', 'dec3', 4, 2), // dependent substream
    ('eac3', 'mdat', 4, 0x3f), // layout mismatch
    ('eac3', 'mdat', 0, 0), // sync
    ('av1', 'sidx', 44, 0x80), // unspecified SAP type
    ('flac', 'tfhd', 7, 2), // wrong track id
  ]) {
    test('rejects $name invalid $box byte $offset', () async {
      final fixture = RangeFixture(name);
      final p = _payload(fixture, box) + offset;
      expect(fixture.bytes[p], isNot(value));
      fixture.bytes[p] = value;
      await expectLater(fixture.inspect(), throwsA(isA<Fmp4Exception>()));
    });
  }
}
