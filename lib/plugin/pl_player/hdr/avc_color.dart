import 'dart:typed_data';

import 'package:PiliPlus/plugin/pl_player/hdr/nal_reader.dart';

/// Read just the 8-bit AVC profiles used by the SDR system path (H.264
/// 7.3.2.1.1 and Annex E). Never infer a transfer function from resolution.
NalColor? readAvcSpsColor(Uint8List nal, int profile) {
  if (nal.length < 5 ||
      nal[0] & 0x9f != 7 ||
      nal[1] != profile ||
      !const {66, 77, 100}.contains(profile)) {
    return null;
  }
  try {
    final bits = NalBitReader(nal, headerBytes: 1)..skipBits(24);
    if (bits.readUe() > 31) return null; // seq_parameter_set_id
    if (profile == 100) {
      if (bits.readUe() != 1 || bits.readUe() != 0 || bits.readUe() != 0) {
        return null; // Only 8-bit 4:2:0.
      }
      bits.skipBits(1);
      if (bits.readBit() == 1) {
        for (var list = 0; list < 8; list++) {
          if (bits.readBit() == 0) continue;
          var scale = 8;
          final count = list < 6 ? 16 : 64;
          for (var n = 0; n < count && scale != 0; n++) {
            scale = (scale + bits.readSe()) & 255;
          }
        }
      }
    }
    if (bits.readUe() > 12) return null; // log2_max_frame_num_minus4
    final order = bits.readUe();
    if (order == 0) {
      if (bits.readUe() > 12) return null;
    } else if (order == 1) {
      bits
        ..skipBits(1)
        ..readSe()
        ..readSe();
      final count = bits.readUe();
      if (count > 255) return null;
      for (var i = 0; i < count; i++) {
        bits.readSe();
      }
    } else if (order != 2) {
      return null;
    }
    bits
      ..readUe() // max_num_ref_frames
      ..skipBits(1)
      ..readUe() // pic_width_in_mbs_minus1
      ..readUe(); // pic_height_in_map_units_minus1
    if (bits.readBit() == 0) bits.skipBits(1);
    bits.skipBits(1); // direct_8x8_inference_flag
    if (bits.readBit() == 1) {
      for (var side = 0; side < 4; side++) {
        bits.readUe();
      }
    }
    return bits.readBit() == 1 ? readVuiColor(bits) : null;
  } on FormatException {
    return null;
  }
}
