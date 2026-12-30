import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/system_sdr.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/hls_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

extension on RangeFixture {
  int payload(String type, {bool last = false}) {
    final text = latin1.decode(bytes);
    final p = last ? text.lastIndexOf(type) : text.indexOf(type);
    if (p < 4) throw StateError('Missing fixture box $type');
    return p + 4;
  }

  ByteData get data => ByteData.sublistView(bytes);

  // sidx uses moof-relative offsets, so growing the init does not affect
  // the media fragments. Update every parent size, including the box itself.
  RangeFixture appendTo(List<String> boxes, List<int> extra) {
    var end = 0;
    var cursor = 0;
    for (final box in boxes) {
      final start = latin1.decode(bytes).indexOf(box, cursor) - 4;
      if (start < 0) throw StateError('Missing nested box $box');
      cursor = start + 8;
      final length = data.getUint32(start);
      end = start + length;
      data.setUint32(start, length + extra.length);
    }
    return RangeFixture(
      name,
      data: Uint8List.fromList([
        ...bytes.take(end),
        ...extra,
        ...bytes.skip(end),
      ]),
    );
  }
}

Map<String, String> lists(Fmp4Track v, Fmp4Track a) => buildHlsManifests(
  video: v,
  audio: a,
  videoBandwidth: 1000000,
  audioBandwidth: 96000,
  audioFrameDurationTicks: a.audioFrameDurationTicks,
  frameRate: 60,
);

void main() {
  test(
    'portrait 60 fps keeps all five presentation intervals through EOF',
    () async {
      final source = RangeFixture('portrait60');
      final video = await source.inspect();
      final audio = await RangeFixture('silence24').inspect();
      expect(video.editMediaTime, 533);
      expect(video.segments.map((s) => s.duration), [
        80000,
        80000,
        80000,
        80000,
        59201,
      ]);
      expect(
        lists(video, audio)['master.m3u8'],
        contains('RESOLUTION=1080x1920'),
      );
      for (final (track, fixture) in [
        (video, source),
        (audio, RangeFixture('silence24')),
      ]) {
        expect(track.segments, hasLength(5));
        for (final segment in track.segments) {
          final actual = await track.validateSegment(
            segment,
            read: fixture.read,
            cancelled: () => false,
          );
          expect(actual.duration, segment.duration);
          expect(actual.pts, segment.pts);
        }
      }
    },
  );

  test(
    'a final decode discrepancy requires exact presentation boundaries',
    () async {
      final source = RangeFixture('portrait60');
      final track = await source.inspect();
      final trun = source.payload('trun', last: true);
      final lastCto = trun + 24 + 12 * (source.data.getUint32(trun + 4) - 1);
      final tfdt = source.payload('tfdt', last: true);
      for (final offset in [lastCto, tfdt + 8, trun + 20, trun + 24]) {
        final original = source.data.getUint32(offset);
        source.data.setUint32(offset, original + 1);
        await expectLater(
          track.validateSegment(
            track.segments.last,
            read: source.read,
            cancelled: () => false,
          ),
          throwsA(isA<Fmp4Exception>()),
          reason: 'modified field at $offset',
        );
        source.data.setUint32(offset, original);
      }
      // Even a matching PTS interval cannot exceed the observed 1-tick spread.
      source.data
        ..setUint32(source.payload('sidx') + 36 + 4 * 12, 59202)
        ..setUint32(lastCto, 535);
      final changed = await source.inspect();
      await expectLater(
        changed.validateSegment(
          changed.segments.last,
          read: source.read,
          cancelled: () => false,
        ),
        throwsA(isA<Fmp4Exception>()),
      );
    },
  );

  test(
    '125 preference selects 116 SDR with B-frames and no false A/V delay',
    () async {
      final source = RangeFixture('avc60');
      final original = source.bytes.toList();
      final video = await source.inspect();
      final audio = await RangeFixture('silence').inspect();
      expect(source.bytes, original);
      expect(video.segments.first.sampleCount, 60);
      expect(video.segments.first.sampleDuration, isNull);
      expect(video.editMediaTime, 528);
      expect(video.segments.first.pts, 528);
      expect(video.presentationStart, 0);
      expect(checkFmp4Alignment(video, audio).startOffsetMicros, 0);
      expect(latin1.decode(video.initBytes), isNot(contains('udta')));
      expect(latin1.decode(video.initBytes), contains('elst'));
      expect(audio.channelCount, 2);
      final selection = TrackSelection(
        125,
        VideoItem(
          id: 116,
          quality: VideoQuality.fromCode(116),
          width: 1920,
          height: 1080,
          codecs: 'avc1.64002A',
          frameRate: '60',
        ),
      );
      expect(
        SystemSdr.confirmedVideo(
          selection,
          const PlaybackCapabilities(iosMajor: 15),
          video,
        ),
        isTrue,
      );
      final master = lists(video, audio)['master.m3u8']!;
      expect(master, contains('RESOLUTION=1920x1080,FRAME-RATE=60.000'));
      expect(master, contains('VIDEO-RANGE=SDR'));
      expect(master, contains('avc1.64002A,mp4a.40.2'));
    },
  );

  test(
    'single version 1 edit and zero audio edit retain the timeline',
    () async {
      final video = RangeFixture('avc60')
          .appendTo(['moov', 'trak', 'edts', 'elst'], List.filled(8, 0));
      final p = video.payload('elst');
      video.data
        ..setUint32(p, 0x01000000)
        ..setUint64(p + 8, 0)
        ..setUint64(p + 16, 528)
        ..setUint32(p + 24, 0x10000);
      expect((await video.inspect()).editMediaTime, 528);
      final audio = RangeFixture('silence').appendTo(
        ['moov', 'trak'],
        [
          0,
          0,
          0,
          36,
          ...'edts'.codeUnits,
          0,
          0,
          0,
          28,
          ...'elst'.codeUnits,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
          0,
        ],
      );
      expect((await audio.inspect()).editMediaTime, 0);
    },
  );

  for (final (box, offset, value) in [
    ('elst', 0, 1),
    ('elst', 4, 2),
    ('elst', 8, 1),
    ('elst', 12, 529),
    ('elst', 12, 0xffffffff),
    ('elst', 16, 0x20000),
    ('trep', 0, 1),
    ('trep', 4, 2),
    ('pasp', 0, 0),
    ('pasp', 4, 0),
    ('sidx', 36, 15999),
    ('trun', 12, 0x01010000),
    ('trun', 20, 1),
  ]) {
    test(
      'rejects inconsistent $box +$offset value $value with track and stage',
      () async {
        final source = RangeFixture('avc60');
        source.data.setUint32(source.payload(box) + offset, value);
        await expectLater(
          source.inspect(),
          throwsA(
            isA<Fmp4Exception>().having(
              (e) => e.message,
              'stage',
              matches(r'^视频轨 · (初始化段|分片索引|首段) · '),
            ),
          ),
        );
      },
    );
  }

  test(
    'duplicate edits and nonempty track extensions are not ignored',
    () async {
      final original = RangeFixture('avc60');
      final p = original.payload('edts') - 8;
      final duplicate = original.appendTo([
        'moov',
        'trak',
      ], original.bytes.sublist(p, p + 36));
      await expectLater(duplicate.inspect(), throwsA(isA<Fmp4Exception>()));
      final bad = RangeFixture('silence')
          .appendTo(['moov', 'mvex', 'trep'], [1, 2, 3, 4]);
      await expectLater(
        bad.inspect(),
        throwsA(
          isA<Fmp4Exception>().having(
            (e) => e.message,
            'audio',
            startsWith('音频轨 · 初始化段'),
          ),
        ),
      );
    },
  );

  test(
    'display width needs matching pixel aspect, coded width is retained',
    () async {
      final source = RangeFixture('avc60');
      final p = source.payload('pasp');
      final w = source.payload('tkhd') + 76;
      source.data
        ..setUint32(w, (1920 * 640 * 65536) ~/ 639)
        ..setUint32(p, 640)
        ..setUint32(p + 4, 639);
      expect((await source.inspect()).width, 1920);
      source.data.setUint32(w, 1923 << 16);
      expect((await source.inspect()).width, 1920);
      source.data.setUint32(w, 1927 << 16);
      await expectLater(source.inspect(), throwsA(isA<Fmp4Exception>()));
    },
  );

  test(
    'only reordered VFR presentation boundaries get a bounded millisecond',
    () async {
      final source = RangeFixture('avc60');
      final track = await source.inspect();
      final p = source.payload('trun', last: true);
      final count = source.data.getUint32(p + 4);
      expect(source.data.getUint32(p), 0xb05);
      Future<Fmp4Segment> verify() => track.validateSegment(
        track.segments.last,
        read: source.read,
        cancelled: () => false,
      );
      for (var i = 0; i < count; i++) {
        final cto = p + 24 + i * 12;
        source.data.setUint32(cto, source.data.getUint32(cto) + 16);
      }
      expect((await verify()).pts, track.segments.last.pts + 16);
      source.data.setUint32(p + 24, source.data.getUint32(p + 24) + 1);
      await expectLater(verify(), throwsA(isA<Fmp4Exception>()));
      source.data.setUint32(p + 24, source.data.getUint32(p + 24) - 1);
      source.bytes[source.payload('tfdt', last: true) + 11] ^= 1;
      await expectLater(verify(), throwsA(isA<Fmp4Exception>()));
    },
  );

  test(
    'AAC tail padding does not weaken start and total duration checks',
    () async {
      final video = await RangeFixture('avc60').inspect();
      final source = RangeFixture('silence');
      final last = source.payload('sidx') + 48;
      // 1.999 seconds of video and an additional 82.5 ms of audio.
      source.data.setUint32(last, 1999 * 48 + 3960 - 48128);
      final padded = await source.inspect();
      expect(lists(video, padded), contains('master.m3u8'));
      source.data.setUint32(last, source.data.getUint32(last) + 4800);
      final long = await source.inspect();
      expect(() => lists(video, long), throwsFormatException);
      final late = RangeFixture('silence');
      late.data
        ..setUint64(late.payload('sidx') + 12, 1920)
        ..setUint64(late.payload('tfdt') + 4, 1920);
      final delayed = await late.inspect();
      expect(() => lists(video, delayed), throwsFormatException);
    },
  );

  test(
    'AV1 metadata may precede a keyframe but never replace its sequence header',
    () async {
      const metadata = [0x2a, 2, 6, 0x80];
      final source = RangeFixture('av1').appendTo([
        'moov',
        'trak',
        'mdia',
        'minf',
        'stbl',
        'stsd',
        'av01',
        'av1C',
      ], metadata);
      final p = source.payload('mdat');
      final prefix = source.bytes.sublist(p, p + 18);
      source.bytes
        ..setRange(p, p + 4, metadata)
        ..setRange(p + 4, p + 22, prefix);
      source.bytes[p + 4 + 16] -= 4;
      expect((await source.inspect()).videoRange, 'SDR');
      source.bytes[p + 2] = 1;
      await expectLater(source.inspect(), throwsA(isA<Fmp4Exception>()));
      source.bytes[p + 2] = 6;
      source.bytes[p + 4] = 0x32;
      await expectLater(source.inspect(), throwsA(isA<Fmp4Exception>()));
    },
  );
}
