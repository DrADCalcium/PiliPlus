import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/plugin/pl_player/hdr/hevc_color.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';

/// 离线轨道本地探测状态。
enum LocalTrackProbeStatus {
  /// 文件结构有效，但没有可识别的视频样本条目。
  noVideo,

  /// 成功读取到唯一视频样本条目的初始化信息。
  parsed,

  /// 发现越界、缺失、重复或互相冲突的初始化信息，不能按“无信息”回退。
  invalid,
}

/// [probeLocalTrack] 的结果，区分旧缓存没有信息和已发现的危险信号。
class LocalTrackProbe {
  const LocalTrackProbe.noVideo()
    : status = LocalTrackProbeStatus.noVideo,
      metadata = null,
      reason = null;

  const LocalTrackProbe.parsed(StreamMetadata value)
    : status = LocalTrackProbeStatus.parsed,
      metadata = value,
      reason = null;

  const LocalTrackProbe.invalid(String value)
    : status = LocalTrackProbeStatus.invalid,
      metadata = null,
      reason = value;

  final LocalTrackProbeStatus status;
  final StreamMetadata? metadata;
  final String? reason;
}

/// 离线 MP4 / fMP4 轨道的本地探测结果。
///
/// 只读取文件自己的初始化信息（`stsd`、`colr`、`hvcC` 与 `dvcC`/`dvvC`），
/// 不从画质档位或在线接口推断。找不到可信信息、或发现冲突时返回 null；
/// 需要区分这两种情况时使用 [probeLocalTrack]。
Future<StreamMetadata?> readLocalTrack(File file) async {
  final result = await probeLocalTrack(file);
  return result.status == LocalTrackProbeStatus.parsed
      ? result.metadata
      : null;
}

/// 只读取本地初始化信息，并保守区分“无视频信息”和“危险或冲突配置”。
Future<LocalTrackProbe> probeLocalTrack(File file) async {
  RandomAccessFile? input;
  try {
    input = await file.open();
    final length = await input.length();
    var offset = 0;
    for (var boxes = 0; boxes < _maxBoxes && offset < length; boxes++) {
      final remaining = length - offset;
      if (remaining < 8) return const LocalTrackProbe.invalid('容器盒不完整');
      await input.setPosition(offset);
      final header = await input.read(8);
      if (header.length != 8) return const LocalTrackProbe.invalid('容器盒不完整');
      final view = ByteData.sublistView(header);
      final type = String.fromCharCodes(header, 4, 8);
      final shortSize = view.getUint32(0);
      int size;
      var headerSize = 8;
      if (shortSize == 0) {
        size = remaining;
      } else if (shortSize == 1) {
        if (remaining < 16) return const LocalTrackProbe.invalid('容器盒越界');
        final tail = await input.read(8);
        if (tail.length != 8) return const LocalTrackProbe.invalid('容器盒不完整');
        final ext = ByteData.sublistView(tail);
        final high = ext.getUint32(0);
        final low = ext.getUint32(4);
        if (high > 0x7fffffff) return const LocalTrackProbe.invalid('容器盒越界');
        size = high * 0x100000000 + low;
        if (size < 16) return const LocalTrackProbe.invalid('容器盒越界');
        headerSize = 16;
      } else if (shortSize < 8) {
        return const LocalTrackProbe.invalid('容器盒越界');
      } else {
        size = shortSize;
      }
      if (size > remaining) return const LocalTrackProbe.invalid('容器盒越界');
      if (type != 'moov') {
        offset += size;
        continue;
      }
      final payloadSize = size - headerSize;
      if (payloadSize > _maxMoovBytes) {
        return const LocalTrackProbe.invalid('初始化信息过大');
      }
      // 只读取限长的 moov 载荷，不读取或同步阻塞整个媒体文件。
      final bytes = Uint8List(8 + payloadSize);
      ByteData.sublistView(bytes).setUint32(0, bytes.length);
      bytes.setRange(4, 8, const [0x6d, 0x6f, 0x6f, 0x76]);
      if (payloadSize > 0) {
        await input.setPosition(offset + headerSize);
        final body = await input.read(payloadSize);
        if (body.length != payloadSize) {
          return const LocalTrackProbe.invalid('初始化信息不完整');
        }
        bytes.setRange(8, bytes.length, body);
      }
      final state = _readTrackEntry(bytes);
      if (state.invalid) {
        return LocalTrackProbe.invalid(state.error ?? '初始化信息异常');
      }
      if (state.entryCount == 0) return const LocalTrackProbe.noVideo();
      return LocalTrackProbe.parsed(state.metadata!);
    }
    return const LocalTrackProbe.invalid('未找到可用的 moov 初始化信息');
  } catch (_) {
    return const LocalTrackProbe.invalid('读取本地初始化信息失败');
  } finally {
    try {
      await input?.close();
    } catch (_) {}
  }
}

const _maxBoxes = 512;
const _maxMoovBytes = 16 * 1024 * 1024;

const _path = ['moov', 'trak', 'mdia', 'minf', 'stbl', 'stsd'];

const _videoEntryTypes = {
  'dvh1',
  'dvhe',
  'hvc1',
  'hev1',
  'av01',
  'avc1',
};

const _hevcEntryTypes = {'dvh1', 'dvhe', 'hvc1', 'hev1'};

final class _ProbeState {
  int entryCount = 0;
  StreamMetadata? metadata;
  String? error;

  bool get invalid => error != null;

  void fail(String reason) {
    error ??= reason;
  }
}

_ProbeState _readTrackEntry(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final state = _ProbeState();

  void visit(int start, int end, int depth) {
    if (state.invalid) return;
    final expected = _path[depth];
    while (start < end && !state.invalid) {
      if (end - start < 8) {
        state.fail('moov 子盒不完整');
        return;
      }
      final size = data.getUint32(start);
      if (size < 8 || size > end - start) {
        state.fail('moov 子盒越界');
        return;
      }
      final type = String.fromCharCodes(bytes, start + 4, start + 8);
      final body = start + 8;
      final boxEnd = start + size;
      if (type == expected) {
        if (depth == _path.length - 1) {
          _readStsd(bytes, data, body, boxEnd, state);
        } else {
          visit(body, boxEnd, depth + 1);
        }
      }
      start += size;
    }
  }

  visit(0, bytes.length, 0);
  return state;
}

void _readStsd(
  Uint8List bytes,
  ByteData data,
  int body,
  int end,
  _ProbeState state,
) {
  if (state.invalid) return;
  if (end - body < 8) {
    state.fail('stsd 头不完整');
    return;
  }
  if (data.getUint8(body) != 0) {
    state.fail('stsd 版本异常');
    return;
  }
  final entryCount = data.getUint32(body + 4);
  var pos = body + 8;
  var seen = 0;
  while (seen < entryCount) {
    if (state.invalid) return;
    if (end - pos < 8) {
      state.fail('stsd 样本条目缺失');
      return;
    }
    final size = data.getUint32(pos);
    if (size < 8 || size > end - pos) {
      state.fail('stsd 样本条目越界');
      return;
    }
    final type = String.fromCharCodes(bytes, pos + 4, pos + 8);
    if (_videoEntryTypes.contains(type)) {
      state.entryCount++;
      if (state.entryCount > 1) {
        state.fail('存在多个视频样本条目');
        return;
      }
      final metadata = _readSampleEntry(
        bytes,
        data,
        pos + 8,
        pos + size,
        type,
        state,
      );
      if (state.invalid) return;
      if (metadata == null) {
        state.fail('视频样本条目无效');
        return;
      }
      state.metadata = metadata;
    }
    pos += size;
    seen++;
  }
  if (pos != end) {
    state.fail('stsd 末尾存在多余数据');
  }
}

StreamMetadata? _readSampleEntry(
  Uint8List bytes,
  ByteData data,
  int start,
  int end,
  String sampleType,
  _ProbeState state,
) {
  if (end - start < 78) {
    state.fail('视频样本条目越界');
    return null;
  }
  final isHevc = _hevcEntryTypes.contains(sampleType);
  int? profile, level, compatibility;
  bool? rpuPresent, elPresent, blPresent;
  ({int primaries, int transfer, int matrix})? colr, vui;
  var sawHvcC = false;
  var pos = start + 78;
  while (pos < end) {
    if (end - pos < 8) {
      state.fail('样本条目子盒不完整');
      return null;
    }
    final size = data.getUint32(pos);
    if (size < 8 || size > end - pos) {
      state.fail('样本条目子盒越界');
      return null;
    }
    final type = String.fromCharCodes(bytes, pos + 4, pos + 8);
    final body = pos + 8;
    final boxEnd = pos + size;
    if (type == 'dvcC' || type == 'dvvC') {
      if (!isHevc || size < 13 || profile != null || data.getUint8(body) != 1) {
        state.fail('杜比视界配置无效或重复');
        return null;
      }
      final flags = data.getUint16(body + 2);
      profile = flags >> 9;
      level = (flags >> 3) & 63;
      rpuPresent = ((flags >> 2) & 1) == 1;
      elPresent = ((flags >> 1) & 1) == 1;
      blPresent = (flags & 1) == 1;
      if (profile != 5 && (!blPresent || elPresent)) {
        state.fail('杜比视界兼容层配置无效');
        return null;
      }
      compatibility = data.getUint8(body + 4) >> 4;
    } else if (type == 'colr') {
      if (size < 18 || colr != null) {
        state.fail('色彩描述无效或重复');
        return null;
      }
      final mode = String.fromCharCodes(bytes, body, body + 4);
      if (mode != 'nclx' && mode != 'nclc') {
        state.fail('色彩描述类型无效');
        return null;
      }
      colr = (
        primaries: data.getUint16(body + 4),
        transfer: data.getUint16(body + 6),
        matrix: data.getUint16(body + 8),
      );
    } else if (type == 'hvcC') {
      if (!isHevc) {
        state.fail('样本条目包含不匹配的 hvcC 配置');
        return null;
      }
      if (sawHvcC) {
        state.fail('hvcC 配置重复');
        return null;
      }
      final payload = Uint8List.sublistView(bytes, body, boxEnd);
      if (!_isValidHvcC(payload)) {
        state.fail('hvcC 配置无效');
        return null;
      }
      sawHvcC = true;
      vui = readHevcColor(payload);
    }
    pos += size;
  }
  if (isHevc && !sawHvcC) {
    state.fail('缺少 hvcC 配置');
    return null;
  }
  if (profile == 5) {
    return StreamMetadata.fromCodec(
      'dvhe.5.${level ?? 0}',
      compatibilityId: compatibility,
      rpuPresentFlag: rpuPresent,
      elPresentFlag: elPresent,
      blPresentFlag: blPresent,
    );
  }
  final color = _resolveColor(colr, vui, requireBt2020: profile != null);
  if (color == null) {
    state.fail('色彩描述冲突或无效');
    return null;
  }
  if (profile != null) {
    return StreamMetadata.fromCodec(
      'dvhe.$profile.${level ?? 0}',
      compatibilityId: compatibility,
      transfer: color.transfer,
      rpuPresentFlag: rpuPresent,
      elPresentFlag: elPresent,
      blPresentFlag: blPresent,
    );
  }
  if (sampleType == 'dvh1' || sampleType == 'dvhe') {
    // 声明为杜比视界但没有可读取的配置记录，保留未知配置供上层拒绝。
    return StreamMetadata.fromCodec(sampleType);
  }
  final transfer = color.transfer;
  if (transfer == 16 || transfer == 18) {
    if (!_isBt2020Signal(colr) || !_isBt2020Signal(vui)) {
      state.fail('HDR 色彩描述无效');
      return null;
    }
  }
  return StreamMetadata.fromCodec(sampleType, transfer: transfer);
}

({int? transfer})? _resolveColor(
  ({int primaries, int transfer, int matrix})? colr,
  ({int primaries, int transfer, int matrix})? vui, {
  required bool requireBt2020,
}) {
  int? primaries;
  int? matrix;
  int? transfer;
  for (final signal in [?colr, ?vui]) {
    if (requireBt2020 &&
        ((signal.primaries != 9 && signal.primaries != 2) ||
            (signal.matrix != 9 && signal.matrix != 2))) {
      return null;
    }
    if (signal.primaries != 2) {
      if (primaries != null && primaries != signal.primaries) return null;
      primaries = signal.primaries;
    }
    if (signal.matrix != 2) {
      if (matrix != null && matrix != signal.matrix) return null;
      matrix = signal.matrix;
    }
    if (signal.transfer != 2) {
      if (transfer != null && transfer != signal.transfer) return null;
      transfer = signal.transfer;
    }
  }
  return (transfer: transfer);
}

bool _isBt2020Signal(({int primaries, int transfer, int matrix})? signal) {
  if (signal == null) return true;
  return (signal.primaries == 9 || signal.primaries == 2) &&
      (signal.matrix == 9 || signal.matrix == 2);
}

bool _isValidHvcC(Uint8List payload) {
  if (payload.length < 23 || payload[0] != 1) return false;
  final data = ByteData.sublistView(payload);
  final arrayCount = payload[22];
  var offset = 23;
  for (var array = 0; array < arrayCount; array++) {
    if (offset + 3 > payload.length) return false;
    final nalCount = data.getUint16(offset + 1);
    offset += 3;
    for (var nal = 0; nal < nalCount; nal++) {
      if (offset + 2 > payload.length) return false;
      final nalLength = data.getUint16(offset);
      offset += 2;
      if (offset + nalLength > payload.length) return false;
      offset += nalLength;
    }
  }
  return offset == payload.length;
}
