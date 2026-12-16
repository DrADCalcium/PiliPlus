import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/plugin/pl_player/output/dash/dash_segment_reader.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('预检首段的前缀可直接交付，跨前缀只请求尚未读取的后半段', () async {
    final media = _Media();
    final reader = await media.open();
    final start = reader.track.segments.first.start;
    expect(media.calls, [
      (0, media.initEnd),
      (media.initEnd + 1, start - 1),
      (start, start + 4095),
    ]);
    media.calls.clear();

    expect(await reader.readBytes(0, 0, 7), media.bytesAt(start, start + 7));
    expect(media.calls, isEmpty);
    expect(
      await reader.readBytes(0, 4000, 4200),
      media.bytesAt(start + 4000, start + 4200),
    );
    expect(
      await reader.readBytes(0, 4500, 4600),
      media.bytesAt(start + 4500, start + 4600),
    );
    expect(media.calls, [
      (start + 4096, start + 4200),
      (start + 4500, start + 4600),
    ]);
  });

  test('首次读后续分片只发两次 Range，覆盖整段且范围无重叠', () async {
    final media = _Media();
    final reader = await media.open();
    media.calls.clear();
    final part = reader.track.segments[1];
    expect(
      await reader.readBytes(1, 0, part.length - 1),
      media.bytesAt(part.start, part.end),
    );
    expect(media.calls, [
      (part.start, part.start + 4095),
      (part.start + 4096, part.end),
    ]);
  });

  test('分片短于一次前缀读取时，校验和完整交付只需一个 Range', () async {
    final media = _Media(payloadSize: 100);
    final reader = await media.open();
    media.calls.clear();
    final part = reader.track.segments[1];
    expect(
      await reader.readBytes(1, 0, part.length - 1),
      media.bytesAt(part.start, part.end),
    );
    expect(media.calls, [(part.start, part.end)]);
  });

  test('同段并发共享校验，换段后仍保留已验证状态', () async {
    final media = _Media();
    final reader = await media.open();
    media.calls.clear();
    final part = reader.track.segments[1];
    final gate = Completer<void>();
    media.gate = gate.future;
    final first = reader.readBytes(1, 0, 99);
    final second = reader.readBytes(1, 90, 109);
    expect(media.calls, [(part.start, part.start + 4095)]);
    gate.complete();
    expect(await first, media.bytesAt(part.start, part.start + 99));
    expect(await second, media.bytesAt(part.start + 90, part.start + 109));
    expect(media.calls, hasLength(1));

    await reader.readBytes(2, 0, 7);
    media.calls.clear();
    expect(
      await reader.readBytes(1, 0, 7),
      media.bytesAt(part.start, part.start + 7),
    );
    expect(media.calls, [(part.start, part.start + 7)]);
  });

  test('头部超出 4 KiB 时按需读取，且继续复用验证前缀', () async {
    final media = _Media(secondPadding: 9000);
    final reader = await media.open();
    media.calls.clear();
    final part = reader.track.segments[1];
    expect(
      await reader.readBytes(1, 0, part.length - 1),
      media.bytesAt(part.start, part.end),
    );
    var next = part.start;
    for (final (start, end) in media.calls) {
      expect(start, next);
      next = end + 1;
    }
    expect(next, part.end + 1);
  });

  test('错误时间轴和超限头部均拒绝交付', () async {
    final media = _Media(badSecondDts: true, thirdPadding: 512 * 1024);
    final reader = await media.open();
    media.calls.clear();
    for (final index in [1, 1, 2]) {
      final part = reader.track.segments[index];
      await expectLater(
        reader.readBytes(index, 0, part.length - 1),
        throwsA(isA<Fmp4Exception>()),
      );
    }
    expect(media.calls, [
      for (final index in [1, 1, 2])
        (
          reader.track.segments[index].start,
          reader.track.segments[index].start + 4095,
        ),
    ]);
  });

  test('越界、短读和取消不会交付字节', () async {
    final media = _Media();
    final reader = await media.open();
    final part = reader.track.segments[1];
    media.calls.clear();
    await expectLater(
      reader.readBytes(1, -1, 0),
      throwsA(isA<Fmp4Exception>()),
    );
    await expectLater(
      reader.readBytes(1, 0, part.length),
      throwsA(isA<Fmp4Exception>()),
    );
    expect(media.calls, isEmpty);

    final gate = Completer<void>();
    media.gate = gate.future;
    final pending = reader.readBytes(1, 0, part.length - 1);
    media.cancelled = true;
    gate.complete();
    final cancelled = throwsA(
      isA<DashTransportException>().having(
        (e) => e.kind,
        'kind',
        DashFailureKind.cancelled,
      ),
    );
    await expectLater(pending, cancelled);
    await expectLater(reader.readBytes(0, 0, 7), cancelled);
    expect(media.calls, [(part.start, part.start + 4095)]);

    media
      ..cancelled = false
      ..truncate = true;
    await expectLater(reader.readBytes(1, 0, 7), throwsA(isA<Fmp4Exception>()));
    await expectLater(
      reader.readBytes(0, 4500, 4600),
      throwsA(isA<Fmp4Exception>()),
    );
  });

  test('本机 HTTP 服务交付完整分片和跨前缀 Range', () async {
    final media = _Media(payloadSize: 1024 * 1024);
    final reader = await media.open();
    final part = reader.track.segments[1];
    final transport = DashTransport(
      videoUris: [Uri.https('video.example.com', '/track')],
      audioUris: [Uri.https('audio.example.com', '/track')],
    );
    addTearDown(transport.close);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => client.close(force: true));
    final manifest = await transport.serve({
      'audio-1.m4s': reader.resourceAt(1),
    });
    final uri = manifest.resolve('audio-1.m4s');

    media.calls.clear();
    final full = await (await client.getUrl(uri)).close();
    expect(full.statusCode, HttpStatus.ok);
    expect(full.contentLength, part.length);
    expect(await _body(full), media.bytesAt(part.start, part.end));
    expect(media.calls, [
      (part.start, part.start + 4095),
      (part.start + 4096, part.start + 1024 * 1024 - 1),
      (part.start + 1024 * 1024, part.end),
    ]);

    media.calls.clear();
    final request = await client.getUrl(uri);
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=4000-4200');
    final partial = await request.close();
    expect(partial.statusCode, HttpStatus.partialContent);
    expect(
      partial.headers.value(HttpHeaders.contentRangeHeader),
      'bytes 4000-4200/${part.length}',
    );
    expect(
      await _body(partial),
      media.bytesAt(part.start + 4000, part.start + 4200),
    );
    expect(media.calls, [(part.start + 4096, part.start + 4200)]);
  });
}

Future<Uint8List> _body(HttpClientResponse response) async {
  final bytes = await response.fold(BytesBuilder(copy: false), (data, part) {
    data.add(part);
    return data;
  });
  return bytes.takeBytes();
}

extension on DashSegmentReader {
  Future<List<int>> readBytes(int index, int start, int end) async {
    final chunks = await read(index, start, end);
    return chunks.expand((chunk) => chunk).toList();
  }
}

/// A structurally valid fragmented AAC track with opaque payload bytes.
/// Only the container and Range handling are exercised.
final class _Media {
  _Media({
    int payloadSize = 5000,
    int secondPadding = 0,
    int thirdPadding = 0,
    bool badSecondDts = false,
  }) {
    const timescale = 48000;
    const frameDuration = 1024;
    final mp4a = Uint8List(28);
    ByteData.sublistView(mp4a)
      ..setUint16(6, 1)
      ..setUint16(16, 2)
      ..setUint16(18, 16)
      ..setUint32(24, timescale << 16);
    final config = _descriptor(5, [0x11, 0x90]);
    final decoder = _descriptor(4, [0x40, ...Uint8List(12), ...config]);
    final esds = _box('esds', [
      ..._words([0]),
      ..._descriptor(3, [0, 1, 0, ...decoder]),
    ]);
    final stsd = _box('stsd', [
      ..._words([0, 1]),
      ..._box('mp4a', [...mp4a, ...esds]),
    ]);
    final mdia = _box('mdia', [
      ..._box('mdhd', _words([0, 0, 0, timescale, 0, 0])),
      ..._box('hdlr', [...Uint8List(8), ...'soun'.codeUnits, ...Uint8List(12)]),
      ..._box('minf', _box('stbl', stsd)),
    ]);
    final tkhd = Uint8List(84);
    ByteData.sublistView(tkhd).setUint32(12, 1);
    final init = [
      ..._box('ftyp', [
        ...'iso6'.codeUnits,
        ..._words([0]),
        ...'iso6'.codeUnits,
      ]),
      ..._box('moov', [
        ..._box('mvhd', [
          ..._words([0, 0, 0, timescale]),
          ...Uint8List(84),
        ]),
        ..._box('trak', [..._box('tkhd', tkhd), ...mdia]),
        ..._box(
          'mvex',
          _box('trex', _words([0, 1, 1, frameDuration, payloadSize, 0])),
        ),
      ]),
    ];
    initEnd = init.length - 1;

    Uint8List fragment(int index, int padding, {int dtsDelta = 0}) {
      List<int> moof(int dataOffset) => _box('moof', [
        ..._box('mfhd', _words([0, index + 1])),
        ..._box('traf', [
          ..._box('tfhd', _words([0x020000, 1])),
          ..._box('tfdt', _words([0, index * frameDuration + dtsDelta])),
          ..._box('trun', _words([1, 1, dataOffset])),
        ]),
      ]);
      return Uint8List.fromList([
        if (padding > 0) ..._box('free', Uint8List(padding)),
        ...moof(moof(0).length + 8),
        ..._box('mdat', List.generate(payloadSize, (i) => (i + index) & 0xff)),
      ]);
    }

    final segments = [
      fragment(0, 0),
      fragment(1, secondPadding, dtsDelta: badSecondDts ? 1 : 0),
      fragment(2, thirdPadding),
    ];
    final index = _box(
      'sidx',
      _words([
        0,
        1,
        timescale,
        0,
        0,
        segments.length,
        for (final segment in segments) ...[
          segment.length,
          frameDuration,
          0x90000000,
        ],
      ]),
    );
    indexEnd = initEnd + index.length;
    bytes = Uint8List.fromList([
      ...init,
      ...index,
      for (final part in segments) ...part,
    ]);
  }

  late final Uint8List bytes;
  late final int initEnd;
  late final int indexEnd;
  final calls = <(int, int)>[];
  Future<void>? gate;
  bool cancelled = false;
  bool truncate = false;

  Uint8List bytesAt(int start, int end) =>
      Uint8List.sublistView(bytes, start, end + 1);

  Future<Uint8List> read(int start, int end) async {
    calls.add((start, end));
    if (gate case final pending?) await pending;
    return bytesAt(start, truncate ? end - 1 : end);
  }

  Future<DashSegmentReader> open() async {
    final result = await inspectFmp4(
      video: false,
      initialization: '0-$initEnd',
      indexRange: '${initEnd + 1}-$indexEnd',
      read: read,
      cancelled: () => cancelled,
    );
    return DashSegmentReader(
      track: result.track,
      firstSegmentPrefix: result.firstSegmentPrefix,
      read: read,
      isCancelled: () => cancelled,
    );
  }
}

List<int> _descriptor(int tag, List<int> body) => [tag, body.length, ...body];
List<int> _box(String type, List<int> body) => [
  ..._words([body.length + 8]),
  ...type.codeUnits,
  ...body,
];

Uint8List _words(List<int> values) {
  final data = ByteData(values.length * 4);
  for (var index = 0; index < values.length; index++) {
    data.setUint32(index * 4, values[index]);
  }
  return data.buffer.asUint8List();
}
