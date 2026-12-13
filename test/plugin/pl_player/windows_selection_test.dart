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

Uint8List initSegment(int profile, int compatibility, int transfer) {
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
  }) => WindowsSelection.choose(
    tracks: tracks,
    requested: q,
    hdrActive: active,
    codecs: [.HEVC, .AVC],
    policy: policy,
    manual: manual,
    verified: evidence,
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
    expect(choose([hdr, sdr], policy: WindowsRange.auto)?.native, isFalse);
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
