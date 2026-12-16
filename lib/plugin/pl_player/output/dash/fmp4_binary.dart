part of 'fmp4.dart';

const int _maxInt64 = 0x7FFFFFFFFFFFFFFF;
const int _maxInitBytes = 4 * 1024 * 1024;
const int _maxIndexBytes = 1024 * 1024;
const int _maxSegmentHeaderBytes = 512 * 1024;
const int _maxBoxesPerParse = 100000;
const int _maxSegmentBoxes = 10000;
const int _maxSidxReferences = 100000;
const int _maxSamplesPerSegment = 100000;
const int _segmentHeaderReadSize = 4 * 1024;

/// 解析、封装校验过程中的可预期错误。消息只包含固定中文说明，不含地址。
final class Fmp4Exception implements FormatException {
  const Fmp4Exception(this.message);

  @override
  final String message;

  @override
  dynamic get source => null;

  @override
  int? get offset => null;

  @override
  String toString() => 'Fmp4Exception: $message';
}

/// 调用方取消解析时抛出的异常。
final class Fmp4CancelledException implements Exception {
  const Fmp4CancelledException();

  @override
  String toString() => 'Fmp4CancelledException: 已取消';
}

void _checkCancelled(bool Function()? cancelled) {
  if (cancelled != null && cancelled()) {
    throw const Fmp4CancelledException();
  }
}

void _checkCancelTick(bool Function()? cancelled, int count) {
  if ((count & 0xFF) == 0) {
    _checkCancelled(cancelled);
  }
}

int _checkedAdd(int a, int b) {
  if (a < 0 || b < 0 || a > _maxInt64 - b) {
    throw const Fmp4Exception('数值超出支持范围');
  }
  return a + b;
}

int _addSigned(int base, int delta) {
  if (base < 0 || base > _maxInt64) {
    throw const Fmp4Exception('数值超出支持范围');
  }
  if (delta >= 0) return _checkedAdd(base, delta);
  final magnitude = -delta;
  if (magnitude > base) return -1;
  return base - magnitude;
}

int _rangeLength(int start, int end) {
  if (start < 0 || end < start || end > _maxInt64) {
    throw const Fmp4Exception('数值超出支持范围');
  }
  if (end - start > _maxInt64 - 1) {
    throw const Fmp4Exception('数值超出支持范围');
  }
  return end - start + 1;
}

({int start, int end}) _parseRange(
  String raw, {
  required int maxBytes,
  required String label,
}) {
  final match = RegExp(r'^([0-9]+)-([0-9]+)$').firstMatch(raw.trim());
  if (match == null) {
    throw Fmp4Exception('$label格式无效');
  }
  final startText = match.group(1)!;
  final endText = match.group(2)!;
  if (startText.length > 15 || endText.length > 15) {
    throw Fmp4Exception('$label超出限制');
  }
  final start = int.parse(startText);
  final end = int.parse(endText);
  if (start > end) {
    throw Fmp4Exception('$label格式无效');
  }
  final length = _rangeLength(start, end);
  if (length > maxBytes) {
    throw Fmp4Exception('$label超出限制');
  }
  return (start: start, end: end);
}

Future<Uint8List> _readRange(
  Future<Uint8List> Function(int start, int end) read,
  int start,
  int end,
  String label,
  bool Function() cancelled,
) async {
  _checkCancelled(cancelled);
  final expected = _rangeLength(start, end);
  if (expected > _maxInitBytes) {
    throw Fmp4Exception('$label超出限制');
  }
  Uint8List data;
  try {
    data = await read(start, end);
  } catch (_) {
    if (cancelled()) {
      throw const Fmp4CancelledException();
    }
    throw Fmp4Exception('$label读取失败');
  }
  if (cancelled()) {
    throw const Fmp4CancelledException();
  }
  if (data.length != expected) {
    throw Fmp4Exception('$label长度不符');
  }
  return data;
}

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void _writeZero(Uint8List bytes, int offset, int size) {
  if (offset < 0 || size < 0 || offset > bytes.length - size) {
    throw const Fmp4Exception('规范化范围无效');
  }
  for (var i = 0; i < size; i++) {
    bytes[offset + i] = 0;
  }
}

final class _ByteReader {
  _ByteReader(this.bytes) : data = ByteData.sublistView(bytes);

  final Uint8List bytes;
  final ByteData data;

  int get length => bytes.length;

  void _ensure(int offset, int size, int limit) {
    if (limit < 0 || limit > bytes.length) {
      throw const Fmp4Exception('数据截断或长度无效');
    }
    if (offset < 0 || size < 0 || size > limit || offset > limit - size) {
      throw const Fmp4Exception('数据截断或长度无效');
    }
  }

  int u8(int offset, int limit) {
    _ensure(offset, 1, limit);
    return data.getUint8(offset);
  }

  int u16(int offset, int limit) {
    _ensure(offset, 2, limit);
    return data.getUint16(offset);
  }

  int u32(int offset, int limit) {
    _ensure(offset, 4, limit);
    return data.getUint32(offset);
  }

  int i32(int offset, int limit) {
    _ensure(offset, 4, limit);
    return data.getInt32(offset);
  }

  int u64(int offset, int limit) {
    _ensure(offset, 8, limit);
    final high = data.getUint32(offset);
    final low = data.getUint32(offset + 4);
    if (high > 0x7fffffff) {
      throw const Fmp4Exception('数值超出支持范围');
    }
    return high * 0x100000000 + low;
  }

  String fourcc(int offset, int limit) {
    _ensure(offset, 4, limit);
    return String.fromCharCodes(bytes, offset, offset + 4);
  }
}

final class _Box {
  const _Box({
    required this.start,
    required this.size,
    required this.type,
    required this.headerSize,
  });

  final int start;
  final int size;
  final String type;
  final int headerSize;

  int get end => start + size;
  int get payloadStart => start + headerSize;
  int get payloadSize => size - headerSize;
}

_Box _readBox(_ByteReader reader, int offset, int limit) {
  if (offset < 0 || limit > reader.length || limit - offset < 8) {
    throw const Fmp4Exception('数据截断或长度无效');
  }
  final size32 = reader.u32(offset, limit);
  final type = reader.fourcc(offset + 4, limit);
  int boxSize;
  var headerSize = 8;
  if (size32 == 0) {
    boxSize = limit - offset;
  } else if (size32 == 1) {
    if (limit - offset < 16) {
      throw const Fmp4Exception('数据截断或长度无效');
    }
    final extended = reader.u64(offset + 8, limit);
    if (extended < 16 || extended > limit - offset) {
      throw const Fmp4Exception('数据截断或长度无效');
    }
    boxSize = extended;
    headerSize = 16;
  } else {
    if (size32 < 8 || size32 > limit - offset) {
      throw const Fmp4Exception('数据截断或长度无效');
    }
    boxSize = size32;
  }
  if (boxSize < headerSize || boxSize > limit - offset) {
    throw const Fmp4Exception('数据截断或长度无效');
  }
  return _Box(
    start: offset,
    size: boxSize,
    type: type,
    headerSize: headerSize,
  );
}
