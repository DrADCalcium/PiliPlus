part of 'fmp4.dart';

// AV1 Main, 4:2:0, one operating point. Read both av1C and the sequence
// header of the sync sample: the configuration OBUs in av1C are optional.
final class _Av1Config {
  const _Av1Config(
    this.level,
    this.highTier,
    this.depth,
    this.position,
    this.color,
  );

  final int level;
  final bool highTier;
  final int depth;
  final int position;
  final _ColorInfo? color;

  String codec(_ColorInfo? declaration) {
    String two(int n) => n.toString().padLeft(2, '0');
    final base = 'av01.0.${two(level)}${highTier ? 'H' : 'M'}.${two(depth)}';
    final suffix =
        '0.11$position.${two(declaration?.primaries ?? 2)}.'
        '${two(declaration?.transfer ?? 2)}.${two(declaration?.matrix ?? 2)}.'
        '${declaration?.fullRange == true ? 1 : 0}';
    return suffix == '0.110.01.01.01.0' ? base : '$base.$suffix';
  }
}

void _validateAv1Color(_ColorInfo? color) {
  _validateColor(color);
  if ((color?.transfer != null &&
          _videoRangeFromTransfer(color?.transfer) != 'SDR') ||
      color?.matrix == 0) {
    throw const Fmp4Exception('仅支持 SDR 4:2:0 AV1 色彩声明');
  }
}

_Av1Config _parseAv1Config(_ByteReader reader, _Box box) {
  final p = box.payloadStart;
  if (box.payloadSize < 4 || reader.u8(p, box.end) != 0x81) {
    throw const Fmp4Exception('av1C 长度、标记或版本无效');
  }
  final level = reader.u8(p + 1, box.end);
  final flags = reader.u8(p + 2, box.end);
  final delay = reader.u8(p + 3, box.end);
  final high = flags & 0x80 != 0;
  if (level > 23 ||
      (high && level < 8) ||
      flags & 0x3c != 0x0c ||
      flags & 3 == 3 ||
      delay & 0xe0 != 0 ||
      (delay & 0x10 == 0 && delay != 0)) {
    throw const Fmp4Exception('不支持的 AV1 Profile、Level、色度或保留位');
  }
  final depth = flags & 0x40 == 0 ? 8 : 10;
  final config = _Av1Config(level, high, depth, flags & 3, null);
  if (box.payloadSize == 4) return config;
  final bytes = Uint8List.sublistView(reader.bytes, p + 4, box.end);
  final color = _av1Sequence(config, bytes, bytes.length, sample: false);
  return _Av1Config(level, high, depth, config.position, color);
}

_ColorInfo _av1Sequence(
  _Av1Config config,
  Uint8List bytes,
  int size, {
  required bool sample,
}) {
  final reader = _ByteReader(bytes);
  var cursor = 0;
  int next() => reader.u8(cursor++, bytes.length);
  _ColorInfo? color;
  while (cursor < size) {
    final first = cursor == 0;
    final header = next();
    final type = (header >> 3) & 15;
    if (header & 0x81 != 0 || (header & 4 != 0 && next() != 0)) {
      throw const Fmp4Exception('AV1 OBU 头或分层标记无效');
    }
    var length = size - cursor;
    if (header & 2 != 0) {
      length = 0;
      for (var i = 0; ; i++) {
        if (i == 8) throw const Fmp4Exception('AV1 OBU 长度无效');
        final b = next();
        length |= (b & 127) << (7 * i);
        if (b < 128) break;
      }
    } else if (!sample) {
      throw const Fmp4Exception('av1C 的 OBU 缺少长度字段');
    }
    if (length > size - cursor) {
      throw const Fmp4Exception('AV1 OBU 超出样本边界');
    }
    if (type == 1 && color == null && length > 0 && length <= 1024) {
      color = _av1SequenceHeader(
        config,
        _BitCursor(reader, cursor, cursor + length),
      );
    } else if (type == 5 &&
        length >= 2 &&
        length <= bytes.length - cursor &&
        reader.u8(cursor, bytes.length) == 6) {
      // Some encoders put an opaque type-6 metadata OBU before the sync
      // sequence header and after the av1C header. It supplies no color proof.
    } else if (sample && (type == 3 || type == 6) && color != null) {
      // show_existing_frame=0, frame_type=KEY_FRAME, show_frame=1.
      if (length < 2 || next() >> 4 != 1) {
        throw const Fmp4Exception('AV1 分片未以可展示关键帧起始');
      }
      return color;
    } else if (!(sample && first && type == 2 && length == 0)) {
      throw const Fmp4Exception('AV1 序列头重复、缺失或包含不支持的元数据');
    }
    cursor += length;
  }
  if (sample || color == null) {
    throw const Fmp4Exception('AV1 配置或首帧不完整');
  }
  return color;
}

_ColorInfo _av1SequenceHeader(_Av1Config config, _BitCursor bits) {
  final read = bits.read;
  if (read(5) != 0) {
    throw const Fmp4Exception('仅支持 AV1 Main 动态视频');
  }
  // timing_info_present_flag and decoder_model_info_present_flag.
  if (read(1) != 0) {
    if (read(32) == 0 || read(32) == 0) {
      throw const Fmp4Exception('AV1 时钟无效');
    }
    if (read(1) != 0) {
      var zeros = 0;
      while (read(1) == 0) {
        if (++zeros > 31) throw const Fmp4Exception('AV1 时钟长度无效');
      }
      read(zeros);
    }
    if (read(1) != 0) throw const Fmp4Exception('不支持 AV1 解码器模型');
  }
  final initialDelay = read(1) != 0;
  if (read(5) != 0 ||
      read(12) != 0 ||
      read(5) != config.level ||
      (config.level >= 8 && read(1) != 0) != config.highTier) {
    throw const Fmp4Exception('AV1 操作点或级别与 av1C 不符');
  }
  if (initialDelay && read(1) != 0) read(4);
  final widthBits = read(4) + 1;
  final heightBits = read(4) + 1;
  read(widthBits);
  read(heightBits);
  if (read(1) != 0) read(7); // frame_id_numbers_present_flag
  read(7); // superblock, intra and inter prediction tools
  final orderHint = read(1) != 0;
  if (orderHint) read(2);
  final screenTools = read(1) != 0 || read(1) != 0;
  if (screenTools && read(1) == 0) read(1);
  if (orderHint) read(3);
  read(3); // superres, CDEF, restoration
  if ((read(1) == 1 ? 10 : 8) != config.depth || read(1) != 0) {
    throw const Fmp4Exception('AV1 位深或单色标记与 av1C 不符');
  }
  final described = read(1) != 0;
  final color = _ColorInfo(
    primaries: described ? read(8) : null,
    transfer: described ? read(8) : null,
    matrix: described ? read(8) : null,
    fullRange: read(1) != 0,
  );
  _validateAv1Color(_mergeColor(null, color));
  if (read(2) != config.position) {
    throw const Fmp4Exception('AV1 色度位置与 av1C 不符');
  }
  read(2); // separate_uv_delta_q, film_grain_params_present
  final remaining = bits._limit - bits._bit;
  if (remaining < 1 ||
      remaining > 8 ||
      read(remaining) != 1 << (remaining - 1)) {
    throw const Fmp4Exception('AV1 序列头结束标记无效');
  }
  return color;
}
