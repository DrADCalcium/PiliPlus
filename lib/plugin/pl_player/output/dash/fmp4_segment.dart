part of 'fmp4.dart';

final class _SidxInfo {
  const _SidxInfo({
    required this.earliestPresentationTime,
    required this.segments,
  });

  final int earliestPresentationTime;
  final List<Fmp4Segment> segments;
}

final class _TfhdValues {
  const _TfhdValues({
    required this.defaultDuration,
    required this.defaultSize,
    required this.defaultFlags,
    required this.durationIsEmpty,
  });

  final int? defaultDuration;
  final int? defaultSize;
  final int? defaultFlags;
  final bool durationIsEmpty;
}

final class _FragmentResult {
  const _FragmentResult({
    required this.sequenceNumber,
    required this.decodeTime,
    required this.minPts,
    required this.maxPtsEnd,
    required this.duration,
    required this.independent,
    required this.sampleCount,
    required this.uniformDuration,
    required this.durationSpread,
    required this.firstSampleSize,
  });

  final int sequenceNumber;
  final int decodeTime;
  final int minPts;
  final int maxPtsEnd;
  final int duration;
  final bool independent;
  final int sampleCount;
  final int? uniformDuration;
  final int durationSpread;
  final int firstSampleSize;
}

_SidxInfo _parseIndex(
  Uint8List data,
  int absoluteStart, {
  required int trackId,
  required int timescale,
  required bool Function() cancelled,
}) {
  final reader = _ByteReader(data);
  var offset = 0;
  var boxCount = 0;
  _Box? sidxBox;
  while (offset < data.length) {
    _checkCancelTick(cancelled, boxCount);
    final box = _readBox(reader, offset, data.length);
    boxCount++;
    if (boxCount > _maxBoxesPerParse) {
      throw const Fmp4Exception('分片索引盒子数量过多');
    }
    if (box.type == 'sidx') {
      if (sidxBox != null) {
        throw const Fmp4Exception('分片索引重复');
      }
      sidxBox = box;
    } else if (box.type != 'free' && box.type != 'skip') {
      throw const Fmp4Exception('分片索引包含不支持的盒子');
    }
    offset = box.end;
  }
  if (sidxBox == null) {
    throw const Fmp4Exception('分片索引缺失');
  }
  if (sidxBox.payloadSize < 4) {
    throw const Fmp4Exception('分片索引长度无效');
  }
  final p = sidxBox.payloadStart;
  final full = reader.u32(p, sidxBox.end);
  final version = full >> 24;
  final flags = full & 0xffffff;
  if (version != 0 && version != 1) {
    throw const Fmp4Exception('分片索引版本无效');
  }
  if (flags != 0) {
    throw const Fmp4Exception('分片索引标志无效');
  }
  final minSize = version == 0 ? 24 : 32;
  if (sidxBox.payloadSize < minSize) {
    throw const Fmp4Exception('分片索引长度无效');
  }
  final referenceId = reader.u32(p + 4, sidxBox.end);
  if (referenceId != trackId) {
    throw const Fmp4Exception('分片索引轨道不匹配');
  }
  final sidxTimescale = reader.u32(p + 8, sidxBox.end);
  if (sidxTimescale <= 0) {
    throw const Fmp4Exception('分片索引时间基无效');
  }
  if (timescale <= 0) {
    throw const Fmp4Exception('轨道时间基无效');
  }
  final int earliestPresentationTime;
  final int firstOffset;
  final int countOffset;
  if (version == 0) {
    earliestPresentationTime = reader.u32(p + 12, sidxBox.end);
    firstOffset = reader.u32(p + 16, sidxBox.end);
    countOffset = p + 22;
  } else {
    earliestPresentationTime = reader.u64(p + 12, sidxBox.end);
    firstOffset = reader.u64(p + 20, sidxBox.end);
    countOffset = p + 30;
  }
  final count = reader.u16(countOffset, sidxBox.end);
  if (count == 0) {
    throw const Fmp4Exception('分片索引为空');
  }
  if (count > _maxSidxReferences) {
    throw const Fmp4Exception('分片索引条目过多');
  }
  final expectedSize = minSize + count * 12;
  if (sidxBox.payloadSize != expectedSize) {
    throw const Fmp4Exception('分片索引长度无效');
  }
  final sidxAbsEnd = _checkedAdd(absoluteStart, sidxBox.end);
  var cursor = _checkedAdd(sidxAbsEnd, firstOffset);
  var timeline = earliestPresentationTime;
  final scaledEarliest = _scaleSidxTime(
    earliestPresentationTime,
    sidxTimescale,
    timescale,
  );
  final entriesStart = p + minSize;
  final segments = <Fmp4Segment>[];
  for (var i = 0; i < count; i++) {
    _checkCancelTick(cancelled, i);
    final entry = entriesStart + i * 12;
    final reference = reader.u32(entry, sidxBox.end);
    final referenceType = (reference >> 31) & 1;
    final referenceSize = reference & 0x7fffffff;
    if (referenceType != 0) {
      throw const Fmp4Exception('不支持层级分片索引');
    }
    if (referenceSize == 0) {
      throw const Fmp4Exception('分片长度无效');
    }
    final duration = reader.u32(entry + 4, sidxBox.end);
    if (duration == 0) {
      throw const Fmp4Exception('分片时长无效');
    }
    final sap = reader.u32(entry + 8, sidxBox.end);
    final startsWithSap = (sap >> 31) & 1;
    final sapType = (sap >> 28) & 0x7;
    final sapDelta = sap & 0x0fffffff;
    if (startsWithSap == 1 && (sapType == 0 || sapType > 3)) {
      throw const Fmp4Exception('分片索引关键帧类型无效');
    }
    final independent =
        startsWithSap == 1 && sapType >= 1 && sapType <= 3 && sapDelta == 0;
    final start = cursor;
    final end = _checkedAdd(start, referenceSize - 1);
    final nextTimeline = _checkedAdd(timeline, duration);
    final scaledPts = _scaleSidxTime(timeline, sidxTimescale, timescale);
    final scaledEnd = _scaleSidxTime(nextTimeline, sidxTimescale, timescale);
    final scaledDuration = scaledEnd - scaledPts;
    if (scaledDuration <= 0) {
      throw const Fmp4Exception('分片时长无法换算');
    }
    segments.add(
      Fmp4Segment(
        start: start,
        end: end,
        pts: scaledPts,
        duration: scaledDuration,
        independent: independent,
      ),
    );
    timeline = nextTimeline;
    cursor = _checkedAdd(end, 1);
  }
  return _SidxInfo(
    earliestPresentationTime: scaledEarliest,
    segments: segments,
  );
}

int _scaleSidxTime(int value, int fromTimescale, int toTimescale) {
  if (value < 0 || fromTimescale <= 0 || toTimescale <= 0) {
    throw const Fmp4Exception('分片索引时间基无效');
  }
  if (fromTimescale == toTimescale) return value;
  final product = BigInt.from(value) * BigInt.from(toTimescale);
  final divisor = BigInt.from(fromTimescale);
  if (product % divisor != BigInt.zero) {
    throw const Fmp4Exception('分片索引时间基无法精确换算');
  }
  final result = product ~/ divisor;
  if (result > BigInt.from(_maxInt64)) {
    throw const Fmp4Exception('数值超出支持范围');
  }
  return result.toInt();
}

int _findSegmentIndex(Fmp4Track track, Fmp4Segment segment) {
  var low = 0;
  var high = track.segments.length - 1;
  while (low <= high) {
    final middle = low + ((high - low) >> 1);
    final candidate = track.segments[middle];
    if (candidate.start == segment.start && candidate.end == segment.end) {
      return middle;
    }
    if (candidate.start < segment.start) {
      low = middle + 1;
    } else {
      high = middle - 1;
    }
  }
  return -1;
}

Fmp4Segment _shiftSegmentPts(Fmp4Segment segment, int shift) {
  if (shift == 0) return segment;
  final pts = _addSigned(segment.pts, shift);
  if (pts < 0) {
    throw const Fmp4Exception('分片展示时间无效');
  }
  return Fmp4Segment(
    start: segment.start,
    end: segment.end,
    pts: pts,
    duration: segment.duration,
    independent: segment.independent,
    dts: segment.dts,
    sequenceNumber: segment.sequenceNumber,
    sampleCount: segment.sampleCount,
    sampleDuration: segment.sampleDuration,
    confirmed: segment.confirmed,
  );
}

Future<(Fmp4Segment, _ColorInfo?)> _validateSegmentData(
  Fmp4Track track,
  int index, {
  required Future<Uint8List> Function(int start, int end) read,
  required bool Function() cancelled,
}) async {
  _checkCancelled(cancelled);
  final expected = track.segments[index];
  final segmentStart = expected.start;
  final segmentEnd = expected.end;
  final segmentLength = _rangeLength(segmentStart, segmentEnd);
  final initialLength = segmentLength < _maxSegmentInitialRead
      ? segmentLength
      : _maxSegmentInitialRead;
  var buffer = await _readRange(
    read,
    segmentStart,
    _checkedAdd(segmentStart, initialLength - 1),
    '分片',
    cancelled,
  );
  Future<void> ensure(int needed) async {
    if (needed <= buffer.length) return;
    if (needed > segmentLength) needed = segmentLength;
    if (needed > _maxSegmentHeaderBytes) {
      throw const Fmp4Exception('分片头超出限制');
    }
    final from = _checkedAdd(segmentStart, buffer.length);
    final to = _checkedAdd(segmentStart, needed - 1);
    final more = await _readRange(read, from, to, '分片', cancelled);
    final next = Uint8List(needed)
      ..setRange(0, buffer.length, buffer)
      ..setRange(buffer.length, needed, more);
    buffer = next;
  }

  var offset = 0;
  var boxCount = 0;
  _Box? moofBox;
  _Box? mdatBox;
  while (offset < segmentLength) {
    _checkCancelTick(cancelled, boxCount);
    if (segmentLength - offset < 8) {
      throw const Fmp4Exception('分片盒子长度无效');
    }
    await ensure(offset + 8);
    var reader = _ByteReader(buffer);
    final size32 = reader.u32(offset, buffer.length);
    final type = reader.fourcc(offset + 4, buffer.length);
    var headerSize = 8;
    final int boxSize;
    if (size32 == 0) {
      boxSize = segmentLength - offset;
    } else if (size32 == 1) {
      if (segmentLength - offset < 16) {
        throw const Fmp4Exception('分片盒子长度无效');
      }
      await ensure(offset + 16);
      reader = _ByteReader(buffer);
      final extended = reader.u64(offset + 8, buffer.length);
      if (extended < 16 || extended > segmentLength - offset) {
        throw const Fmp4Exception('分片盒子长度无效');
      }
      boxSize = extended;
      headerSize = 16;
    } else {
      if (size32 < 8 || size32 > segmentLength - offset) {
        throw const Fmp4Exception('分片盒子长度无效');
      }
      boxSize = size32;
    }
    if (boxSize < headerSize || boxSize > segmentLength - offset) {
      throw const Fmp4Exception('分片盒子长度无效');
    }
    final box = _Box(
      start: offset,
      size: boxSize,
      type: type,
      headerSize: headerSize,
    );
    if (type == 'moof') {
      if (moofBox != null) {
        throw const Fmp4Exception('分片包含多个媒体片段');
      }
      if (mdatBox != null) {
        throw const Fmp4Exception('分片盒子顺序无效');
      }
      final needed = box.end;
      if (needed > _maxSegmentHeaderBytes) {
        throw const Fmp4Exception('分片头超出限制');
      }
      await ensure(needed);
      moofBox = box;
    } else if (type == 'mdat') {
      if (mdatBox != null) {
        throw const Fmp4Exception('分片包含多个媒体数据盒');
      }
      if (moofBox == null) {
        throw const Fmp4Exception('分片缺少媒体片段');
      }
      if (box.end != segmentLength) {
        throw const Fmp4Exception('分片尾部包含多余数据');
      }
      mdatBox = box;
    } else if (type == 'styp' ||
        type == 'prft' ||
        type == 'emsg' ||
        type == 'sidx' ||
        type == 'free' ||
        type == 'skip') {
      if (mdatBox != null) {
        throw const Fmp4Exception('分片尾部包含多余盒子');
      }
      if (moofBox != null && type != 'free' && type != 'skip') {
        throw const Fmp4Exception('分片盒子顺序无效');
      }
    } else {
      throw const Fmp4Exception('分片包含不支持的顶层盒子');
    }
    offset += boxSize;
    boxCount++;
    if (boxCount > _maxSegmentBoxes) {
      throw const Fmp4Exception('分片盒子数量过多');
    }
  }
  if (moofBox == null || mdatBox == null) {
    throw const Fmp4Exception('分片缺少媒体数据');
  }
  final mdatPayloadStartAbs = _checkedAdd(segmentStart, mdatBox.payloadStart);
  final mdatPayloadEndAbs = _checkedAdd(segmentStart, mdatBox.end);
  if (mdatPayloadEndAbs <= mdatPayloadStartAbs) {
    throw const Fmp4Exception('分片媒体数据为空');
  }
  final moofStartAbs = _checkedAdd(segmentStart, moofBox.start);
  final moofReader = _ByteReader(buffer);
  final result = _parseMoof(
    moofReader,
    moofBox.payloadStart,
    moofBox.end,
    track,
    moofStartAbs: moofStartAbs,
    mdatPayloadStartAbs: mdatPayloadStartAbs,
    mdatPayloadEndAbs: mdatPayloadEndAbs,
    cancelled: cancelled,
  );
  final int expectedPts;
  final int expectedDts;
  if (index == 0) {
    final confirmedDts = expected.dts;
    if (expected.confirmed && confirmedDts != null) {
      expectedPts = expected.pts;
      expectedDts = confirmedDts;
    } else if (result.minPts == expected.pts) {
      expectedPts = expected.pts;
      expectedDts = result.decodeTime;
    } else if (result.decodeTime == expected.pts) {
      expectedPts = result.minPts;
      expectedDts = expected.pts;
    } else {
      throw const Fmp4Exception('分片时间与索引不一致');
    }
  } else {
    final first = track.segments.first;
    final firstDts = first.dts;
    if (!first.confirmed || firstDts == null) {
      throw const Fmp4Exception('首段时间轴尚未确认');
    }
    // _parseIndex already accumulated the immutable, contiguous sidx times.
    expectedPts = expected.pts;
    expectedDts = _checkedAdd(firstDts, expectedPts - first.pts);
  }
  if (result.decodeTime != expectedDts) {
    throw const Fmp4Exception('分片解码时间与索引不一致');
  }
  final expectedEnd = _checkedAdd(expectedPts, expected.duration);
  // A reordered frame can inherit the adjacent 16/17 ms (or 33/34 ms)
  // decode duration. Limit PTS rounding to the observed spread and 1 ms,
  // always relative to sidx. The first PTS anchors the entire track.
  final rounding = track.isVideo && expectedPts > expectedDts
      ? result.durationSpread.clamp(0, track.timescale ~/ 1000)
      : 0;
  // The last sidx interval can end at the last presented sample. With
  // B-frames that sample need not be the last one in decode order.
  // Require both presentation boundaries to match exactly in this case.
  if (result.duration != expected.duration &&
      (index != track.segments.length - 1 ||
          result.minPts != expectedPts ||
          result.maxPtsEnd != expectedEnd ||
          (result.duration - expected.duration).abs() > rounding)) {
    throw const Fmp4Exception('分片时长与索引不一致');
  }
  if ((result.minPts - expectedPts).abs() > (index == 0 ? 0 : rounding) ||
      (result.maxPtsEnd - expectedEnd).abs() > rounding) {
    throw const Fmp4Exception('分片展示区间与索引不一致');
  }
  if (result.independent != expected.independent) {
    throw const Fmp4Exception('分片关键帧与索引不一致');
  }
  if (!result.independent) {
    throw const Fmp4Exception('分片起始不是独立关键帧');
  }
  // Bound the extra read to this sample, including when mdat is very large.
  _ColorInfo? av1Color;
  final limit = switch (track.sampleEntry) {
    'av01' => 1024,
    'fLaC' => 8,
    'ec-3' => 6,
    _ => 0,
  };
  if (limit > 0) {
    final size = result.firstSampleSize;
    final from = mdatBox.payloadStart;
    final end = from + size.clamp(0, limit);
    await ensure(end);
    final prefix = Uint8List.sublistView(buffer, from, end);
    switch (track.sampleEntry) {
      case 'av01':
        final sequence = _av1Sequence(track._av1!, prefix, size, sample: true);
        av1Color = _mergeColor(
          _ColorInfo(
            primaries: track.colorPrimaries,
            transfer: track.transferCharacteristics,
            matrix: track.matrixCoefficients,
            fullRange: track.fullRange,
          ),
          sequence,
        );
        if (_videoRangeFromTransfer(av1Color?.transfer) != 'SDR') {
          throw const Fmp4Exception('AV1 缺少明确的 SDR 色彩声明');
        }
      case 'fLaC':
        _validateFlacFrame(track, prefix);
      case 'ec-3':
        _validateEc3Frame(track, prefix, size);
    }
  }
  return (
    Fmp4Segment(
      start: expected.start,
      end: expected.end,
      pts: result.minPts,
      duration: expected.duration,
      independent: result.independent,
      dts: result.decodeTime,
      sequenceNumber: result.sequenceNumber,
      sampleCount: result.sampleCount,
      sampleDuration: result.uniformDuration,
      confirmed: true,
    ),
    av1Color,
  );
}

_FragmentResult _parseMoof(
  _ByteReader reader,
  int payloadStart,
  int moofEnd,
  Fmp4Track track, {
  required int moofStartAbs,
  required int mdatPayloadStartAbs,
  required int mdatPayloadEndAbs,
  required bool Function() cancelled,
}) {
  var cursor = payloadStart;
  var boxCount = 0;
  int? sequenceNumber;
  _Box? trafBox;
  while (cursor < moofEnd) {
    _checkCancelTick(cancelled, boxCount);
    final box = _readBox(reader, cursor, moofEnd);
    boxCount++;
    if (boxCount > _maxSegmentBoxes) {
      throw const Fmp4Exception('媒体片段盒子数量过多');
    }
    if (cursor == payloadStart && box.type != 'mfhd') {
      throw const Fmp4Exception('媒体片段头顺序无效');
    }
    if (box.type == 'mfhd') {
      if (sequenceNumber != null) {
        throw const Fmp4Exception('媒体片段头重复');
      }
      sequenceNumber = _parseMfhd(reader, box);
    } else if (box.type == 'traf') {
      if (trafBox != null) {
        throw const Fmp4Exception('分片包含多个轨道片段');
      }
      trafBox = box;
    } else {
      throw const Fmp4Exception('媒体片段包含不支持的盒子');
    }
    cursor = box.end;
  }
  if (sequenceNumber == null || trafBox == null) {
    throw const Fmp4Exception('媒体片段结构不完整');
  }
  var trafCursor = trafBox.payloadStart;
  var trafCount = 0;
  _Box? tfhdBox;
  _Box? tfdtBox;
  final trunBoxes = <_Box>[];
  while (trafCursor < trafBox.end) {
    _checkCancelTick(cancelled, trafCount);
    final box = _readBox(reader, trafCursor, trafBox.end);
    trafCount++;
    if (trafCount > _maxSegmentBoxes) {
      throw const Fmp4Exception('轨道片段盒子数量过多');
    }
    if (trafCursor == trafBox.payloadStart && box.type != 'tfhd') {
      throw const Fmp4Exception('轨道片段头顺序无效');
    }
    switch (box.type) {
      case 'tfhd':
        if (tfhdBox != null) {
          throw const Fmp4Exception('轨道片段头重复');
        }
        tfhdBox = box;
        break;
      case 'tfdt':
        if (tfdtBox != null) {
          throw const Fmp4Exception('轨道解码时间重复');
        }
        tfdtBox = box;
        break;
      case 'trun':
        trunBoxes.add(box);
        break;
      default:
        throw const Fmp4Exception('轨道片段包含不支持的盒子');
    }
    trafCursor = box.end;
  }
  if (tfhdBox == null || tfdtBox == null || trunBoxes.isEmpty) {
    throw const Fmp4Exception('轨道片段结构不完整');
  }
  final tfhd = _parseTfhd(reader, tfhdBox, track.trackId);
  if (tfhd.durationIsEmpty) {
    throw const Fmp4Exception('暂不支持空轨道片段');
  }
  final decodeTime = _parseTfdt(reader, tfdtBox);
  final defaultDuration = tfhd.defaultDuration ?? track.defaultSampleDuration;
  final defaultSize = tfhd.defaultSize ?? track.defaultSampleSize;
  final defaultFlags = tfhd.defaultFlags ?? track.defaultSampleFlags;
  final baseDataOffsetAbs = moofStartAbs;
  var totalSamples = 0;
  var sampleCursorAbs = 0;
  var firstTrun = true;
  var dts = decodeTime;
  var cumulativeDuration = 0;
  var minPts = -1;
  var maxPtsEnd = -1;
  var firstSampleIndependent = false;
  var minDuration = 0xffffffff;
  var maxDuration = 0;
  var firstSampleSize = -1;
  for (final trunBox in trunBoxes) {
    _checkCancelled(cancelled);
    if (trunBox.payloadSize < 8) {
      throw const Fmp4Exception('分片样本表长度无效');
    }
    final full = reader.u32(trunBox.payloadStart, trunBox.end);
    final version = full >> 24;
    final flags = full & 0xffffff;
    if (version != 0 && version != 1) {
      throw const Fmp4Exception('分片样本表版本无效');
    }
    if ((flags & 0x000F05) != flags) {
      throw const Fmp4Exception('分片样本表标志无效');
    }
    final sampleCount = reader.u32(trunBox.payloadStart + 4, trunBox.end);
    if (sampleCount == 0) {
      throw const Fmp4Exception('分片样本数为零');
    }
    if (sampleCount > _maxSamplesPerSegment ||
        totalSamples + sampleCount > _maxSamplesPerSegment) {
      throw const Fmp4Exception('分片样本数量过多');
    }
    var fieldCursor = trunBox.payloadStart + 8;
    final int? dataOffset;
    if ((flags & 0x000001) != 0) {
      dataOffset = reader.i32(fieldCursor, trunBox.end);
      fieldCursor += 4;
    } else {
      dataOffset = null;
    }
    final int? firstSampleFlags;
    if ((flags & 0x000004) != 0) {
      firstSampleFlags = reader.u32(fieldCursor, trunBox.end);
      fieldCursor += 4;
    } else {
      firstSampleFlags = null;
    }
    final hasDuration = (flags & 0x000100) != 0;
    final hasSize = (flags & 0x000200) != 0;
    final hasFlags = (flags & 0x000400) != 0;
    final hasCto = (flags & 0x000800) != 0;
    final bytesPerSample =
        (hasDuration ? 4 : 0) +
        (hasSize ? 4 : 0) +
        (hasFlags ? 4 : 0) +
        (hasCto ? 4 : 0);
    final requiredEnd = fieldCursor + sampleCount * bytesPerSample;
    if (requiredEnd != trunBox.end) {
      throw const Fmp4Exception('分片样本表长度无效');
    }
    final int dataStartAbs;
    if (dataOffset != null) {
      dataStartAbs = _addSigned(baseDataOffsetAbs, dataOffset);
      if (dataStartAbs < 0) {
        throw const Fmp4Exception('样本数据偏移无效');
      }
    } else if (!firstTrun) {
      dataStartAbs = sampleCursorAbs;
    } else {
      dataStartAbs = baseDataOffsetAbs;
    }
    if (firstTrun) {
      if (dataStartAbs != mdatPayloadStartAbs) {
        throw const Fmp4Exception('样本数据偏移与媒体范围不符');
      }
    } else if (dataStartAbs != sampleCursorAbs) {
      throw const Fmp4Exception('样本数据不连续');
    }
    var sampleAbs = dataStartAbs;
    for (var i = 0; i < sampleCount; i++) {
      if ((i & 0x3FF) == 0) {
        _checkCancelled(cancelled);
      }
      var sampleCursor = fieldCursor;
      final int duration;
      if (hasDuration) {
        duration = reader.u32(sampleCursor, trunBox.end);
        sampleCursor += 4;
      } else {
        duration = defaultDuration;
      }
      final int size;
      if (hasSize) {
        size = reader.u32(sampleCursor, trunBox.end);
        sampleCursor += 4;
      } else {
        size = defaultSize;
      }
      final int sampleFlags;
      if (hasFlags) {
        sampleFlags = reader.u32(sampleCursor, trunBox.end);
        sampleCursor += 4;
      } else if (i == 0 && firstSampleFlags != null) {
        sampleFlags = firstSampleFlags;
      } else {
        sampleFlags = defaultFlags;
      }
      final int cto;
      if (hasCto) {
        cto = version == 0
            ? reader.u32(sampleCursor, trunBox.end)
            : reader.i32(sampleCursor, trunBox.end);
        sampleCursor += 4;
      } else {
        cto = 0;
      }
      fieldCursor = sampleCursor;
      if (duration <= 0 || size <= 0) {
        throw const Fmp4Exception('样本长度或时长无效');
      }
      if (totalSamples == 0) firstSampleSize = size;
      if (duration < minDuration) minDuration = duration;
      if (duration > maxDuration) maxDuration = duration;
      final sampleEndAbs = _checkedAdd(sampleAbs, size);
      if (sampleAbs < mdatPayloadStartAbs || sampleEndAbs > mdatPayloadEndAbs) {
        throw const Fmp4Exception('样本超出媒体数据范围');
      }
      final pts = _addSigned(dts, cto);
      if (pts < 0) {
        throw const Fmp4Exception('样本展示时间无效');
      }
      final samplePtsEnd = _checkedAdd(pts, duration);
      if (minPts < 0 || pts < minPts) {
        minPts = pts;
      }
      if (samplePtsEnd > maxPtsEnd) {
        maxPtsEnd = samplePtsEnd;
      }
      if (totalSamples == 0) {
        firstSampleIndependent =
            (sampleFlags & 0x00010000) == 0 && ((sampleFlags >> 24) & 0x3) != 1;
      }
      dts = _checkedAdd(dts, duration);
      cumulativeDuration = _checkedAdd(cumulativeDuration, duration);
      sampleAbs = sampleEndAbs;
      totalSamples++;
    }
    sampleCursorAbs = sampleAbs;
    firstTrun = false;
  }
  if (totalSamples == 0 ||
      minPts < 0 ||
      maxPtsEnd <= 0 ||
      cumulativeDuration <= 0) {
    throw const Fmp4Exception('分片没有可用样本');
  }
  if (sampleCursorAbs != mdatPayloadEndAbs) {
    throw const Fmp4Exception('样本数据长度与媒体数据不一致');
  }
  return _FragmentResult(
    sequenceNumber: sequenceNumber,
    decodeTime: decodeTime,
    minPts: minPts,
    maxPtsEnd: maxPtsEnd,
    duration: cumulativeDuration,
    independent: firstSampleIndependent,
    sampleCount: totalSamples,
    uniformDuration: minDuration == maxDuration ? minDuration : null,
    durationSpread: maxDuration - minDuration,
    firstSampleSize: firstSampleSize,
  );
}

int _parseMfhd(_ByteReader reader, _Box box) {
  if (box.payloadSize != 8) {
    throw const Fmp4Exception('媒体片段头长度无效');
  }
  final full = reader.u32(box.payloadStart, box.end);
  if ((full >> 24) != 0 || (full & 0xffffff) != 0) {
    throw const Fmp4Exception('媒体片段头版本或标志无效');
  }
  final sequenceNumber = reader.u32(box.payloadStart + 4, box.end);
  if (sequenceNumber == 0) {
    throw const Fmp4Exception('媒体片段序号无效');
  }
  return sequenceNumber;
}

_TfhdValues _parseTfhd(_ByteReader reader, _Box box, int trackId) {
  if (box.payloadSize < 8) {
    throw const Fmp4Exception('轨道片段头长度无效');
  }
  final full = reader.u32(box.payloadStart, box.end);
  final version = full >> 24;
  final flags = full & 0xffffff;
  if (version != 0) {
    throw const Fmp4Exception('轨道片段头版本无效');
  }
  if ((flags & 0x03003B) != flags) {
    throw const Fmp4Exception('轨道片段头标志无效');
  }
  var cursor = box.payloadStart + 4;
  final parsedTrackId = reader.u32(cursor, box.end);
  cursor += 4;
  if (parsedTrackId != trackId) {
    throw const Fmp4Exception('分片轨道不匹配');
  }
  if ((flags & 0x000001) != 0) {
    throw const Fmp4Exception('分片数据基址无法重定位');
  }
  if ((flags & 0x000002) != 0) {
    final sampleDescriptionIndex = reader.u32(cursor, box.end);
    cursor += 4;
    if (sampleDescriptionIndex != 1) {
      throw const Fmp4Exception('分片样本描述索引无效');
    }
  }
  int? defaultDuration;
  if ((flags & 0x000008) != 0) {
    defaultDuration = reader.u32(cursor, box.end);
    cursor += 4;
  }
  int? defaultSize;
  if ((flags & 0x000010) != 0) {
    defaultSize = reader.u32(cursor, box.end);
    cursor += 4;
  }
  int? defaultFlags;
  if ((flags & 0x000020) != 0) {
    defaultFlags = reader.u32(cursor, box.end);
    cursor += 4;
  }
  if (cursor != box.end) {
    throw const Fmp4Exception('轨道片段头长度无效');
  }
  return _TfhdValues(
    defaultDuration: defaultDuration,
    defaultSize: defaultSize,
    defaultFlags: defaultFlags,
    durationIsEmpty: (flags & 0x010000) != 0,
  );
}

int _parseTfdt(_ByteReader reader, _Box box) {
  if (box.payloadSize < 4) {
    throw const Fmp4Exception('轨道解码时间长度无效');
  }
  final full = reader.u32(box.payloadStart, box.end);
  final version = full >> 24;
  final flags = full & 0xffffff;
  if (version != 0 && version != 1) {
    throw const Fmp4Exception('轨道解码时间版本无效');
  }
  if (flags != 0) {
    throw const Fmp4Exception('轨道解码时间标志无效');
  }
  if (version == 0) {
    if (box.payloadSize != 8) {
      throw const Fmp4Exception('轨道解码时间长度无效');
    }
    return reader.u32(box.payloadStart + 4, box.end);
  }
  if (box.payloadSize != 12) {
    throw const Fmp4Exception('轨道解码时间长度无效');
  }
  return reader.u64(box.payloadStart + 4, box.end);
}
