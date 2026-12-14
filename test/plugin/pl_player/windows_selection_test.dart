import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dv_probe.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/windows_selection.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

VideoItem track(
  int id,
  String codec, {
  String? url = 'https://example.org/video',
}) => VideoItem(
  id: id,
  quality: VideoQuality.fromCode(id),
  codecs: codec,
  baseUrl: url,
);

Uint8List initSegment(
  int profile,
  int compatibility,
  int? transfer, {
  List<int>? sps,
}) {
  List<int> box(String type, List<int> body) => [
    0,
    0,
    0,
    body.length + 8,
    ...type.codeUnits,
    ...body,
  ];
  var bytes = box('dvhe', [
    ...List.filled(78, 0),
    ...box('dvvC', [1, 0, profile << 1, 7 << 3 | 5, compatibility << 4]),
    if (sps != null)
      ...box('hvcC', [
        1,
        ...List.filled(21, 0),
        1,
        33,
        0,
        1,
        0,
        sps.length,
        ...sps,
      ]),
    if (transfer != null)
      ...box('colr', [...'nclx'.codeUnits, 0, 9, 0, transfer, 0, 9, 0]),
  ]);
  bytes = box('stsd', [0, 0, 0, 0, 0, 0, 0, 1, ...bytes]);
  for (final name in ['stbl', 'minf', 'mdia', 'trak', 'moov']) {
    bytes = box(name, bytes);
  }
  return Uint8List.fromList(bytes);
}

void main() {
  final sdr = track(80, 'avc1.1');
  final hdr = track(125, 'hev1.2');
  final p5 = track(126, 'dvhe.05.06');
  final p8 = track(126, 'dvh1.08.07');
  WindowsSelection? choose(
    List<VideoItem> tracks, {
    int q = 126,
    bool? active = true,
    WindowsRange policy = WindowsRange.dolby,
    bool manual = false,
    Map<VideoItem, StreamMetadata> evidence = const {},
    WindowsSelection? failed,
  }) => WindowsSelection.choose(
    tracks: tracks,
    requested: q,
    hdrActive: active,
    codecs: [.HEVC, .AVC],
    policy: policy,
    manual: manual,
    verified: evidence,
    failed: failed,
    failure: failed == null ? null : '测试失败',
  );

  test('menu-only quality and unsupported codecs cannot win', () {
    final list = [track(125, 'unknown'), sdr, track(80, 'hvc1')];
    final result = VideoUtils.findTargetVideo(
      list,
      126,
      [126, 125, 80],
      [],
      [.HEVC],
    );
    expect(result.$1, 80);
    expect(result.$3, VideoDecodeFormatType.HEVC);
    expect(result.$4, list.last);
    list.merge([hdr, hdr]);
    expect(choose(list)?.video, hdr);
    expect(list.where((e) => e == hdr), hasLength(1));
  });

  test('no candidate when URL, codec or track unavailable', () {
    expect(choose([]), isNull);
    expect(choose([track(80, 'avc1', url: null), track(80, '')]), isNull);
    expect(choose([p5]), isNull);
    expect(choose([p5, hdr], q: 80), isNull);
    expect(choose([sdr], q: 127)?.reason, isNull);
    expect(choose([hdr], policy: WindowsRange.sdr), isNull);
  });

  test('P5 and unverified P8 fall back to independent HDR then SDR', () {
    expect(choose([sdr, p5, hdr])?.video, hdr);
    expect(choose([p8, hdr, sdr])?.video, hdr);
    expect(choose([p5, sdr])?.video, sdr);
    expect(choose([p5, hdr, sdr], active: null)?.video, sdr);
    expect(choose([p5, hdr, sdr], active: false)?.video, sdr);
    expect(choose([p5, hdr, sdr], policy: WindowsRange.sdr)?.video, sdr);
    expect(choose([hdr, sdr], policy: WindowsRange.auto)?.native, isTrue);
  });

  test('DV output failures only advance to independent HDR then SDR', () {
    final tracks = [p8, hdr, sdr];
    final evidence = {p8: readDvEntry(initSegment(8, 4, 18))!};
    final dv = choose(tracks, q: 127, evidence: evidence)!;
    expect(dv.baseTransfer, 'hlg');
    expect(
      choose(tracks, policy: WindowsRange.hdr, evidence: evidence)?.video,
      hdr,
    );
    expect(
      choose(
        tracks,
        policy: WindowsRange.hdr,
        manual: true,
        evidence: evidence,
      )?.video,
      p8,
    );
    final retry = choose(tracks, failed: dv, evidence: evidence)!;
    expect(retry.video, hdr);
    expect(retry.native, isTrue);
    final last = choose(tracks, q: 125, failed: retry)!;
    expect(last.requested, 127);
    expect(last.video, sdr);
    expect(last.diagnostics, hasLength(2));
    expect(choose(tracks, failed: last), isNull);
    expect(choose(tracks, failed: dv, active: false)?.video, sdr);
    expect(choose([p8, sdr], failed: dv)?.video, sdr);
    expect(choose([p8, hdr], failed: retry), isNull);
    expect(
      choose(
        tracks,
        manual: true,
        policy: WindowsRange.auto,
        evidence: evidence,
      )?.video,
      p8,
    );
  });

  test('HLG SPS without colr, and conflicting or absent signals', () {
    // x265 640x360 test pattern with BT.2020 / ARIB STD-B67.
    const hex =
        '42010102200000030090000003000003003fa005020171f2b6595952930bc05a848904820000030002000003003010';
    final sps = [
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ];
    final meta = readDvEntry(initSegment(8, 4, null, sps: sps))!;
    expect(meta.isHlgCompatible, isTrue);
    expect(readDvEntry(initSegment(8, 4, 16, sps: sps)), isNull);
    final pending = readDvEntry(initSegment(8, 4, null))!;
    expect(pending.hasVerifiedBaseLayer, isFalse);
    expect(baseLayerTransfer(pending), 'hlg');
    expect(baseLayerTransfer(readDvEntry(initSegment(8, 4, 16))!), isNull);
    expect(baseLayerTransfer(readDvEntry(initSegment(5, 4, null))!), isNull);
    expect(baseLayerTransfer(StreamMetadata.fromCodec('dvhe.08.07')), isNull);
  });

  test(
    'bounded prefix reads, PascalCase DASH ranges, redirect restrictions',
    () async {
      final video = VideoItem.fromJson({
        'id': 126,
        'SegmentBase': {'Initialization': '0-818', 'IndexRange': '819-980'},
      }, null);
      expect(dvPrefixLength(video), 819);
      video.segmentBase = {'index_range': '819-980'};
      expect(dvPrefixLength(video), 819);
      video.segmentBase = null;
      expect(dvPrefixLength(video), 256 * 1024);
      expect(
        await readDvPrefix(
          Stream.fromIterable([
            [1, 2],
            [3, 4],
            [5],
          ]),
          3,
        ),
        [1, 2, 3],
      );
      final from = Uri.parse('https://a.bilivideo.com');
      expect(
        allowDvRedirect(from, Uri.parse('https://b.bilivideo.com/media')),
        isTrue,
      );
      for (final url in [
        'http://a.bilivideo.com',
        'https://bilivideo.com.example.org',
        'https://127.0.0.1',
        'https://a.bilivideo.com:1234/',
      ]) {
        expect(allowDvRedirect(from, Uri.parse(url)), isFalse);
      }
    },
  );

  test('probe retries a backup and never includes signed addresses', () async {
    final item = track(126, 'hvc1.2', url: 'https://a.example.org/?secret=1')
      ..backupUrl = ['https://b.example.org/?secret=2'];
    final result = await probeDv(
      item,
      fetch: (uri, length) async {
        if (uri.host.startsWith('a.')) throw HttpException(uri.toString());
        return initSegment(8, 4, 18);
      },
    );
    expect(result.metadata?.isHlgCompatible, isTrue);
    expect(result.attempts, 2);
    expect(result.playbackUri?.host, 'b.example.org');
    expect(result.report, isNot(contains('secret')));
    final blocked = await probeDv(
      p5,
      fetch: (_, _) async => throw StateError('unexpected'),
    );
    expect(blocked.attempts, 0);
    expect(blocked.report, contains('Profile 5'));
  });

  test('manual and network ceilings override output preferences', () {
    expect(choose([p5, hdr, sdr], q: 80)?.video, sdr);
    final ultra = track(127, 'av01');
    expect(choose([ultra, hdr, sdr], q: 127, manual: true)?.video, ultra);
    expect(
      choose([ultra, hdr, sdr], q: 127, policy: WindowsRange.hdr)?.video,
      hdr,
    );
  });

  test(
    'MP4 initialization verifies matching compatibility and transfer only',
    () {
      for (final (id, transfer) in [(1, 16), (4, 18)]) {
        final bytes = initSegment(8, id, transfer);
        final meta = readDvEntry(bytes)!;
        expect(meta.hasVerifiedBaseLayer, isTrue);
        final result = choose([p8, hdr], evidence: {p8: meta});
        expect(result?.video, p8);
        expect(result?.baseTransfer, id == 1 ? 'pq' : 'hlg');
        expect(choose([p5, hdr], evidence: {p5: meta})?.video, hdr);
        for (var i = 0; i < bytes.length; i++) {
          expect(readDvEntry(Uint8List.sublistView(bytes, 0, i)), isNull);
        }
      }
      expect(readDvEntry(initSegment(8, 1, 18))?.hasVerifiedBaseLayer, isFalse);
      expect(readDvEntry(initSegment(5, 1, 16))?.hasVerifiedBaseLayer, isFalse);
    },
  );
}
