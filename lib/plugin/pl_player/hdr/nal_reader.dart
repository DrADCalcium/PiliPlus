import 'dart:typed_data';

typedef NalColor = ({int primaries, int transfer, int matrix, bool fullRange});

/// The video signal section is identical for H.264 and H.265.
NalColor? readVuiColor(
  NalBitReader reader,
) {
  if (reader.readBit() == 1) {
    // aspect_ratio_info_present_flag
    final aspectRatioIdc = reader.readBits(8);
    if (aspectRatioIdc == 255) reader.skipBits(32); // sar_width, sar_height
  }

  if (reader.readBit() == 1) {
    reader.readBit(); // overscan_appropriate_flag
  }

  if (reader.readBit() == 0) return null; // video_signal_type_present_flag
  reader.skipBits(3); // video_format
  final fullRange = reader.readBit() == 1;
  if (reader.readBit() == 0) return null; // colour_description_present_flag

  return (
    primaries: reader.readBits(8),
    transfer: reader.readBits(8),
    matrix: reader.readBits(8),
    fullRange: fullRange,
  );
}

Uint8List _removeEmulationPrevention(Uint8List nal, int headerBytes) {
  final rbsp = Uint8List(nal.length - headerBytes);
  var outputLength = 0;
  var zeroCount = 0;

  for (var i = headerBytes; i < nal.length; i++) {
    final byte = nal[i];
    if (zeroCount >= 2 && byte == 0x03) {
      // The next byte is RBSP data even if it is another 0x03.
      zeroCount = 0;
      continue;
    }
    rbsp[outputLength++] = byte;
    zeroCount = byte == 0 ? zeroCount + 1 : 0;
  }

  return outputLength == rbsp.length
      ? rbsp
      : Uint8List.sublistView(rbsp, 0, outputLength);
}

final class NalBitReader {
  NalBitReader(Uint8List nal, {required int headerBytes})
    : _bytes = _removeEmulationPrevention(nal, headerBytes);

  final Uint8List _bytes;
  var _bitOffset = 0;

  int get _bitLength => _bytes.length * 8;

  int readBit() {
    if (_bitOffset >= _bitLength) {
      throw const FormatException('Truncated NAL RBSP');
    }
    final byte = _bytes[_bitOffset >> 3];
    final bit = (byte >> (7 - (_bitOffset & 7))) & 1;
    _bitOffset++;
    return bit;
  }

  int readBits(int count) {
    if (count < 0 || count > 32 || _bitOffset + count > _bitLength) {
      throw const FormatException('Truncated NAL RBSP');
    }
    var value = 0;
    for (var i = 0; i < count; i++) {
      value = (value << 1) | readBit();
    }
    return value;
  }

  void skipBits(int count) {
    if (count < 0 || _bitOffset + count > _bitLength) {
      throw const FormatException('Truncated NAL RBSP');
    }
    _bitOffset += count;
  }

  int readUe() {
    var leadingZeros = 0;
    while (readBit() == 0) {
      leadingZeros++;
      if (leadingZeros > 31) {
        throw const FormatException('Invalid Exp-Golomb value');
      }
    }
    if (leadingZeros == 0) return 0;
    return ((1 << leadingZeros) - 1) + readBits(leadingZeros);
  }

  int readSe() {
    final codeNum = readUe();
    return (codeNum & 1) == 0 ? -(codeNum >> 1) : (codeNum + 1) >> 1;
  }
}
