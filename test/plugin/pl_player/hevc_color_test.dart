import 'dart:typed_data';

import 'package:PiliPlus/plugin/pl_player/hdr/hevc_color.dart';
import 'package:flutter_test/flutter_test.dart';

class _BitWriter {
  final List<int> _bits = <int>[];

  void bit(int value) {
    _bits.add(value & 1);
  }

  void bits(int value, int count) {
    for (var i = count - 1; i >= 0; i--) {
      bit(value >> i);
    }
  }

  void ue(int value) {
    final code = value + 1;
    var length = 0;
    for (var remaining = code; remaining > 0; remaining >>= 1) {
      length++;
    }
    for (var i = 1; i < length; i++) {
      bit(0);
    }
    bits(code, length);
  }

  void se(int value) {
    ue(value <= 0 ? -2 * value : 2 * value - 1);
  }

  Uint8List takeBytes() {
    final bytes = Uint8List((_bits.length + 7) >> 3);
    for (var i = 0; i < _bits.length; i++) {
      if (_bits[i] == 1) {
        bytes[i >> 3] |= 0x80 >> (i & 7);
      }
    }
    return bytes;
  }
}

void _writeProfileTierLevel(
  _BitWriter writer, {
  int maxSubLayersMinus1 = 0,
}) {
  writer
    ..bits(0, 2) // general_profile_space
    ..bit(0) // general_tier_flag
    ..bits(1, 5) // general_profile_idc (Main)
    ..bits(0, 32) // general_profile_compatibility_flags
    ..bits(0, 32) // general_constraint_indicator_flags (high)
    ..bits(0, 16) // general_constraint_indicator_flags (low)
    ..bits(120, 8); // general_level_idc

  if (maxSubLayersMinus1 > 0) {
    for (var i = 0; i < maxSubLayersMinus1; i++) {
      writer
        ..bit(1) // sub_layer_profile_present_flag
        ..bit(1); // sub_layer_level_present_flag
    }
    for (var i = maxSubLayersMinus1; i < 8; i++) {
      writer.bits(0, 2); // reserved_zero_2bits
    }
    for (var i = 0; i < maxSubLayersMinus1; i++) {
      writer
        ..bits(0, 2) // sub_layer_profile_space
        ..bit(0) // sub_layer_tier_flag
        ..bits(1, 5) // sub_layer_profile_idc
        ..bits(0, 32) // sub_layer_profile_compatibility_flags
        ..bits(0, 32) // sub_layer_constraint_indicator_flags (high)
        ..bits(0, 16) // sub_layer_constraint_indicator_flags (low)
        ..bits(120, 8); // sub_layer_level_idc
    }
  }
}

void _writeScalingList(_BitWriter writer) {
  for (var sizeId = 0; sizeId < 4; sizeId++) {
    final matrixCount = sizeId == 3 ? 2 : 6;
    for (var matrixId = 0; matrixId < matrixCount; matrixId++) {
      if (sizeId == 2 && matrixId == 0) {
        writer
          ..bit(1) // scaling_list_pred_mode_flag
          ..se(0); // scaling_list_dc_coef_minus8
        for (var i = 0; i < 64; i++) {
          writer.se(i.isEven ? 0 : 1); // scaling_list_delta_coef
        }
      } else {
        writer
          ..bit(0) // scaling_list_pred_mode_flag
          ..ue(0); // scaling_list_pred_matrix_id_delta
      }
    }
  }
}

void _writeExplicitRefPicSet(_BitWriter writer) {
  writer
    ..ue(1) // num_negative_pics
    ..ue(1) // num_positive_pics
    ..ue(0) // delta_poc_s0_minus1
    ..bit(1) // used_by_curr_pic_s0_flag
    ..ue(0) // delta_poc_s1_minus1
    ..bit(1); // used_by_curr_pic_s1_flag
}

void _writePredictedRefPicSet(_BitWriter writer, int referenceCount) {
  writer
    ..bit(1) // inter_ref_pic_set_prediction_flag
    ..bit(0) // delta_rps_sign
    ..ue(0); // abs_delta_rps_minus1
  for (var i = 0; i <= referenceCount; i++) {
    writer.bit(i == 0 ? 0 : 1); // used_by_curr_pic_flag
    if (i == 0) writer.bit(1); // use_delta_flag
  }
}

void _writeVui(
  _BitWriter writer, {
  required int primaries,
  required int transfer,
  required int matrix,
  bool colourDescription = true,
}) {
  writer
    ..bit(0) // aspect_ratio_info_present_flag
    ..bit(0) // overscan_info_present_flag
    ..bit(1) // video_signal_type_present_flag
    ..bits(5, 3) // video_format
    ..bit(0) // video_full_range_flag
    ..bit(colourDescription ? 1 : 0);
  if (colourDescription) {
    writer
      ..bits(primaries, 8)
      ..bits(transfer, 8)
      ..bits(matrix, 8);
  }
}

Uint8List _sps({
  int primaries = 9,
  int transfer = 16,
  int matrix = 9,
  bool vui = true,
  bool colourDescription = true,
  bool complex = false,
}) {
  final writer = _BitWriter();
  final maxSubLayersMinus1 = complex ? 1 : 0;

  writer
    ..bits(0, 4) // sps_video_parameter_set_id
    ..bits(maxSubLayersMinus1, 3) // sps_max_sub_layers_minus1
    ..bit(1); // sps_temporal_id_nesting_flag
  _writeProfileTierLevel(writer, maxSubLayersMinus1: maxSubLayersMinus1);

  writer
    ..ue(0) // sps_seq_parameter_set_id
    ..ue(complex ? 3 : 1); // chroma_format_idc
  if (complex) writer.bit(1); // separate_colour_plane_flag
  writer
    ..ue(320) // pic_width_in_luma_samples
    ..ue(240) // pic_height_in_luma_samples
    ..bit(complex ? 1 : 0); // conformance_window_flag
  if (complex) {
    writer
      ..ue(1) // conf_win_left_offset
      ..ue(1) // conf_win_right_offset
      ..ue(1) // conf_win_top_offset
      ..ue(1); // conf_win_bottom_offset
  }

  writer
    ..ue(2) // bit_depth_luma_minus8 (10-bit)
    ..ue(2) // bit_depth_chroma_minus8 (10-bit)
    ..ue(complex ? 4 : 0) // log2_max_pic_order_cnt_lsb_minus4
    ..bit(complex ? 1 : 0); // sps_sub_layer_ordering_info_present_flag
  final firstOrderingLayer = complex ? 0 : maxSubLayersMinus1;
  for (var i = firstOrderingLayer; i <= maxSubLayersMinus1; i++) {
    writer
      ..ue(0) // sps_max_dec_pic_buffering_minus1
      ..ue(0) // sps_max_num_reorder_pics
      ..ue(0); // sps_max_latency_increase_plus1
  }

  writer
    ..ue(0) // log2_min_luma_coding_block_size_minus3
    ..ue(0) // log2_diff_max_min_luma_coding_block_size
    ..ue(0) // log2_min_luma_transform_block_size_minus2
    ..ue(0) // log2_diff_max_min_luma_transform_block_size
    ..ue(0) // max_transform_hierarchy_depth_inter
    ..ue(0); // max_transform_hierarchy_depth_intra

  if (complex) {
    writer
      ..bit(1) // scaling_list_enabled_flag
      ..bit(1); // sps_scaling_list_data_present_flag
    _writeScalingList(writer);
  } else {
    writer.bit(0); // scaling_list_enabled_flag
  }

  writer
    ..bit(1) // amp_enabled_flag
    ..bit(1) // sample_adaptive_offset_enabled_flag
    ..bit(complex ? 1 : 0); // pcm_enabled_flag
  if (complex) {
    writer
      ..bits(9, 4) // pcm_sample_bit_depth_luma_minus1
      ..bits(9, 4) // pcm_sample_bit_depth_chroma_minus1
      ..ue(0) // log2_min_pcm_luma_coding_block_size_minus3
      ..ue(0) // log2_diff_max_min_pcm_luma_coding_block_size
      ..bit(1); // pcm_loop_filter_disabled_flag
  }

  if (complex) {
    writer.ue(3); // num_short_term_ref_pic_sets
    _writeExplicitRefPicSet(writer);
    _writePredictedRefPicSet(writer, 2);
    _writePredictedRefPicSet(writer, 3);
  } else {
    writer.ue(0); // num_short_term_ref_pic_sets
  }

  writer.bit(complex ? 1 : 0); // long_term_ref_pics_present_flag
  if (complex) {
    writer.ue(2); // num_long_term_ref_pics_sps
    for (var i = 0; i < 2; i++) {
      writer
        ..bits(i, 8) // lt_ref_pic_poc_lsb_sps
        ..bit(1); // used_by_curr_pic_lt_sps_flag
    }
  }

  writer
    ..bit(1) // sps_temporal_mvp_enabled_flag
    ..bit(1) // strong_intra_smoothing_enabled_flag
    ..bit(vui ? 1 : 0); // vui_parameters_present_flag
  if (vui) {
    _writeVui(
      writer,
      primaries: primaries,
      transfer: transfer,
      matrix: matrix,
      colourDescription: colourDescription,
    );
  }
  writer.bit(1); // rbsp_stop_one_bit

  final rbsp = writer.takeBytes();
  return Uint8List.fromList([
    0x42, // SPS NAL unit header: forbidden_zero_bit = 0, type = 33
    0x01, // nuh_layer_id = 0, temporal_id_plus1 = 1
    ..._withEmulationPrevention(rbsp),
  ]);
}

List<int> _withEmulationPrevention(List<int> rbsp) {
  final result = <int>[];
  for (final byte in rbsp) {
    if (result.length >= 2 &&
        result[result.length - 2] == 0 &&
        result[result.length - 1] == 0 &&
        byte <= 3) {
      result.add(3);
    }
    result.add(byte);
  }
  return result;
}

Uint8List _hvcC(
  Uint8List sps, {
  bool leadingArray = false,
}) => _hvcCFromSpsList([sps], leadingArray: leadingArray);

Uint8List _hvcCFromSpsList(
  List<Uint8List> spsNals, {
  bool leadingArray = false,
}) {
  final bytes = <int>[
    1, // configurationVersion
    0x01, // general_profile_space/tier/profile_idc
    0,
    0,
    0,
    0, // general_profile_compatibility_flags
    0,
    0,
    0,
    0,
    0,
    0, // general_constraint_indicator_flags
    120, // general_level_idc
    0,
    0, // min_spatial_segmentation_idc
    0, // parallelismType
    0xfd, // chromaFormat = 1
    0xf8, // bitDepthLumaMinus8 = 0
    0xf8, // bitDepthChromaMinus8 = 0
    0,
    0, // avgFrameRate
    0x0f, // numTemporalLayers = 1, lengthSizeMinusOne = 3
  ];

  final arrays = <({int type, Uint8List nal})>[];
  if (leadingArray) {
    arrays.add((type: 39, nal: Uint8List.fromList([0x4e, 0x01, 0x80])));
  }
  for (final sps in spsNals) {
    arrays.add((type: 33, nal: sps));
  }

  bytes.add(arrays.length);
  for (final array in arrays) {
    bytes
      ..add(0x80 | array.type) // array_completeness = 1
      ..add(0)
      ..add(1) // numNalus
      ..add(array.nal.length >> 8)
      ..add(array.nal.length & 0xff)
      ..addAll(array.nal);
  }
  return Uint8List.fromList(bytes);
}

bool _hasEmulationPrevention(Uint8List bytes) {
  for (var i = 0; i + 2 < bytes.length; i++) {
    if (bytes[i] == 0 && bytes[i + 1] == 0 && bytes[i + 2] == 3) {
      return true;
    }
  }
  return false;
}

void main() {
  group('readHevcColor', () {
    test('reads PQ from a constructed HEVC SPS', () {
      final hvcc = _hvcC(_sps(primaries: 9, transfer: 16, matrix: 9));
      final color = readHevcColor(hvcc);

      expect(color, isNotNull);
      expect(color!.primaries, 9);
      expect(color.transfer, 16);
      expect(color.matrix, 9);
    });

    test('reads HLG and ignores arrays before the SPS', () {
      final hvcc = _hvcC(
        _sps(primaries: 9, transfer: 18, matrix: 9),
        leadingArray: true,
      );
      final color = readHevcColor(hvcc);

      expect(color, isNotNull);
      expect(color!.transfer, 18);
    });

    test('removes emulation prevention bytes before parsing', () {
      final sps = _sps(primaries: 9, transfer: 16, matrix: 9);
      expect(_hasEmulationPrevention(sps), isTrue);

      final color = readHevcColor(_hvcC(sps));
      expect(color, isNotNull);
      expect(color!.transfer, 16);
    });

    test('skips optional SPS structures before the VUI', () {
      final hvcc = _hvcC(
        _sps(
          primaries: 9,
          transfer: 18,
          matrix: 9,
          complex: true,
        ),
      );
      final color = readHevcColor(hvcc);

      expect(color, isNotNull);
      expect(color!.primaries, 9);
      expect(color.transfer, 18);
      expect(color.matrix, 9);
    });

    test('returns null when the VUI is missing', () {
      expect(readHevcColor(_hvcC(_sps(vui: false))), isNull);
    });

    test('returns null when the VUI has no colour description', () {
      expect(
        readHevcColor(_hvcC(_sps(colourDescription: false))),
        isNull,
      );
    });

    test('continues to a later SPS after a malformed one', () {
      final malformed = Uint8List.fromList([0x42, 0x01, 0x00]);
      final hvcc = _hvcCFromSpsList([
        malformed,
        _sps(primaries: 9, transfer: 18, matrix: 9),
      ]);

      final color = readHevcColor(hvcc);
      expect(color, isNotNull);
      expect(color!.transfer, 18);
    });

    test('returns null without throwing for invalid hvcC input', () {
      final valid = _hvcC(_sps());
      final invalidVersion = Uint8List.fromList(valid)..[0] = 2;
      final wrongArrayType = Uint8List.fromList(valid)
        ..[23] = 0x80 | 32; // VPS instead of SPS
      final badSpsHeader = _hvcC(
        Uint8List.fromList([0x42, 0x01, 0, 0, 0]),
      );

      final inputs = <Uint8List>[
        Uint8List(0),
        Uint8List(22),
        invalidVersion,
        wrongArrayType,
        badSpsHeader,
        Uint8List.fromList(List<int>.filled(32, 0xff)),
      ];
      for (final input in inputs) {
        expect(() => readHevcColor(input), returnsNormally);
        expect(readHevcColor(input), isNull);
      }
    });

    test('returns null for truncated NAL lengths and SPS data', () {
      final valid = _hvcC(_sps());
      final shortHvcC = Uint8List.sublistView(valid, 0, 12);
      final truncatedLength = Uint8List.fromList(valid)
        ..[26] = 0xff
        ..[27] = 0xff;
      final truncatedPayload = Uint8List.fromList(valid)
        ..[26] = 0
        ..[27] = valid.length; // longer than the remaining payload

      for (final input in [
        shortHvcC,
        truncatedLength,
        truncatedPayload,
      ]) {
        expect(() => readHevcColor(input), returnsNormally);
        expect(readHevcColor(input), isNull);
      }
    });
  });
}
