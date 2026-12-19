import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';

final class RangeFixture {
  RangeFixture(this.name)
    : bytes = File('test/fixtures/ios/$name.mp4').readAsBytesSync() {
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

  Future<Uint8List> read(int start, int end) async =>
      bytes.sublist(start, end + 1);

  Future<Fmp4Track> inspect() => inspectFmp4(
    video: name != 'aac',
    initialization: initialization,
    indexRange: indexRange,
    read: read,
    cancelled: () => false,
  );
}
