import 'dart:typed_data';

/// Builds a minimal `moov/trak/mdia/minf/stbl/stsd` sample entry with a DV configuration record.
Uint8List initSegment({
  int configProfile = 5,
  int level = 6,
  int compatibility = 0,
  bool rpu = true,
  bool el = false,
  bool bl = true,
  int? transfer,
  int primaries = 9,
  int matrix = 9,
  List<int>? sps,
}) {
  List<int> box(String type, List<int> body) => [
    ...(ByteData(4)..setUint32(0, body.length + 8)).buffer.asUint8List(),
    ...type.codeUnits,
    ...body,
  ];
  final flags =
      (configProfile << 9) |
      (level << 3) |
      (rpu ? 4 : 0) |
      (el ? 2 : 0) |
      (bl ? 1 : 0);
  var bytes = box('dvhe', [
    ...List.filled(78, 0),
    ...box(configProfile == 5 ? 'dvcC' : 'dvvC', [
      1,
      0,
      flags >> 8,
      flags & 0xff,
      (compatibility & 0xf) << 4,
    ]),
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
      ...box('colr', [
        ...'nclx'.codeUnits,
        0,
        primaries,
        0,
        transfer,
        0,
        matrix,
      ]),
  ]);
  bytes = box('stsd', [0, 0, 0, 0, 0, 0, 0, 1, ...bytes]);
  for (final name in ['stbl', 'minf', 'mdia', 'trak', 'moov']) {
    bytes = box(name, bytes);
  }
  return Uint8List.fromList(bytes);
}

/// x265 640x360 test pattern with BT.2020 / ARIB STD-B67.
List<int> hlgSps() {
  const hex =
      '42010102200000030090000003000003003fa005020171f2b6595952930bc05a848904820000030002000003003010';
  return [
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ];
}
