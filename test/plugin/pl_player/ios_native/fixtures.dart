import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';

final class RangeFixture {
  RangeFixture(this.name, {Uint8List? data})
    : bytes = data ?? File('test/fixtures/ios/$name.mp4').readAsBytesSync() {
    final data = ByteData.sublistView(bytes);
    var offset = 0;
    while (data.getUint32(offset + 4) != 0x73696478) {
      final size = data.getUint32(offset);
      if (size < 8) throw const FormatException('missing sidx');
      offset += size;
    }
    initialization = '0-${offset - 1}';
    indexRange = '$offset-${offset + data.getUint32(offset) - 1}';
  }

  final String name;
  final Uint8List bytes;
  late final String initialization;
  late final String indexRange;

  // Synthetic configuration only. No Dolby Vision frame data is generated.
  void addDolbyConfig(int profile, int compatibility) {
    int payload(String name) {
      final index = latin1.decode(bytes).indexOf(name);
      if (index < 0) throw FormatException('missing $name');
      return index + 4;
    }

    final p = payload('pasp');
    if (profile == 5) {
      final entry = payload('hvc1');
      bytes.setRange(entry - 4, entry, 'dvh1'.codeUnits);
    }
    final flags = (profile << 9) | (6 << 3) | 5;
    bytes.setRange(p - 4, p + 8, [
      ...(profile == 5 ? 'dvcC' : 'dvvC').codeUnits,
      1,
      0,
      flags >> 8,
      flags & 0xff,
      compatibility << 4,
      0,
      0,
      0,
    ]);
  }

  Future<Uint8List> read(int start, int end) async =>
      bytes.sublist(start, end + 1);

  Future<Fmp4Track> inspect() => inspectFmp4(
    video: !const {
      'aac',
      'silence',
      'silence24',
      'eac3',
      'eac36',
      'flac',
      'flac96',
    }.contains(name),
    initialization: initialization,
    indexRange: indexRange,
    read: read,
    cancelled: () => false,
  );
}
