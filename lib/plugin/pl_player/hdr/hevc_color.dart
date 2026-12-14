import 'dart:typed_data';

/// Reads the H.273 colour description from an HEVC SPS carried by [hvcc].
///
/// [hvcc] must be a complete `hvcC` payload without the enclosing box header.
/// The first SPS array with a decodable VUI colour description wins. Emulation
/// prevention bytes are removed before the SPS is parsed.
///
/// Returns the raw `colour_primaries`, `transfer_characteristics` and
/// `matrix_coeffs` values, or null when the payload is malformed, truncated,
/// has no SPS, or the SPS has no VUI colour description. Parsing never throws.
({int primaries, int transfer, int matrix})? readHevcColor(Uint8List hvcc) {
  try {
    // configurationVersion + 22 bytes of fixed hvcC fields.
    if (hvcc.length < 23 || hvcc[0] != 1) return null;

    final data = ByteData.sublistView(hvcc);
    final arrayCount = hvcc[22];
    var offset = 23;

    for (var array = 0; array < arrayCount; array++) {
      if (offset + 3 > hvcc.length) return null;
      final nalType = hvcc[offset] & 0x3f;
      final nalCount = data.getUint16(offset + 1);
      offset += 3;

      for (var nal = 0; nal < nalCount; nal++) {
        if (offset + 2 > hvcc.length) return null;
        final nalLength = data.getUint16(offset);
        offset += 2;
        if (nalLength < 3 || offset + nalLength > hvcc.length) return null;

        if (nalType == 33) {
          try {
            final color = _readSpsColor(
              Uint8List.sublistView(hvcc, offset, offset + nalLength),
            );
            if (color != null) return color;
          } catch (_) {
            // A broken SPS must not prevent a later SPS from being used.
          }
        }
        offset += nalLength;
      }
    }
  } catch (_) {
    // Unsigned lengths, truncated RBSPs, and invalid Exp-Golomb values all
    // mean there is no colour description that can be trusted.
  }
  return null;
}

({int primaries, int transfer, int matrix})? _readSpsColor(
  Uint8List nal,
) {
  if (nal.length < 3 || (nal[0] & 0x80) != 0) return null;
  if (((nal[0] >> 1) & 0x3f) != 33 || (nal[1] & 7) == 0) return null;

  final reader = _BitReader(_removeEmulationPrevention(nal))
    ..skipBits(4); // sps_video_parameter_set_id
  final maxSubLayersMinus1 = reader.readBits(3);
  if (maxSubLayersMinus1 > 6) return null;
  reader.skipBits(1); // sps_temporal_id_nesting_flag
  _skipProfileTierLevel(reader, maxSubLayersMinus1);

  reader.readUe(); // sps_seq_parameter_set_id
  final chromaFormatIdc = reader.readUe();
  if (chromaFormatIdc > 3) return null;
  if (chromaFormatIdc == 3) reader.readBit(); // separate_colour_plane_flag

  reader
    ..readUe() // pic_width_in_luma_samples
    ..readUe(); // pic_height_in_luma_samples
  if (reader.readBit() == 1) {
    // conformance_window_flag
    reader
      ..readUe()
      ..readUe()
      ..readUe()
      ..readUe();
  }

  final bitDepthLumaMinus8 = reader.readUe();
  final bitDepthChromaMinus8 = reader.readUe();
  if (bitDepthLumaMinus8 > 8 || bitDepthChromaMinus8 > 8) return null;

  final log2MaxPocLsbMinus4 = reader.readUe();
  if (log2MaxPocLsbMinus4 > 12) return null;
  final log2MaxPocLsb = log2MaxPocLsbMinus4 + 4;

  final subLayerOrderingInfoPresent = reader.readBit();
  final firstOrderingLayer = subLayerOrderingInfoPresent == 1
      ? 0
      : maxSubLayersMinus1;
  for (var i = firstOrderingLayer; i <= maxSubLayersMinus1; i++) {
    reader
      ..readUe() // sps_max_dec_pic_buffering_minus1
      ..readUe() // sps_max_num_reorder_pics
      ..readUe(); // sps_max_latency_increase_plus1
  }

  reader
    ..readUe() // log2_min_luma_coding_block_size_minus3
    ..readUe() // log2_diff_max_min_luma_coding_block_size
    ..readUe() // log2_min_luma_transform_block_size_minus2
    ..readUe() // log2_diff_max_min_luma_transform_block_size
    ..readUe() // max_transform_hierarchy_depth_inter
    ..readUe(); // max_transform_hierarchy_depth_intra

  if (reader.readBit() == 1 && reader.readBit() == 1) {
    // scaling_list_enabled_flag, sps_scaling_list_data_present_flag
    _skipScalingListData(reader);
  }

  reader
    ..readBit() // amp_enabled_flag
    ..readBit(); // sample_adaptive_offset_enabled_flag

  if (reader.readBit() == 1) {
    // pcm_enabled_flag
    reader
      ..readBits(4) // pcm_sample_bit_depth_luma_minus1
      ..readBits(4) // pcm_sample_bit_depth_chroma_minus1
      ..readUe() // log2_min_pcm_luma_coding_block_size_minus3
      ..readUe() // log2_diff_max_min_pcm_luma_coding_block_size
      ..readBit(); // pcm_loop_filter_disabled_flag
  }

  final shortTermRefPicSetCount = reader.readUe();
  if (shortTermRefPicSetCount > 64) return null;
  final shortTermRefPicSets = <List<int>>[];
  for (var i = 0; i < shortTermRefPicSetCount; i++) {
    shortTermRefPicSets.add(
      _readShortTermRefPicSet(reader, i, shortTermRefPicSets),
    );
  }

  if (reader.readBit() == 1) {
    // long_term_ref_pics_present_flag
    final longTermRefPicCount = reader.readUe();
    if (longTermRefPicCount > 32) return null;
    for (var i = 0; i < longTermRefPicCount; i++) {
      reader
        ..skipBits(log2MaxPocLsb)
        ..readBit(); // used_by_curr_pic_lt_sps_flag
    }
  }

  reader
    ..readBit() // sps_temporal_mvp_enabled_flag
    ..readBit(); // strong_intra_smoothing_enabled_flag
  if (reader.readBit() == 0) return null; // vui_parameters_present_flag

  return _readVuiColor(reader);
}

void _skipProfileTierLevel(_BitReader reader, int maxSubLayersMinus1) {
  // general_profile_space, tier, profile_idc, compatibility flags,
  // constraint flags and level_idc.
  reader.skipBits(96);

  final profilePresent = List<bool>.filled(maxSubLayersMinus1, false);
  final levelPresent = List<bool>.filled(maxSubLayersMinus1, false);
  for (var i = 0; i < maxSubLayersMinus1; i++) {
    profilePresent[i] = reader.readBit() == 1;
    levelPresent[i] = reader.readBit() == 1;
  }
  if (maxSubLayersMinus1 > 0) {
    for (var i = maxSubLayersMinus1; i < 8; i++) {
      reader.skipBits(2); // reserved_zero_2bits
    }
  }
  for (var i = 0; i < maxSubLayersMinus1; i++) {
    if (profilePresent[i]) reader.skipBits(88);
    if (levelPresent[i]) reader.skipBits(8);
  }
}

void _skipScalingListData(_BitReader reader) {
  for (var sizeId = 0; sizeId < 4; sizeId++) {
    final matrixCount = sizeId == 3 ? 2 : 6;
    for (var matrixId = 0; matrixId < matrixCount; matrixId++) {
      if (reader.readBit() == 0) {
        reader.readUe(); // scaling_list_pred_matrix_id_delta
        continue;
      }
      if (sizeId > 1) reader.readSe(); // scaling_list_dc_coef_minus8
      final coefficientCount = sizeId == 0 ? 16 : 64;
      for (var i = 0; i < coefficientCount; i++) {
        reader.readSe(); // scaling_list_delta_coef
      }
    }
  }
}

List<int> _readShortTermRefPicSet(
  _BitReader reader,
  int index,
  List<List<int>> previousSets,
) {
  if (index > 0 && reader.readBit() == 1) {
    // inter_ref_pic_set_prediction_flag
    final reference = previousSets[index - 1];
    final deltaRpsSign = reader.readBit();
    final absDeltaRps = reader.readUe() + 1;
    if (absDeltaRps > 32768) {
      throw const FormatException('Invalid HEVC RPS delta');
    }
    final deltaRps = deltaRpsSign == 0 ? absDeltaRps : -absDeltaRps;
    final result = <int>[];

    // The loop covers the reference pictures plus the new delta_rps entry.
    for (var i = 0; i <= reference.length; i++) {
      final usedByCurrentPic = reader.readBit();
      final useDelta = usedByCurrentPic == 1 ? 1 : reader.readBit();
      if (usedByCurrentPic == 1 || useDelta == 1) {
        final deltaPoc = i < reference.length
            ? reference[i] + deltaRps
            : deltaRps;
        result.add(deltaPoc);
        if (result.length > 64) {
          throw const FormatException('Too many HEVC RPS entries');
        }
      }
    }
    return result;
  }

  final negativeCount = reader.readUe();
  final positiveCount = reader.readUe();
  if (negativeCount > 32 ||
      positiveCount > 32 ||
      negativeCount + positiveCount > 64) {
    throw const FormatException('Too many HEVC reference pictures');
  }

  final result = <int>[];
  var deltaPoc = 0;
  for (var i = 0; i < negativeCount; i++) {
    final delta = reader.readUe() + 1;
    if (delta > 32768) {
      throw const FormatException('Invalid HEVC RPS delta');
    }
    deltaPoc -= delta;
    result.add(deltaPoc);
    reader.readBit(); // used_by_curr_pic_s0_flag
  }

  deltaPoc = 0;
  for (var i = 0; i < positiveCount; i++) {
    final delta = reader.readUe() + 1;
    if (delta > 32768) {
      throw const FormatException('Invalid HEVC RPS delta');
    }
    deltaPoc += delta;
    result.add(deltaPoc);
    reader.readBit(); // used_by_curr_pic_s1_flag
  }
  return result;
}

({int primaries, int transfer, int matrix})? _readVuiColor(
  _BitReader reader,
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
  reader
    ..skipBits(3) // video_format
    ..readBit(); // video_full_range_flag
  if (reader.readBit() == 0) return null; // colour_description_present_flag

  return (
    primaries: reader.readBits(8),
    transfer: reader.readBits(8),
    matrix: reader.readBits(8),
  );
}

Uint8List _removeEmulationPrevention(Uint8List nal) {
  // Skip the two-byte NAL unit header, which cannot contain an emulation
  // prevention sequence.
  final rbsp = Uint8List(nal.length - 2);
  var outputLength = 0;
  var zeroCount = 0;

  for (var i = 2; i < nal.length; i++) {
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

class _BitReader {
  _BitReader(this._bytes);

  final Uint8List _bytes;
  var _bitOffset = 0;

  int get _bitLength => _bytes.length * 8;

  int readBit() {
    if (_bitOffset >= _bitLength) {
      throw const FormatException('Truncated HEVC RBSP');
    }
    final byte = _bytes[_bitOffset >> 3];
    final bit = (byte >> (7 - (_bitOffset & 7))) & 1;
    _bitOffset++;
    return bit;
  }

  int readBits(int count) {
    if (count < 0 || count > 32 || _bitOffset + count > _bitLength) {
      throw const FormatException('Truncated HEVC RBSP');
    }
    var value = 0;
    for (var i = 0; i < count; i++) {
      value = (value << 1) | readBit();
    }
    return value;
  }

  void skipBits(int count) {
    if (count < 0 || _bitOffset + count > _bitLength) {
      throw const FormatException('Truncated HEVC RBSP');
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
