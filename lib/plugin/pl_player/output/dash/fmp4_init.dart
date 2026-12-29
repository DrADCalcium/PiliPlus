part of 'fmp4.dart';

final class _Patch {
  const _Patch(this.offset, this.size);

  final int offset;
  final int size;
}

final class _FtypInfo {
  const _FtypInfo({
    required this.major,
    required this.minor,
    required this.compatible,
    required this.addIso6,
  });

  final String major;
  final int minor;
  final List<String> compatible;
  final bool addIso6;
}

final class _MvhdInfo {
  const _MvhdInfo({
    required this.timescale,
    required this.duration,
    required this.durationOffset,
    required this.durationSize,
  });

  final int timescale;
  final int duration;
  final int durationOffset;
  final int durationSize;
}

final class _TkhdInfo {
  const _TkhdInfo({
    required this.trackId,
    required this.duration,
    required this.durationOffset,
    required this.durationSize,
    required this.width,
    required this.height,
  });

  final int trackId;
  final int duration;
  final int durationOffset;
  final int durationSize;
  final int? width;
  final int? height;
}

final class _MdhdInfo {
  const _MdhdInfo({
    required this.timescale,
    required this.duration,
    required this.durationOffset,
    required this.durationSize,
  });

  final int timescale;
  final int duration;
  final int durationOffset;
  final int durationSize;
}

final class _TrexInfo {
  const _TrexInfo({
    required this.trackId,
    required this.defaultDescriptionIndex,
    required this.defaultDuration,
    required this.defaultSize,
    required this.defaultFlags,
  });

  final int trackId;
  final int defaultDescriptionIndex;
  final int defaultDuration;
  final int defaultSize;
  final int defaultFlags;
}

final class _MehdInfo {
  const _MehdInfo({
    required this.duration,
    required this.durationOffset,
    required this.durationSize,
  });

  final int duration;
  final int durationOffset;
  final int durationSize;
}

final class _MvexInfo {
  const _MvexInfo({required this.trex, required this.mehd});

  final _TrexInfo trex;
  final _MehdInfo? mehd;
}

final class _ColorInfo {
  const _ColorInfo({
    this.primaries,
    this.transfer,
    this.matrix,
    this.fullRange,
  });

  final int? primaries;
  final int? transfer;
  final int? matrix;
  final bool? fullRange;
}

final class _HevcConfig {
  const _HevcConfig({
    required this.profileSpace,
    required this.tier,
    required this.profileIdc,
    required this.compatibilityFlags,
    required this.constraintBytes,
    required this.levelIdc,
    required this.chromaFormat,
    required this.bitDepthLuma,
    required this.bitDepthChroma,
    required this.lengthSize,
    required this.vuiColor,
  });

  final int profileSpace;
  final int tier;
  final int profileIdc;
  final int compatibilityFlags;
  final List<int> constraintBytes;
  final int levelIdc;
  final int chromaFormat;
  final int bitDepthLuma;
  final int bitDepthChroma;
  final int lengthSize;
  final _ColorInfo? vuiColor;
}

final class _AvcConfig {
  const _AvcConfig({
    required this.profile,
    required this.compatibility,
    required this.level,
    required this.lengthSize,
    required this.vuiColor,
  });

  final _ColorInfo? vuiColor;
  final int profile;
  final int compatibility;
  final int level;
  final int lengthSize;
}

final class _DvConfig {
  const _DvConfig({
    required this.profile,
    required this.level,
    required this.compatibilityId,
    required this.rpuPresent,
    required this.elPresent,
    required this.blPresent,
  });

  final int profile;
  final int level;
  final int compatibilityId;
  final bool rpuPresent;
  final bool elPresent;
  final bool blPresent;
}

final class _EsdsInfo {
  const _EsdsInfo({required this.audioObjectType});

  final int audioObjectType;
}

final class _SampleEntryInfo {
  const _SampleEntryInfo({
    required this.type,
    required this.width,
    required this.height,
    required this.codec,
    required this.supplementalCodec,
    required this.videoRange,
    required this.dolbyProfile,
    required this.compatibilityId,
    required this.dolbyLevel,
    required this.rpuPresent,
    required this.elPresent,
    required this.blPresent,
    required this.compatibilityBrand,
    required this.primaries,
    required this.transfer,
    required this.matrix,
    required this.fullRange,
    required this.bitDepth,
    required this.sampleRate,
    required this.channelCount,
    required this.audioObjectType,
    this.av1,
    this.ec3,
    this.pixelAspect,
    required this.lengthSize,
    required this.rawBytes,
  });

  final String type;
  final int? width;
  final int? height;
  final String codec;
  final String? supplementalCodec;
  final String? videoRange;
  final int? dolbyProfile;
  final int? compatibilityId;
  final int? dolbyLevel;
  final bool? rpuPresent;
  final bool? elPresent;
  final bool? blPresent;
  final String? compatibilityBrand;
  final int? primaries;
  final int? transfer;
  final int? matrix;
  final bool? fullRange;
  final int? bitDepth;
  final int? sampleRate;
  final int? channelCount;
  final int? audioObjectType;
  final _Av1Config? av1;
  final _Ec3Config? ec3;
  final (int, int)? pixelAspect;
  final int lengthSize;
  final Uint8List rawBytes;
}

final class _TrakInfo {
  const _TrakInfo({
    required this.box,
    required this.trackId,
    required this.tkhd,
    required this.mdhd,
    required this.handler,
    required this.entry,
    required this.editMediaTime,
  });

  final _Box box;
  final int trackId;
  final _TkhdInfo tkhd;
  final _MdhdInfo mdhd;
  final String handler;
  final _SampleEntryInfo entry;
  final int? editMediaTime;
}

final class _MoovInfo {
  const _MoovInfo({
    required this.children,
    required this.mvhd,
    required this.trak,
    required this.mvex,
    required this.mvexBeforeTrak,
  });

  final List<_Box> children;
  final _MvhdInfo mvhd;
  final _TrakInfo trak;
  final _MvexInfo mvex;
  final bool mvexBeforeTrak;
}

final class _InitInfo {
  const _InitInfo({
    required this.initBytes,
    required this.editMediaTime,
    required this.trackId,
    required this.timescale,
    required this.handler,
    required this.sampleEntry,
    required this.sampleEntryBytes,
    required this.codec,
    required this.supplementalCodec,
    required this.supplementalCodecAttribute,
    required this.videoRange,
    required this.dolbyProfile,
    required this.compatibilityId,
    required this.width,
    required this.height,
    required this.dolbyLevel,
    required this.rpuPresentFlag,
    required this.elPresentFlag,
    required this.blPresentFlag,
    required this.compatibilityBrand,
    required this.colorPrimaries,
    required this.transferCharacteristics,
    required this.matrixCoefficients,
    required this.fullRange,
    required this.bitDepth,
    required this.sampleRate,
    required this.channelCount,
    required this.audioObjectType,
    this.av1,
    this.ec3,
    required this.initNormalizations,
    required this.defaultSampleDuration,
    required this.defaultSampleSize,
    required this.defaultSampleFlags,
    required this.lengthSize,
  });

  final Uint8List initBytes;
  final int? editMediaTime;
  final int trackId;
  final int timescale;
  final String handler;
  final String sampleEntry;
  final Uint8List sampleEntryBytes;
  final String codec;
  final String? supplementalCodec;
  final String? supplementalCodecAttribute;
  final String? videoRange;
  final int? dolbyProfile;
  final int? compatibilityId;
  final int? width;
  final int? height;
  final int? dolbyLevel;
  final bool? rpuPresentFlag;
  final bool? elPresentFlag;
  final bool? blPresentFlag;
  final String? compatibilityBrand;
  final int? colorPrimaries;
  final int? transferCharacteristics;
  final int? matrixCoefficients;
  final bool? fullRange;
  final int? bitDepth;
  final int? sampleRate;
  final int? channelCount;
  final int? audioObjectType;
  final _Av1Config? av1;
  final _Ec3Config? ec3;
  final List<String> initNormalizations;
  final int defaultSampleDuration;
  final int defaultSampleSize;
  final int defaultSampleFlags;
  final int lengthSize;

  Fmp4Track toTrack(List<Fmp4Segment> segments, int earliestPresentationTime) {
    final isVideo = handler == 'vide';
    return Fmp4Track._(
      initBytes: initBytes,
      timescale: timescale,
      segments: segments,
      codec: codec,
      supplementalCodec: supplementalCodec,
      videoRange: videoRange,
      dolbyProfile: dolbyProfile,
      compatibilityId: compatibilityId,
      width: isVideo ? width : null,
      height: isVideo ? height : null,
      trackId: trackId,
      isVideo: isVideo,
      handler: handler,
      sampleEntry: sampleEntry,
      initNormalizations: initNormalizations,
      sidxEarliestPresentationTime: earliestPresentationTime,
      editMediaTime: editMediaTime,
      supplementalCodecAttribute: supplementalCodecAttribute,
      dolbyLevel: dolbyLevel,
      rpuPresentFlag: rpuPresentFlag,
      elPresentFlag: elPresentFlag,
      blPresentFlag: blPresentFlag,
      colorPrimaries: colorPrimaries,
      transferCharacteristics: transferCharacteristics,
      matrixCoefficients: matrixCoefficients,
      fullRange: fullRange,
      bitDepth: bitDepth,
      sampleRate: sampleRate,
      channelCount: channelCount,
      audioObjectType: audioObjectType,
      av1: av1,
      ec3: ec3,
      dolbyCompatibilityBrand: compatibilityBrand,
      defaultSampleDuration: defaultSampleDuration,
      defaultSampleSize: defaultSampleSize,
      defaultSampleFlags: defaultSampleFlags,
      lengthSize: lengthSize,
    );
  }
}

_InitInfo _parseInit(
  Uint8List bytes, {
  required bool video,
  required bool Function() cancelled,
}) {
  final reader = _ByteReader(bytes);
  final boxes = <_Box>[];
  var offset = 0;
  var boxCount = 0;
  while (offset < bytes.length) {
    _checkCancelTick(cancelled, boxCount);
    final box = _readBox(reader, offset, bytes.length);
    boxes.add(box);
    offset = box.end;
    boxCount++;
    if (boxCount > _maxBoxesPerParse) {
      throw const Fmp4Exception('初始化段盒子数量过多');
    }
  }
  if (boxes.isEmpty) {
    throw const Fmp4Exception('初始化段为空');
  }
  _Box? ftypBox;
  _Box? moovBox;
  for (var i = 0; i < boxes.length; i++) {
    final box = boxes[i];
    if (box.type == 'ftyp') {
      if (ftypBox != null) {
        throw const Fmp4Exception('初始化段包含多个文件类型盒子');
      }
      if (i != 0) {
        throw const Fmp4Exception('初始化段文件类型盒子位置无效');
      }
      ftypBox = box;
    } else if (box.type == 'moov') {
      if (moovBox != null) {
        throw const Fmp4Exception('初始化段包含多个影片盒子');
      }
      if (ftypBox == null) {
        throw const Fmp4Exception('初始化段缺少文件类型盒子');
      }
      moovBox = box;
    } else if (box.type != 'free' && box.type != 'skip') {
      throw const Fmp4Exception('初始化段包含不支持的顶层盒子');
    }
  }
  if (ftypBox == null || moovBox == null) {
    throw const Fmp4Exception('初始化段不完整');
  }
  final ftyp = _parseFtyp(reader, ftypBox);
  final moov = _parseMoov(reader, moovBox, video: video, cancelled: cancelled);
  final trex = moov.mvex.trex;
  if (trex.trackId != moov.trak.trackId) {
    throw const Fmp4Exception('轨道编号与默认配置不一致');
  }
  if (trex.defaultDescriptionIndex != 0 && trex.defaultDescriptionIndex != 1) {
    throw const Fmp4Exception('默认样本描述索引无效');
  }
  final entry = moov.trak.entry;
  int? width;
  int? height;
  if (video) {
    final entryWidth = entry.width;
    final entryHeight = entry.height;
    final tkhdWidth = moov.trak.tkhd.width;
    final tkhdHeight = moov.trak.tkhd.height;
    width = entryWidth ?? tkhdWidth;
    height = entryHeight ?? tkhdHeight;
    if ((width == null) != (height == null)) {
      throw const Fmp4Exception('视频尺寸无效');
    }
    if (entryWidth != null &&
        tkhdWidth != null &&
        tkhdWidth != 0 &&
        entryWidth != tkhdWidth &&
        !_matchesDisplayWidth(entryWidth, tkhdWidth, entry.pixelAspect)) {
      throw const Fmp4Exception('轨道宽度与样本条目冲突');
    }
    if (entryHeight != null &&
        tkhdHeight != null &&
        tkhdHeight != 0 &&
        entryHeight != tkhdHeight) {
      throw const Fmp4Exception('轨道高度与样本条目冲突');
    }
  }
  final patches = <_Patch>[];
  if (moov.mvhd.duration != 0) {
    patches.add(_Patch(moov.mvhd.durationOffset, moov.mvhd.durationSize));
  }
  if (moov.trak.tkhd.duration != 0) {
    patches.add(
      _Patch(
        moov.trak.tkhd.durationOffset,
        moov.trak.tkhd.durationSize,
      ),
    );
  }
  if (moov.trak.mdhd.duration != 0) {
    patches.add(
      _Patch(
        moov.trak.mdhd.durationOffset,
        moov.trak.mdhd.durationSize,
      ),
    );
  }
  final mehd = moov.mvex.mehd;
  if (mehd != null && mehd.duration != 0) {
    patches.add(_Patch(mehd.durationOffset, mehd.durationSize));
  }
  final normalizations = <String>[];
  if (ftyp.addIso6) {
    normalizations.add('补充 iso6 兼容品牌');
  }
  if (moov.mvexBeforeTrak) {
    normalizations.add('调整 mvex 顺序');
  }
  if (patches.isNotEmpty) {
    normalizations.add('清零初始化段时长');
  }
  final metadata = moov.children.where((box) => box.type == 'udta');
  if (metadata.isNotEmpty) {
    normalizations.add('移除影片用户元数据');
  }
  final hasChanges = normalizations.isNotEmpty;
  Uint8List normalized;
  if (!hasChanges) {
    normalized = Uint8List.fromList(bytes);
  } else {
    final work = Uint8List.fromList(bytes);
    // Keep byte offsets and the original CDN identity intact. AVPlayer only
    // receives this copy, never the contents of opaque user metadata.
    for (final box in metadata) {
      work
        ..setRange(box.start + 4, box.start + 8, 'free'.codeUnits)
        ..fillRange(box.payloadStart, box.end, 0);
    }
    for (final patch in patches) {
      _writeZero(work, patch.offset, patch.size);
    }
    final Uint8List ftypBytes;
    if (ftyp.addIso6) {
      ftypBytes = _buildFtyp(
        ftyp.major,
        ftyp.minor,
        [...ftyp.compatible, 'iso6'],
      );
    } else {
      ftypBytes = Uint8List.sublistView(work, ftypBox.start, ftypBox.end);
    }
    final Uint8List moovBytes;
    if (moov.mvexBeforeTrak) {
      final ordered = <_Box>[];
      for (final child in moov.children) {
        if (child.type != 'trak' && child.type != 'mvex') {
          ordered.add(child);
        }
      }
      ordered
        ..add(moov.trak.box)
        ..add(_findChildBox(moov.children, 'mvex'));
      final builder = BytesBuilder(copy: false);
      final header = Uint8List.fromList(
        Uint8List.sublistView(work, moovBox.start, moovBox.payloadStart),
      );
      final headerData = ByteData.sublistView(header);
      if (moovBox.headerSize == 8) {
        headerData.setUint32(0, moovBox.size);
      } else {
        headerData
          ..setUint32(8, moovBox.size >> 32)
          ..setUint32(12, moovBox.size & 0xffffffff);
      }
      builder.add(header);
      for (final child in ordered) {
        builder.add(Uint8List.sublistView(work, child.start, child.end));
      }
      moovBytes = builder.takeBytes();
    } else {
      moovBytes = Uint8List.sublistView(work, moovBox.start, moovBox.end);
    }
    final output = BytesBuilder(copy: false);
    for (final box in boxes) {
      if (box.type == 'ftyp') {
        output.add(ftypBytes);
      } else if (box.type == 'moov') {
        output.add(moovBytes);
      } else {
        output.add(Uint8List.sublistView(work, box.start, box.end));
      }
    }
    normalized = output.takeBytes();
  }
  final supplementalCodecAttribute = _withCompatibilityBrand(
    entry.supplementalCodec,
    entry.compatibilityBrand,
  );
  final info = _InitInfo(
    initBytes: normalized,
    editMediaTime: moov.trak.editMediaTime,
    trackId: moov.trak.trackId,
    timescale: moov.trak.mdhd.timescale,
    handler: moov.trak.handler,
    sampleEntry: entry.type,
    sampleEntryBytes: entry.rawBytes,
    codec: entry.codec,
    supplementalCodec: entry.supplementalCodec,
    supplementalCodecAttribute: supplementalCodecAttribute,
    videoRange: entry.videoRange,
    dolbyProfile: entry.dolbyProfile,
    compatibilityId: entry.compatibilityId,
    width: width,
    height: height,
    dolbyLevel: entry.dolbyLevel,
    rpuPresentFlag: entry.rpuPresent,
    elPresentFlag: entry.elPresent,
    blPresentFlag: entry.blPresent,
    compatibilityBrand: entry.compatibilityBrand,
    colorPrimaries: entry.primaries,
    transferCharacteristics: entry.transfer,
    matrixCoefficients: entry.matrix,
    fullRange: entry.fullRange,
    bitDepth: entry.bitDepth,
    sampleRate: entry.sampleRate,
    channelCount: entry.channelCount,
    audioObjectType: entry.audioObjectType,
    av1: entry.av1,
    ec3: entry.ec3,
    initNormalizations: List<String>.unmodifiable(normalizations),
    defaultSampleDuration: trex.defaultDuration,
    defaultSampleSize: trex.defaultSize,
    defaultSampleFlags: trex.defaultFlags,
    lengthSize: entry.lengthSize,
  );
  if (hasChanges) {
    final reparsed = _parseInit(
      normalized,
      video: video,
      cancelled: cancelled,
    );
    if (reparsed.initNormalizations.isNotEmpty ||
        reparsed.trackId != info.trackId ||
        reparsed.timescale != info.timescale ||
        reparsed.handler != info.handler ||
        reparsed.sampleEntry != info.sampleEntry ||
        reparsed.codec != info.codec ||
        reparsed.supplementalCodec != info.supplementalCodec ||
        reparsed.videoRange != info.videoRange ||
        reparsed.dolbyProfile != info.dolbyProfile ||
        reparsed.compatibilityId != info.compatibilityId ||
        reparsed.editMediaTime != info.editMediaTime ||
        reparsed.width != info.width ||
        reparsed.height != info.height ||
        !_bytesEqual(reparsed.sampleEntryBytes, info.sampleEntryBytes)) {
      throw const Fmp4Exception('初始化段规范化校验失败');
    }
  }
  return info;
}

_Box _findChildBox(List<_Box> boxes, String type) {
  for (final box in boxes) {
    if (box.type == type) return box;
  }
  throw const Fmp4Exception('初始化段结构不完整');
}

_FtypInfo _parseFtyp(_ByteReader reader, _Box box) {
  if (box.payloadSize < 8 || (box.payloadSize - 8) % 4 != 0) {
    throw const Fmp4Exception('文件类型盒子长度无效');
  }
  final support = box.payloadStart;
  final major = reader.fourcc(support, box.end);
  if (!_isPrintableFourcc(major)) {
    throw const Fmp4Exception('文件类型品牌无效');
  }
  final minor = reader.u32(support + 4, box.end);
  final compatible = <String>[];
  var cursor = support + 8;
  while (cursor < box.end) {
    final brand = reader.fourcc(cursor, box.end);
    if (!_isPrintableFourcc(brand)) {
      throw const Fmp4Exception('文件类型品牌无效');
    }
    compatible.add(brand);
    cursor += 4;
  }
  const knownMajorBrands = {
    'isom',
    'iso2',
    'iso3',
    'iso4',
    'iso5',
    'iso6',
    'mp41',
    'mp42',
    'dash',
    'avc1',
    'hev1',
  };
  if (!knownMajorBrands.contains(major)) {
    throw const Fmp4Exception('不支持的初始化段品牌');
  }
  final hasIso6 = compatible.contains('iso6');
  return _FtypInfo(
    major: major,
    minor: minor,
    compatible: compatible,
    addIso6: !hasIso6,
  );
}

bool _isPrintableFourcc(String value) {
  if (value.length != 4) return false;
  for (final unit in value.codeUnits) {
    if (unit < 0x20 || unit > 0x7e) return false;
  }
  return true;
}

Uint8List _buildFtyp(String major, int minor, List<String> compatible) {
  if (!_isPrintableFourcc(major)) {
    throw const Fmp4Exception('文件类型品牌无效');
  }
  final bodyLength = 8 + compatible.length * 4;
  final bytes = Uint8List(8 + bodyLength)
    ..setRange(4, 8, 'ftyp'.codeUnits)
    ..setRange(8, 12, major.codeUnits);
  ByteData.sublistView(bytes)
    ..setUint32(0, bytes.length)
    ..setUint32(12, minor);
  var cursor = 16;
  for (final brand in compatible) {
    if (!_isPrintableFourcc(brand)) {
      throw const Fmp4Exception('文件类型品牌无效');
    }
    bytes.setRange(cursor, cursor + 4, brand.codeUnits);
    cursor += 4;
  }
  return bytes;
}

_MoovInfo _parseMoov(
  _ByteReader reader,
  _Box moovBox, {
  required bool video,
  required bool Function() cancelled,
}) {
  final children = <_Box>[];
  _MvhdInfo? mvhd;
  _TrakInfo? trak;
  _MvexInfo? mvex;
  var cursor = moovBox.payloadStart;
  var boxCount = 0;
  while (cursor < moovBox.end) {
    _checkCancelTick(cancelled, boxCount);
    final box = _readBox(reader, cursor, moovBox.end);
    children.add(box);
    boxCount++;
    if (boxCount > _maxBoxesPerParse) {
      throw const Fmp4Exception('初始化段盒子数量过多');
    }
    switch (box.type) {
      case 'mvhd':
        if (mvhd != null) {
          throw const Fmp4Exception('初始化段包含多个影片头');
        }
        mvhd = _parseMvhd(reader, box);
        break;
      case 'trak':
        if (trak != null) {
          throw const Fmp4Exception('初始化段包含多个轨道');
        }
        trak = _parseTrak(reader, box, video: video, cancelled: cancelled);
        break;
      case 'mvex':
        if (mvex != null) {
          throw const Fmp4Exception('初始化段包含多个分片扩展');
        }
        mvex = _parseMvex(reader, box);
        break;
      case 'udta':
      case 'free':
      case 'skip':
        break;
      default:
        throw const Fmp4Exception('影片盒子包含不支持的子盒子');
    }
    cursor = box.end;
  }
  if (mvhd == null || trak == null || mvex == null) {
    throw const Fmp4Exception('初始化段结构不完整');
  }
  var trakIndex = -1;
  var mvexIndex = -1;
  for (var i = 0; i < children.length; i++) {
    if (children[i].type == 'trak') trakIndex = i;
    if (children[i].type == 'mvex') mvexIndex = i;
  }
  return _MoovInfo(
    children: children,
    mvhd: mvhd,
    trak: trak,
    mvex: mvex,
    mvexBeforeTrak: mvexIndex < trakIndex,
  );
}

_MvhdInfo _parseMvhd(_ByteReader reader, _Box box) {
  if (box.payloadSize < 4) {
    throw const Fmp4Exception('影片头长度无效');
  }
  final full = reader.u32(box.payloadStart, box.end);
  final version = full >> 24;
  if (version != 0 && version != 1) {
    throw const Fmp4Exception('影片头版本无效');
  }
  final expected = version == 0 ? 100 : 112;
  if (box.payloadSize != expected) {
    throw const Fmp4Exception('影片头长度无效');
  }
  final base = box.payloadStart + 4;
  final int timescale;
  final int duration;
  final int durationOffset;
  final int durationSize;
  if (version == 0) {
    timescale = reader.u32(base + 8, box.end);
    durationOffset = base + 12;
    durationSize = 4;
    duration = reader.u32(durationOffset, box.end);
  } else {
    timescale = reader.u32(base + 16, box.end);
    durationOffset = base + 20;
    durationSize = 8;
    duration = reader.u64(durationOffset, box.end);
  }
  if (timescale <= 0) {
    throw const Fmp4Exception('影片时间基无效');
  }
  return _MvhdInfo(
    timescale: timescale,
    duration: duration,
    durationOffset: durationOffset,
    durationSize: durationSize,
  );
}

_TrakInfo _parseTrak(
  _ByteReader reader,
  _Box trakBox, {
  required bool video,
  required bool Function() cancelled,
}) {
  _Box? tkhdBox;
  _Box? mdiaBox;
  _Box? edtsBox;
  var cursor = trakBox.payloadStart;
  var boxCount = 0;
  while (cursor < trakBox.end) {
    _checkCancelTick(cancelled, boxCount);
    final box = _readBox(reader, cursor, trakBox.end);
    boxCount++;
    if (boxCount > _maxBoxesPerParse) {
      throw const Fmp4Exception('初始化段盒子数量过多');
    }
    switch (box.type) {
      case 'tkhd':
        if (tkhdBox != null) {
          throw const Fmp4Exception('轨道包含多个轨道头');
        }
        tkhdBox = box;
        break;
      case 'mdia':
        if (mdiaBox != null) {
          throw const Fmp4Exception('轨道包含多个媒体盒子');
        }
        mdiaBox = box;
        break;
      case 'edts':
        if (edtsBox != null) {
          throw const Fmp4Exception('轨道包含多个编辑列表');
        }
        edtsBox = box;
        break;
      case 'free':
      case 'skip':
        break;
      default:
        throw const Fmp4Exception('轨道包含不支持的子盒子');
    }
    cursor = box.end;
  }
  if (tkhdBox == null || mdiaBox == null) {
    throw const Fmp4Exception('轨道结构不完整');
  }
  final tkhd = _parseTkhd(reader, tkhdBox);
  _Box? mdhdBox;
  _Box? hdlrBox;
  _Box? minfBox;
  cursor = mdiaBox.payloadStart;
  boxCount = 0;
  while (cursor < mdiaBox.end) {
    _checkCancelTick(cancelled, boxCount);
    final box = _readBox(reader, cursor, mdiaBox.end);
    boxCount++;
    if (boxCount > _maxBoxesPerParse) {
      throw const Fmp4Exception('初始化段盒子数量过多');
    }
    switch (box.type) {
      case 'mdhd':
        if (mdhdBox != null) {
          throw const Fmp4Exception('媒体盒子包含多个媒体头');
        }
        mdhdBox = box;
        break;
      case 'hdlr':
        if (hdlrBox != null) {
          throw const Fmp4Exception('媒体盒子包含多个处理器盒子');
        }
        hdlrBox = box;
        break;
      case 'minf':
        if (minfBox != null) {
          throw const Fmp4Exception('媒体盒子包含多个媒体信息盒子');
        }
        minfBox = box;
        break;
      case 'free':
      case 'skip':
        break;
      default:
        throw const Fmp4Exception('媒体盒子包含不支持的子盒子');
    }
    cursor = box.end;
  }
  if (mdhdBox == null || hdlrBox == null || minfBox == null) {
    throw const Fmp4Exception('媒体结构不完整');
  }
  final mdhd = _parseMdhd(reader, mdhdBox);
  final handler = _parseHdlr(reader, hdlrBox);
  final expectedHandler = video ? 'vide' : 'soun';
  if (handler != expectedHandler) {
    throw const Fmp4Exception('轨道类型与请求不一致');
  }
  final entry = _parseMinf(
    reader,
    minfBox,
    video: video,
    cancelled: cancelled,
  );
  if (tkhd.trackId <= 0) {
    throw const Fmp4Exception('轨道编号无效');
  }
  return _TrakInfo(
    box: trakBox,
    editMediaTime: edtsBox == null ? null : _parseEdit(reader, edtsBox),
    trackId: tkhd.trackId,
    tkhd: tkhd,
    mdhd: mdhd,
    handler: handler,
    entry: entry,
  );
}

// tkhd stores display dimensions (truncated to pixels here), while stsd and
// the DASH representation describe the coded raster.
bool _matchesDisplayWidth(int coded, int display, (int, int)? aspect) {
  if (aspect == null) return false;
  final (horizontal, vertical) = aspect;
  final scaled = coded * horizontal;
  return display == scaled ~/ vertical ||
      display == (scaled + vertical ~/ 2) ~/ vertical;
}

// Only a single, open-ended, unit-rate edit can compensate for B-frame
// reordering. inspectFmp4 verifies the offset against the first fragment.
int? _parseEdit(_ByteReader reader, _Box box) {
  if (box.payloadSize == 0) return null;
  final child = _readBox(reader, box.payloadStart, box.end);
  if (child.type != 'elst' || child.end != box.end || child.payloadSize < 8) {
    throw const Fmp4Exception('编辑列表结构无效');
  }
  final p = child.payloadStart;
  final full = reader.u32(p, child.end);
  if (full != 0 && full != 0x01000000) {
    throw const Fmp4Exception('编辑列表版本或标志无效');
  }
  final count = reader.u32(p + 4, child.end);
  if (count == 0 && child.payloadSize == 8) return null;
  final width = full == 0 ? 4 : 8;
  if (count != 1 || child.payloadSize != 12 + 2 * width) {
    throw const Fmp4Exception('编辑列表长度无效');
  }
  final duration = width == 4
      ? reader.u32(p + 8, child.end)
      : reader.u64(p + 8, child.end);
  final mediaTime = width == 4
      ? reader.i32(p + 12, child.end)
      : reader.u64(p + 16, child.end);
  if (duration != 0 ||
      mediaTime < 0 ||
      reader.u32(child.end - 4, child.end) != 0x10000) {
    throw const Fmp4Exception('不支持裁剪、空白或变速编辑');
  }
  return mediaTime;
}

_TkhdInfo _parseTkhd(_ByteReader reader, _Box box) {
  if (box.payloadSize < 4) {
    throw const Fmp4Exception('轨道头长度无效');
  }
  final full = reader.u32(box.payloadStart, box.end);
  final version = full >> 24;
  if (version != 0 && version != 1) {
    throw const Fmp4Exception('轨道头版本无效');
  }
  final expected = version == 0 ? 84 : 96;
  if (box.payloadSize != expected) {
    throw const Fmp4Exception('轨道头长度无效');
  }
  final p = box.payloadStart;
  final int trackId;
  final int duration;
  final int durationOffset;
  final int durationSize;
  final int widthRaw;
  final int heightRaw;
  if (version == 0) {
    trackId = reader.u32(p + 12, box.end);
    durationOffset = p + 20;
    durationSize = 4;
    duration = reader.u32(durationOffset, box.end);
    widthRaw = reader.u32(p + 76, box.end);
    heightRaw = reader.u32(p + 80, box.end);
  } else {
    trackId = reader.u32(p + 20, box.end);
    durationOffset = p + 28;
    durationSize = 8;
    duration = reader.u64(durationOffset, box.end);
    widthRaw = reader.u32(p + 88, box.end);
    heightRaw = reader.u32(p + 92, box.end);
  }
  return _TkhdInfo(
    trackId: trackId,
    duration: duration,
    durationOffset: durationOffset,
    durationSize: durationSize,
    width: widthRaw == 0 ? null : widthRaw >> 16,
    height: heightRaw == 0 ? null : heightRaw >> 16,
  );
}

_MdhdInfo _parseMdhd(_ByteReader reader, _Box box) {
  if (box.payloadSize < 4) {
    throw const Fmp4Exception('媒体头长度无效');
  }
  final full = reader.u32(box.payloadStart, box.end);
  final version = full >> 24;
  if (version != 0 && version != 1) {
    throw const Fmp4Exception('媒体头版本无效');
  }
  final expected = version == 0 ? 24 : 36;
  if (box.payloadSize != expected) {
    throw const Fmp4Exception('媒体头长度无效');
  }
  final p = box.payloadStart;
  final int timescale;
  final int durationOffset;
  final int durationSize;
  final int duration;
  if (version == 0) {
    timescale = reader.u32(p + 12, box.end);
    durationOffset = p + 16;
    durationSize = 4;
    duration = reader.u32(durationOffset, box.end);
  } else {
    timescale = reader.u32(p + 20, box.end);
    durationOffset = p + 24;
    durationSize = 8;
    duration = reader.u64(durationOffset, box.end);
  }
  if (timescale <= 0) {
    throw const Fmp4Exception('媒体时间基无效');
  }
  return _MdhdInfo(
    timescale: timescale,
    duration: duration,
    durationOffset: durationOffset,
    durationSize: durationSize,
  );
}

String _parseHdlr(_ByteReader reader, _Box box) {
  if (box.payloadSize < 24) {
    throw const Fmp4Exception('处理器盒子长度无效');
  }
  final handler = reader.fourcc(box.payloadStart + 8, box.end);
  if (handler != 'vide' && handler != 'soun') {
    throw const Fmp4Exception('不支持的轨道处理器类型');
  }
  return handler;
}

_MvexInfo _parseMvex(_ByteReader reader, _Box box) {
  _TrexInfo? trex;
  _MehdInfo? mehd;
  int? trepTrackId;
  var cursor = box.payloadStart;
  var boxCount = 0;
  while (cursor < box.end) {
    _checkCancelTick(null, boxCount);
    final child = _readBox(reader, cursor, box.end);
    boxCount++;
    if (boxCount > _maxBoxesPerParse) {
      throw const Fmp4Exception('初始化段盒子数量过多');
    }
    switch (child.type) {
      case 'trex':
        if (trex != null) {
          throw const Fmp4Exception('分片扩展包含多个默认配置');
        }
        trex = _parseTrex(reader, child);
        break;
      case 'mehd':
        if (mehd != null) {
          throw const Fmp4Exception('分片扩展包含多个总时长盒子');
        }
        mehd = _parseMehd(reader, child);
        break;
      case 'trep':
        if (trepTrackId != null ||
            child.payloadSize != 8 ||
            reader.u32(child.payloadStart, child.end) != 0) {
          throw const Fmp4Exception('分片轨道属性配置无效');
        }
        trepTrackId = reader.u32(child.payloadStart + 4, child.end);
        break;
      case 'free':
      case 'skip':
        break;
      default:
        throw const Fmp4Exception('分片扩展包含不支持的子盒子');
    }
    cursor = child.end;
  }
  if (trex == null) {
    throw const Fmp4Exception('初始化段缺少默认分片配置');
  }
  if (trepTrackId != null && trepTrackId != trex.trackId) {
    throw const Fmp4Exception('分片轨道属性编号不匹配');
  }
  return _MvexInfo(trex: trex, mehd: mehd);
}

_TrexInfo _parseTrex(_ByteReader reader, _Box box) {
  if (box.payloadSize != 24) {
    throw const Fmp4Exception('默认分片配置长度无效');
  }
  final p = box.payloadStart;
  final full = reader.u32(p, box.end);
  final version = full >> 24;
  if (version != 0) {
    throw const Fmp4Exception('默认分片配置版本无效');
  }
  return _TrexInfo(
    trackId: reader.u32(p + 4, box.end),
    defaultDescriptionIndex: reader.u32(p + 8, box.end),
    defaultDuration: reader.u32(p + 12, box.end),
    defaultSize: reader.u32(p + 16, box.end),
    defaultFlags: reader.u32(p + 20, box.end),
  );
}

_MehdInfo _parseMehd(_ByteReader reader, _Box box) {
  if (box.payloadSize < 4) {
    throw const Fmp4Exception('分片总时长盒子长度无效');
  }
  final p = box.payloadStart;
  final full = reader.u32(p, box.end);
  final version = full >> 24;
  if (version != 0 && version != 1) {
    throw const Fmp4Exception('分片总时长盒子版本无效');
  }
  final int duration;
  final int durationOffset;
  final int durationSize;
  if (version == 0) {
    if (box.payloadSize != 8) {
      throw const Fmp4Exception('分片总时长盒子长度无效');
    }
    durationOffset = p + 4;
    durationSize = 4;
    duration = reader.u32(durationOffset, box.end);
  } else {
    if (box.payloadSize != 12) {
      throw const Fmp4Exception('分片总时长盒子长度无效');
    }
    durationOffset = p + 4;
    durationSize = 8;
    duration = reader.u64(durationOffset, box.end);
  }
  return _MehdInfo(
    duration: duration,
    durationOffset: durationOffset,
    durationSize: durationSize,
  );
}

_SampleEntryInfo _parseMinf(
  _ByteReader reader,
  _Box minfBox, {
  required bool video,
  required bool Function() cancelled,
}) {
  _Box? stblBox;
  var cursor = minfBox.payloadStart;
  var boxCount = 0;
  while (cursor < minfBox.end) {
    _checkCancelTick(cancelled, boxCount);
    final box = _readBox(reader, cursor, minfBox.end);
    boxCount++;
    if (boxCount > _maxBoxesPerParse) {
      throw const Fmp4Exception('初始化段盒子数量过多');
    }
    switch (box.type) {
      case 'vmhd':
        if (!video) {
          throw const Fmp4Exception('音轨包含视频媒体头');
        }
        if (box.payloadSize < 4) {
          throw const Fmp4Exception('视频媒体头长度无效');
        }
        break;
      case 'smhd':
        if (video) {
          throw const Fmp4Exception('视频轨包含音频媒体头');
        }
        if (box.payloadSize < 4) {
          throw const Fmp4Exception('音频媒体头长度无效');
        }
        break;
      case 'nmhd':
        if (box.payloadSize < 4) {
          throw const Fmp4Exception('媒体头长度无效');
        }
        break;
      case 'dinf':
        _parseDinf(reader, box);
        break;
      case 'stbl':
        if (stblBox != null) {
          throw const Fmp4Exception('媒体信息包含多个样本表');
        }
        stblBox = box;
        break;
      case 'free':
      case 'skip':
        break;
      default:
        throw const Fmp4Exception('媒体信息包含不支持的子盒子');
    }
    cursor = box.end;
  }
  if (stblBox == null) {
    throw const Fmp4Exception('媒体信息缺少样本表');
  }
  return _parseStbl(reader, stblBox, video: video, cancelled: cancelled);
}

void _parseDinf(_ByteReader reader, _Box dinfBox) {
  var cursor = dinfBox.payloadStart;
  _Box? dref;
  while (cursor < dinfBox.end) {
    final child = _readBox(reader, cursor, dinfBox.end);
    if (child.type == 'dref') {
      if (dref != null) {
        throw const Fmp4Exception('数据引用盒子重复');
      }
      dref = child;
    } else if (child.type != 'free' && child.type != 'skip') {
      throw const Fmp4Exception('数据信息包含不支持的子盒子');
    }
    cursor = child.end;
  }
  if (dref == null || dref.payloadSize < 8) {
    throw const Fmp4Exception('数据引用盒子无效');
  }
  final entryCount = reader.u32(dref.payloadStart + 4, dref.end);
  if (entryCount == 0) {
    throw const Fmp4Exception('数据引用为空');
  }
  var entryCursor = dref.payloadStart + 8;
  var entries = 0;
  while (entryCursor < dref.end) {
    final entry = _readBox(reader, entryCursor, dref.end);
    if (entry.type != 'url ' && entry.type != 'urn ') {
      throw const Fmp4Exception('数据引用类型不支持');
    }
    entries++;
    entryCursor = entry.end;
  }
  if (entries != entryCount) {
    throw const Fmp4Exception('数据引用数量不符');
  }
}

_SampleEntryInfo _parseStbl(
  _ByteReader reader,
  _Box stblBox, {
  required bool video,
  required bool Function() cancelled,
}) {
  _Box? stsdBox;
  var cursor = stblBox.payloadStart;
  var boxCount = 0;
  while (cursor < stblBox.end) {
    _checkCancelTick(cancelled, boxCount);
    final box = _readBox(reader, cursor, stblBox.end);
    boxCount++;
    if (boxCount > _maxBoxesPerParse) {
      throw const Fmp4Exception('初始化段盒子数量过多');
    }
    switch (box.type) {
      case 'stsd':
        if (stsdBox != null) {
          throw const Fmp4Exception('样本表包含多个样本描述');
        }
        stsdBox = box;
        break;
      case 'stts':
      case 'stsc':
      case 'stco':
      case 'co64':
      case 'stss':
      case 'ctts':
        _validateEmptyEntryTable(reader, box);
        break;
      case 'stsz':
        _validateEmptyStsz(reader, box);
        break;
      case 'stz2':
        _validateEmptyStz2(reader, box);
        break;
      case 'sdtp':
        if (box.payloadSize != 4) {
          throw const Fmp4Exception('样本表包含样本数据');
        }
        break;
      case 'free':
      case 'skip':
        break;
      default:
        throw const Fmp4Exception('样本表包含不支持的子盒子');
    }
    cursor = box.end;
  }
  if (stsdBox == null) {
    throw const Fmp4Exception('样本表缺少样本描述');
  }
  if (stsdBox.payloadSize < 8) {
    throw const Fmp4Exception('样本描述长度无效');
  }
  final full = reader.u32(stsdBox.payloadStart, stsdBox.end);
  if (full != 0) {
    throw const Fmp4Exception('样本描述版本或标志无效');
  }
  final entryCount = reader.u32(stsdBox.payloadStart + 4, stsdBox.end);
  if (entryCount != 1) {
    throw const Fmp4Exception('样本描述数量必须为一');
  }
  final entryBox = _readBox(
    reader,
    stsdBox.payloadStart + 8,
    stsdBox.end,
  );
  if (entryBox.end != stsdBox.end) {
    throw const Fmp4Exception('样本描述长度无效');
  }
  if (video) {
    return _parseVideoEntry(reader, entryBox, cancelled);
  }
  return _parseAudioEntry(reader, entryBox, cancelled);
}

void _validateEmptyEntryTable(_ByteReader reader, _Box box) {
  if (box.payloadSize != 8) {
    throw const Fmp4Exception('初始化段样本表包含样本');
  }
  final full = reader.u32(box.payloadStart, box.end);
  final version = full >> 24;
  if (version != 0) {
    throw const Fmp4Exception('初始化段样本表版本无效');
  }
  final count = reader.u32(box.payloadStart + 4, box.end);
  if (count != 0) {
    throw const Fmp4Exception('初始化段样本表包含样本');
  }
}

void _validateEmptyStsz(_ByteReader reader, _Box box) {
  if (box.payloadSize != 12) {
    throw const Fmp4Exception('初始化段样本大小表无效');
  }
  final full = reader.u32(box.payloadStart, box.end);
  if ((full >> 24) != 0) {
    throw const Fmp4Exception('初始化段样本大小表版本无效');
  }
  final count = reader.u32(box.payloadStart + 8, box.end);
  if (count != 0) {
    throw const Fmp4Exception('初始化段样本大小表包含样本');
  }
}

void _validateEmptyStz2(_ByteReader reader, _Box box) {
  if (box.payloadSize != 12) {
    throw const Fmp4Exception('初始化段样本大小表无效');
  }
  final full = reader.u32(box.payloadStart, box.end);
  if ((full >> 24) != 0) {
    throw const Fmp4Exception('初始化段样本大小表版本无效');
  }
  final count = reader.u32(box.payloadStart + 8, box.end);
  if (count != 0) {
    throw const Fmp4Exception('初始化段样本大小表包含样本');
  }
}

_SampleEntryInfo _parseVideoEntry(
  _ByteReader reader,
  _Box entryBox,
  bool Function() cancelled,
) {
  final type = entryBox.type;
  if (type == 'encv') {
    throw const Fmp4Exception('不支持加密视频轨道');
  }
  final isHevc =
      type == 'hvc1' || type == 'hev1' || type == 'dvh1' || type == 'dvhe';
  final isAvc = type == 'avc1' || type == 'avc3';
  final isAv1 = type == 'av01';
  if (!isHevc && !isAvc && !isAv1) {
    throw const Fmp4Exception('不支持的视频样本条目');
  }
  if (entryBox.payloadSize < 78) {
    throw const Fmp4Exception('视频样本条目长度无效');
  }
  final p = entryBox.payloadStart;
  final dataRef = reader.u16(p + 6, entryBox.end);
  if (dataRef != 0 && dataRef != 1) {
    throw const Fmp4Exception('样本数据引用无效');
  }
  final widthRaw = reader.u16(p + 24, entryBox.end);
  final heightRaw = reader.u16(p + 26, entryBox.end);
  if ((widthRaw == 0) != (heightRaw == 0)) {
    throw const Fmp4Exception('视频尺寸无效');
  }
  final int? width = widthRaw == 0 ? null : widthRaw;
  final int? height = heightRaw == 0 ? null : heightRaw;
  _HevcConfig? hevcConfig;
  _AvcConfig? avcConfig;
  _Av1Config? av1;
  _DvConfig? dvConfig;
  _ColorInfo? colr;
  var progressiveField = false;
  (int, int)? pixelAspect;
  var cursor = p + 78;
  var boxCount = 0;
  while (cursor < entryBox.end) {
    _checkCancelTick(cancelled, boxCount);
    final child = _readBox(reader, cursor, entryBox.end);
    boxCount++;
    if (boxCount > _maxBoxesPerParse) {
      throw const Fmp4Exception('初始化段盒子数量过多');
    }
    switch (child.type) {
      case 'hvcC':
        if (!isHevc) {
          throw const Fmp4Exception('视频样本条目包含不匹配的解码配置');
        }
        if (hevcConfig != null) {
          throw const Fmp4Exception('视频样本条目包含重复解码配置');
        }
        hevcConfig = _parseHevcConfig(
          Uint8List.fromList(
            Uint8List.sublistView(reader.bytes, child.payloadStart, child.end),
          ),
        );
        break;
      case 'av1C':
        if (!isAv1 || av1 != null) {
          throw const Fmp4Exception('AV1 解码配置重复或与样本条目不匹配');
        }
        av1 = _parseAv1Config(reader, child);
        break;
      case 'avcC':
        if (!isAvc) {
          throw const Fmp4Exception('视频样本条目包含不匹配的解码配置');
        }
        if (avcConfig != null) {
          throw const Fmp4Exception('视频样本条目包含重复解码配置');
        }
        avcConfig = _parseAvcConfig(
          Uint8List.fromList(
            Uint8List.sublistView(reader.bytes, child.payloadStart, child.end),
          ),
        );
        break;
      case 'dvcC':
      case 'dvvC':
        if (!isHevc) {
          throw const Fmp4Exception('视频样本条目包含不匹配的杜比配置');
        }
        if (dvConfig != null) {
          throw const Fmp4Exception('杜比视界配置重复或冲突');
        }
        dvConfig = _parseDvConfig(reader, child);
        break;
      case 'colr':
        if (colr != null) {
          throw const Fmp4Exception('色彩信息重复');
        }
        colr = _parseColr(reader, child);
        if (isAv1 &&
            (child.payloadSize != 11 ||
                reader.u8(child.end - 1, child.end) & 0x7f != 0)) {
          throw const Fmp4Exception('AV1 的 nclx 色彩声明无效');
        }
        break;
      case 'fiel':
        // FFmpeg 8 writes field handling even for progressive HEVC.
        if (progressiveField ||
            child.payloadSize != 2 ||
            reader.bytes[child.payloadStart] != 1 ||
            reader.bytes[child.payloadStart + 1] != 0) {
          throw const Fmp4Exception('不支持的场序配置');
        }
        progressiveField = true;
        break;
      case 'pasp':
        if (pixelAspect != null || child.payloadSize != 8) {
          throw const Fmp4Exception('像素宽高比配置重复或长度无效');
        }
        final horizontal = reader.u32(child.payloadStart, child.end);
        final vertical = reader.u32(child.payloadStart + 4, child.end);
        if (horizontal == 0 || vertical == 0) {
          throw const Fmp4Exception('像素宽高比无效');
        }
        pixelAspect = (horizontal, vertical);
        break;
      case 'btrt':
        if (child.payloadSize != 12) {
          throw const Fmp4Exception('码率配置长度无效');
        }
        break;
      case 'clap':
        if (child.payloadSize != 32) {
          throw const Fmp4Exception('裁剪配置长度无效');
        }
        break;
      case 'mdcv':
        if (isAv1) throw const Fmp4Exception('暂不支持含 HDR 元数据的 AV1');
        if (child.payloadSize != 24) {
          throw const Fmp4Exception('母版显示配置长度无效');
        }
        break;
      case 'clli':
        if (isAv1) throw const Fmp4Exception('暂不支持含 HDR 元数据的 AV1');
        if (child.payloadSize != 4) {
          throw const Fmp4Exception('内容亮度配置长度无效');
        }
        break;
      case 'free':
      case 'skip':
        break;
      case 'sinf':
      case 'tenc':
      case 'pssh':
      case 'senc':
        throw const Fmp4Exception('不支持加密视频轨道');
      default:
        throw const Fmp4Exception('视频样本条目包含未知配置');
    }
    cursor = child.end;
  }
  if ((isHevc && hevcConfig == null) ||
      (isAvc && avcConfig == null) ||
      (isAv1 && av1 == null)) {
    throw const Fmp4Exception('视频样本条目缺少解码配置');
  }
  if ((type == 'dvh1' || type == 'dvhe') && dvConfig == null) {
    throw const Fmp4Exception('杜比视界样本条目缺少配置');
  }
  final isProfile5 = dvConfig != null && dvConfig.profile == 5;
  final vuiColor = hevcConfig == null
      ? avcConfig?.vuiColor ?? av1?.color
      : _toVuiColor(hevcConfig.vuiColor);
  final mergedColor = isProfile5 ? null : _mergeColor(colr, vuiColor);
  if (av1 != null) {
    _validateAv1Color(mergedColor);
  } else if (!isProfile5) {
    _validateColor(mergedColor);
  }
  final rawBytes = Uint8List.fromList(
    Uint8List.sublistView(reader.bytes, entryBox.start, entryBox.end),
  );
  if (dvConfig != null || type == 'dvh1' || type == 'dvhe') {
    if (dvConfig == null || hevcConfig == null) {
      throw const Fmp4Exception('杜比视界配置不完整');
    }
    if (dvConfig.profile == 5 && type != 'dvh1' && type != 'dvhe') {
      throw const Fmp4Exception('杜比视界 Profile 5 样本条目不匹配');
    }
    if (dvConfig.profile != 5 && mergedColor != null) {
      final primaries = mergedColor.primaries;
      if (primaries != null && primaries != 9) {
        throw const Fmp4Exception('杜比视界原色与配置冲突');
      }
      final matrix = mergedColor.matrix;
      if (matrix != null && matrix != 9) {
        throw const Fmp4Exception('杜比视界矩阵与配置冲突');
      }
    }
    final transfer = mergedColor?.transfer;
    final String range;
    switch (dvConfig.profile) {
      case 5:
        range = 'PQ';
        break;
      case 8:
        switch (dvConfig.compatibilityId) {
          case 1:
            if (transfer != null && transfer != 16) {
              throw const Fmp4Exception('杜比视界传递函数与配置冲突');
            }
            range = 'PQ';
            break;
          case 4:
            if (transfer != null && transfer != 18) {
              throw const Fmp4Exception('杜比视界传递函数与配置冲突');
            }
            range = 'HLG';
            break;
          default:
            throw const Fmp4Exception('不支持的杜比视界兼容标识');
        }
        break;
      default:
        throw const Fmp4Exception('不支持的杜比视界配置');
    }
    final dvFourcc = type == 'dvh1' || type == 'dvhe'
        ? type
        : (type == 'hvc1' ? 'dvh1' : 'dvhe');
    final dvCodec = _dvCodecString(
      dvFourcc,
      dvConfig.profile,
      dvConfig.level,
    );
    final String codec;
    final String? supplemental;
    if (type == 'dvh1' || type == 'dvhe') {
      codec = dvCodec;
      supplemental = null;
    } else {
      codec = _hevcCodecString(type, hevcConfig);
      supplemental = dvCodec;
    }
    final brand = switch (dvConfig.compatibilityId) {
      1 => 'db1p',
      4 => 'db4h',
      _ => null,
    };
    return _SampleEntryInfo(
      type: type,
      width: width,
      height: height,
      pixelAspect: pixelAspect,
      codec: codec,
      supplementalCodec: supplemental,
      videoRange: range,
      dolbyProfile: dvConfig.profile,
      compatibilityId: dvConfig.compatibilityId,
      dolbyLevel: dvConfig.level,
      rpuPresent: dvConfig.rpuPresent,
      elPresent: dvConfig.elPresent,
      blPresent: dvConfig.blPresent,
      compatibilityBrand: brand,
      primaries: mergedColor?.primaries,
      transfer: mergedColor?.transfer,
      matrix: mergedColor?.matrix,
      fullRange: mergedColor?.fullRange,
      bitDepth: hevcConfig.bitDepthLuma,
      sampleRate: null,
      channelCount: null,
      audioObjectType: null,
      lengthSize: hevcConfig.lengthSize,
      rawBytes: rawBytes,
    );
  }
  if (isHevc) {
    final hevc = hevcConfig!;
    return _SampleEntryInfo(
      type: type,
      width: width,
      height: height,
      pixelAspect: pixelAspect,
      codec: _hevcCodecString(type, hevc),
      supplementalCodec: null,
      videoRange: _videoRangeFromTransfer(mergedColor?.transfer),
      dolbyProfile: null,
      compatibilityId: null,
      dolbyLevel: null,
      rpuPresent: null,
      elPresent: null,
      blPresent: null,
      compatibilityBrand: null,
      primaries: mergedColor?.primaries,
      transfer: mergedColor?.transfer,
      matrix: mergedColor?.matrix,
      fullRange: mergedColor?.fullRange,
      bitDepth: hevc.bitDepthLuma,
      sampleRate: null,
      channelCount: null,
      audioObjectType: null,
      lengthSize: hevc.lengthSize,
      rawBytes: rawBytes,
    );
  }
  return _SampleEntryInfo(
    type: type,
    width: width,
    height: height,
    pixelAspect: pixelAspect,
    av1: av1,
    codec: av1?.codec(mergedColor) ?? _avcCodecString(type, avcConfig!),
    supplementalCodec: null,
    videoRange: _videoRangeFromTransfer(mergedColor?.transfer),
    dolbyProfile: null,
    compatibilityId: null,
    dolbyLevel: null,
    rpuPresent: null,
    elPresent: null,
    blPresent: null,
    compatibilityBrand: null,
    primaries: mergedColor?.primaries,
    transfer: mergedColor?.transfer,
    matrix: mergedColor?.matrix,
    fullRange: mergedColor?.fullRange,
    bitDepth: av1?.depth ?? 8,
    sampleRate: null,
    channelCount: null,
    audioObjectType: null,
    lengthSize: avcConfig?.lengthSize ?? 0,
    rawBytes: rawBytes,
  );
}

_ColorInfo? _toVuiColor(_ColorInfo? color) {
  if (color == null) return null;
  return _ColorInfo(
    primaries: color.primaries,
    transfer: color.transfer,
    matrix: color.matrix,
  );
}

_ColorInfo? _mergeColor(_ColorInfo? a, _ColorInfo? b) {
  if (a == null && b == null) return null;
  int? merge(int? x, int? y) {
    final left = x == 2 ? null : x;
    final right = y == 2 ? null : y;
    if (left != null && right != null && left != right) {
      throw const Fmp4Exception('色彩信息冲突');
    }
    return left ?? right;
  }

  if (a?.fullRange != null &&
      b?.fullRange != null &&
      a!.fullRange != b!.fullRange) {
    throw const Fmp4Exception('视频范围信息冲突');
  }
  return _ColorInfo(
    primaries: merge(a?.primaries, b?.primaries),
    transfer: merge(a?.transfer, b?.transfer),
    matrix: merge(a?.matrix, b?.matrix),
    fullRange: a?.fullRange ?? b?.fullRange,
  );
}

void _validateColor(_ColorInfo? color) {
  if (color == null) return;
  const validPrimaries = {
    1,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    12,
    22,
  };
  const validTransfer = {1, 6, 7, 16, 18};
  const validMatrix = {0, 1, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14};
  final primaries = color.primaries;
  if (primaries != null && !validPrimaries.contains(primaries)) {
    throw const Fmp4Exception('不支持的色彩原色');
  }
  final transfer = color.transfer;
  if (transfer != null && !validTransfer.contains(transfer)) {
    throw const Fmp4Exception('不支持的传递函数');
  }
  final matrix = color.matrix;
  if (matrix != null && !validMatrix.contains(matrix)) {
    throw const Fmp4Exception('不支持的色彩矩阵');
  }
}

String? _videoRangeFromTransfer(int? transfer) {
  if (transfer == null) return null;
  return switch (transfer) {
    16 => 'PQ',
    18 => 'HLG',
    1 || 6 || 7 => 'SDR',
    _ => throw const Fmp4Exception('不支持的传递函数'),
  };
}

_ColorInfo _parseColr(_ByteReader reader, _Box box) {
  if (box.payloadSize < 10) {
    throw const Fmp4Exception('色彩信息长度无效');
  }
  final p = box.payloadStart;
  final kind = reader.fourcc(p, box.end);
  final primaries = reader.u16(p + 4, box.end);
  final transfer = reader.u16(p + 6, box.end);
  final matrix = reader.u16(p + 8, box.end);
  bool? fullRange;
  if (kind == 'nclx') {
    if (box.payloadSize != 10 && box.payloadSize != 11) {
      throw const Fmp4Exception('色彩信息长度无效');
    }
    if (box.payloadSize == 11) {
      fullRange = (reader.u8(p + 10, box.end) & 0x80) != 0;
    }
  } else if (kind == 'nclc') {
    if (box.payloadSize != 10) {
      throw const Fmp4Exception('色彩信息长度无效');
    }
  } else {
    throw const Fmp4Exception('不支持的色彩信息类型');
  }
  return _ColorInfo(
    primaries: primaries,
    transfer: transfer,
    matrix: matrix,
    fullRange: fullRange,
  );
}

_HevcConfig _parseHevcConfig(Uint8List bytes) {
  final reader = _ByteReader(bytes);
  if (bytes.length < 23) {
    throw const Fmp4Exception('HEVC 解码配置长度无效');
  }
  if (reader.u8(0, bytes.length) != 1) {
    throw const Fmp4Exception('HEVC 解码配置版本无效');
  }
  final b1 = reader.u8(1, bytes.length);
  final profileSpace = (b1 >> 6) & 3;
  final tier = (b1 >> 5) & 1;
  final profileIdc = b1 & 0x1f;
  final compatibilityFlags = reader.u32(2, bytes.length);
  final constraintBytes = List<int>.generate(
    6,
    (index) => reader.u8(6 + index, bytes.length),
  );
  final levelIdc = reader.u8(12, bytes.length);
  final chromaFormat = reader.u8(16, bytes.length) & 3;
  final bitDepthLuma = (reader.u8(17, bytes.length) & 7) + 8;
  final bitDepthChroma = (reader.u8(18, bytes.length) & 7) + 8;
  final lengthSize = (reader.u8(21, bytes.length) & 3) + 1;
  if (lengthSize == 3) {
    throw const Fmp4Exception('HEVC 样本长度字段无效');
  }
  if (bitDepthLuma > 16 || bitDepthChroma > 16) {
    throw const Fmp4Exception('HEVC 位深无效');
  }
  final arrayCount = reader.u8(22, bytes.length);
  if (arrayCount > 64) {
    throw const Fmp4Exception('HEVC 参数集数量过多');
  }
  var cursor = 23;
  var totalNals = 0;
  for (var i = 0; i < arrayCount; i++) {
    if (cursor + 3 > bytes.length) {
      throw const Fmp4Exception('HEVC 解码配置截断');
    }
    final header = reader.u8(cursor, bytes.length);
    final nalType = header & 0x3f;
    if (nalType == 0) {
      throw const Fmp4Exception('HEVC 参数集类型无效');
    }
    final count = reader.u16(cursor + 1, bytes.length);
    cursor += 3;
    totalNals += count;
    if (totalNals > 4096) {
      throw const Fmp4Exception('HEVC 参数集数量过多');
    }
    for (var j = 0; j < count; j++) {
      if (cursor + 2 > bytes.length) {
        throw const Fmp4Exception('HEVC 解码配置截断');
      }
      final length = reader.u16(cursor, bytes.length);
      cursor += 2;
      if (length == 0 || cursor + length > bytes.length) {
        throw const Fmp4Exception('HEVC 参数集长度无效');
      }
      cursor += length;
    }
  }
  if (cursor != bytes.length) {
    throw const Fmp4Exception('HEVC 解码配置长度无效');
  }
  final vui = readHevcColor(bytes);
  return _HevcConfig(
    profileSpace: profileSpace,
    tier: tier,
    profileIdc: profileIdc,
    compatibilityFlags: compatibilityFlags,
    constraintBytes: constraintBytes,
    levelIdc: levelIdc,
    chromaFormat: chromaFormat,
    bitDepthLuma: bitDepthLuma,
    bitDepthChroma: bitDepthChroma,
    lengthSize: lengthSize,
    vuiColor: vui == null
        ? null
        : _ColorInfo(
            primaries: vui.primaries,
            transfer: vui.transfer,
            matrix: vui.matrix,
          ),
  );
}

_AvcConfig _parseAvcConfig(Uint8List bytes) {
  final reader = _ByteReader(bytes);
  if (bytes.length < 7) {
    throw const Fmp4Exception('AVC 解码配置长度无效');
  }
  if (reader.u8(0, bytes.length) != 1) {
    throw const Fmp4Exception('AVC 解码配置版本无效');
  }
  final profile = reader.u8(1, bytes.length);
  final compatibility = reader.u8(2, bytes.length);
  final level = reader.u8(3, bytes.length);
  final lengthSize = (reader.u8(4, bytes.length) & 3) + 1;
  if (lengthSize == 3) {
    throw const Fmp4Exception('AVC 样本长度字段无效');
  }
  final spsCount = reader.u8(5, bytes.length) & 0x1f;
  var cursor = 6;
  if (spsCount > 32) {
    throw const Fmp4Exception('AVC 参数集数量过多');
  }
  _ColorInfo? vuiColor;
  var known = true;
  for (var i = 0; i < spsCount; i++) {
    if (cursor + 2 > bytes.length) {
      throw const Fmp4Exception('AVC 解码配置截断');
    }
    final length = reader.u16(cursor, bytes.length);
    cursor += 2;
    if (length == 0 || cursor + length > bytes.length) {
      throw const Fmp4Exception('AVC 参数集长度无效');
    }
    final color = readAvcSpsColor(
      Uint8List.sublistView(bytes, cursor, cursor + length),
      profile,
    );
    if (color == null) {
      known = false;
    } else {
      vuiColor = _mergeColor(
        vuiColor,
        _ColorInfo(
          primaries: color.primaries,
          transfer: color.transfer,
          matrix: color.matrix,
          fullRange: color.fullRange,
        ),
      );
    }
    cursor += length;
  }
  if (cursor + 1 > bytes.length) {
    throw const Fmp4Exception('AVC 解码配置截断');
  }
  final ppsCount = reader.u8(cursor, bytes.length);
  cursor++;
  if (ppsCount > 256) {
    throw const Fmp4Exception('AVC 参数集数量过多');
  }
  for (var i = 0; i < ppsCount; i++) {
    if (cursor + 2 > bytes.length) {
      throw const Fmp4Exception('AVC 解码配置截断');
    }
    final length = reader.u16(cursor, bytes.length);
    cursor += 2;
    if (length == 0 || cursor + length > bytes.length) {
      throw const Fmp4Exception('AVC 参数集长度无效');
    }
    cursor += length;
  }
  if (cursor < bytes.length) {
    if (bytes.length - cursor < 4) {
      throw const Fmp4Exception('AVC 解码配置长度无效');
    }
    final extensionCount = reader.u8(cursor + 3, bytes.length);
    cursor += 4;
    if (extensionCount > 32) {
      throw const Fmp4Exception('AVC 参数集数量过多');
    }
    for (var i = 0; i < extensionCount; i++) {
      if (cursor + 2 > bytes.length) {
        throw const Fmp4Exception('AVC 解码配置截断');
      }
      final length = reader.u16(cursor, bytes.length);
      cursor += 2;
      if (length == 0 || cursor + length > bytes.length) {
        throw const Fmp4Exception('AVC 参数集长度无效');
      }
      cursor += length;
    }
  }
  if (cursor != bytes.length) {
    throw const Fmp4Exception('AVC 解码配置长度无效');
  }
  return _AvcConfig(
    vuiColor: known ? vuiColor : null,
    profile: profile,
    compatibility: compatibility,
    level: level,
    lengthSize: lengthSize,
  );
}

_DvConfig _parseDvConfig(_ByteReader reader, _Box box) {
  if (box.payloadSize < 5) {
    throw const Fmp4Exception('杜比视界配置长度无效');
  }
  final p = box.payloadStart;
  if (reader.u8(p, box.end) != 1) {
    throw const Fmp4Exception('杜比视界配置版本无效');
  }
  final flags = reader.u16(p + 2, box.end);
  final profile = flags >> 9;
  final level = (flags >> 3) & 0x3f;
  final rpuPresent = ((flags >> 2) & 1) == 1;
  final elPresent = ((flags >> 1) & 1) == 1;
  final blPresent = (flags & 1) == 1;
  final compatibility = reader.u8(p + 4, box.end) >> 4;
  final usesDvvC = box.type == 'dvvC';
  if (profile != 5 && profile != 8) {
    throw const Fmp4Exception('不支持的杜比视界配置');
  }
  if (level <= 0) {
    throw const Fmp4Exception('杜比视界等级无效');
  }
  if (elPresent) {
    throw const Fmp4Exception('不支持双层杜比视界');
  }
  if (!blPresent) {
    throw const Fmp4Exception('杜比视界缺少基础层');
  }
  if (!rpuPresent) {
    throw const Fmp4Exception('杜比视界缺少参考图像单元');
  }
  if (profile == 5 && usesDvvC) {
    throw const Fmp4Exception('杜比视界配置盒子与 Profile 冲突');
  }
  if (profile == 8 && !usesDvvC) {
    throw const Fmp4Exception('杜比视界配置盒子与 Profile 冲突');
  }
  if (profile == 5 && compatibility != 0) {
    throw const Fmp4Exception('杜比视界兼容标识与配置冲突');
  }
  if (profile == 8 && compatibility != 1 && compatibility != 4) {
    throw const Fmp4Exception('不支持的杜比视界兼容标识');
  }
  return _DvConfig(
    profile: profile,
    level: level,
    compatibilityId: compatibility,
    rpuPresent: rpuPresent,
    elPresent: elPresent,
    blPresent: blPresent,
  );
}

_SampleEntryInfo _parseAudioEntry(
  _ByteReader reader,
  _Box entryBox,
  bool Function() cancelled,
) {
  final type = entryBox.type;
  if (type == 'enca') {
    throw const Fmp4Exception('不支持加密音频轨道');
  }
  final configType = switch (type) {
    'mp4a' => 'esds',
    'fLaC' => 'dfLa',
    'ec-3' => 'dec3',
    _ => null,
  };
  if (configType == null) {
    throw const Fmp4Exception('不支持的音频样本条目');
  }
  if (entryBox.payloadSize < 28) {
    throw const Fmp4Exception('音频样本条目长度无效');
  }
  final p = entryBox.payloadStart;
  final dataRef = reader.u16(p + 6, entryBox.end);
  if (dataRef != 0 && dataRef != 1) {
    throw const Fmp4Exception('样本数据引用无效');
  }
  final version = reader.u16(p + 8, entryBox.end);
  if (version != 0) {
    throw const Fmp4Exception('不支持的音频样本条目版本');
  }
  var channelCount = reader.u16(p + 16, entryBox.end);
  final sampleSize = reader.u16(p + 18, entryBox.end);
  if (channelCount <= 0 || sampleSize <= 0) {
    throw const Fmp4Exception('音频声道或样本宽度无效');
  }
  final sampleRateRaw = reader.u32(p + 24, entryBox.end);
  var sampleRate = sampleRateRaw >> 16;
  if ((sampleRate == 0 && type != 'fLaC') ||
      (type != 'mp4a' && sampleRateRaw & 0xffff != 0)) {
    throw const Fmp4Exception('音频采样率无效');
  }
  _Box? config;
  var cursor = p + 28;
  var boxCount = 0;
  while (cursor < entryBox.end) {
    _checkCancelTick(cancelled, boxCount);
    final child = _readBox(reader, cursor, entryBox.end);
    boxCount++;
    if (boxCount > _maxBoxesPerParse) {
      throw const Fmp4Exception('初始化段盒子数量过多');
    }
    switch (child.type) {
      case 'esds':
      case 'dfLa':
      case 'dec3':
        if (child.type != configType || config != null) {
          throw const Fmp4Exception('音频解码配置重复或与样本条目不匹配');
        }
        config = child;
        break;
      case 'btrt':
        if (child.payloadSize != 12) {
          throw const Fmp4Exception('码率配置长度无效');
        }
        break;
      case 'free':
      case 'skip':
        break;
      case 'sinf':
      case 'tenc':
      case 'pssh':
      case 'senc':
        throw const Fmp4Exception('不支持加密音频轨道');
      default:
        throw const Fmp4Exception('音频样本条目包含未知配置');
    }
    cursor = child.end;
  }
  if (config == null) {
    throw const Fmp4Exception('音频样本条目缺少解码配置');
  }
  _Ec3Config? ec3;
  int? objectType;
  if (type == 'fLaC') {
    sampleRate = _parseFlac(
      reader,
      config,
      sampleRate,
      channelCount,
      sampleSize,
    );
  } else if (type == 'ec-3') {
    ec3 = _parseEc3(reader, config, sampleRate, channelCount, sampleSize);
    channelCount = ec3.channels;
  } else {
    objectType = _parseEsds(reader, config).audioObjectType;
  }
  final rawBytes = Uint8List.fromList(
    Uint8List.sublistView(reader.bytes, entryBox.start, entryBox.end),
  );
  return _SampleEntryInfo(
    type: type,
    width: null,
    height: null,
    codec: objectType == null ? type : 'mp4a.40.$objectType',
    ec3: ec3,
    supplementalCodec: null,
    videoRange: null,
    dolbyProfile: null,
    compatibilityId: null,
    dolbyLevel: null,
    rpuPresent: null,
    elPresent: null,
    blPresent: null,
    compatibilityBrand: null,
    primaries: null,
    transfer: null,
    matrix: null,
    fullRange: null,
    bitDepth: ec3 == null ? sampleSize : null,
    sampleRate: sampleRate,
    channelCount: channelCount,
    audioObjectType: objectType,
    lengthSize: objectType == null ? 0 : 4,
    rawBytes: rawBytes,
  );
}

final class _Descriptor {
  const _Descriptor({
    required this.tag,
    required this.contentStart,
    required this.contentEnd,
    required this.next,
  });

  final int tag;
  final int contentStart;
  final int contentEnd;
  final int next;
}

_Descriptor _readDescriptor(_ByteReader reader, int offset, int limit) {
  if (offset >= limit) {
    throw const Fmp4Exception('音频描述符截断');
  }
  final tag = reader.u8(offset, limit);
  var cursor = offset + 1;
  var length = 0;
  var count = 0;
  while (true) {
    if (cursor >= limit) {
      throw const Fmp4Exception('音频描述符截断');
    }
    final b = reader.u8(cursor, limit);
    cursor++;
    length = (length << 7) | (b & 0x7f);
    count++;
    if (length > limit) {
      throw const Fmp4Exception('音频描述符长度无效');
    }
    if ((b & 0x80) == 0) break;
    if (count >= 4) {
      throw const Fmp4Exception('音频描述符长度无效');
    }
  }
  final contentEnd = _checkedAdd(cursor, length);
  if (contentEnd > limit) {
    throw const Fmp4Exception('音频描述符截断');
  }
  return _Descriptor(
    tag: tag,
    contentStart: cursor,
    contentEnd: contentEnd,
    next: contentEnd,
  );
}

_EsdsInfo _parseEsds(_ByteReader reader, _Box box) {
  if (box.payloadSize < 5) {
    throw const Fmp4Exception('音频解码配置长度无效');
  }
  final full = reader.u32(box.payloadStart, box.end);
  if ((full >> 24) != 0) {
    throw const Fmp4Exception('音频解码配置版本无效');
  }
  var cursor = box.payloadStart + 4;
  _Descriptor? esDescriptor;
  var descriptorCount = 0;
  while (cursor < box.end) {
    descriptorCount++;
    if (descriptorCount > 256) {
      throw const Fmp4Exception('音频描述符数量过多');
    }
    final descriptor = _readDescriptor(reader, cursor, box.end);
    if (descriptor.tag == 0x03) {
      if (esDescriptor != null) {
        throw const Fmp4Exception('音频解码配置重复');
      }
      esDescriptor = descriptor;
    } else if (descriptor.tag != 0x06) {
      throw const Fmp4Exception('音频解码配置包含未知描述符');
    }
    cursor = descriptor.next;
  }
  if (esDescriptor == null) {
    throw const Fmp4Exception('音频解码配置缺少描述符');
  }
  var pos = esDescriptor.contentStart;
  final esEnd = esDescriptor.contentEnd;
  if (esEnd - pos < 3) {
    throw const Fmp4Exception('音频描述符截断');
  }
  pos += 2;
  final flags = reader.u8(pos, esEnd);
  pos++;
  if ((flags & 0x80) != 0) {
    if (esEnd - pos < 2) {
      throw const Fmp4Exception('音频描述符截断');
    }
    pos += 2;
  }
  if ((flags & 0x40) != 0) {
    if (pos >= esEnd) {
      throw const Fmp4Exception('音频描述符截断');
    }
    final urlLength = reader.u8(pos, esEnd);
    pos++;
    if (esEnd - pos < urlLength) {
      throw const Fmp4Exception('音频描述符截断');
    }
    pos += urlLength;
  }
  if ((flags & 0x20) != 0) {
    if (esEnd - pos < 2) {
      throw const Fmp4Exception('音频描述符截断');
    }
    pos += 2;
  }
  _Descriptor? decoderConfig;
  descriptorCount = 0;
  while (pos < esEnd) {
    descriptorCount++;
    if (descriptorCount > 256) {
      throw const Fmp4Exception('音频描述符数量过多');
    }
    final descriptor = _readDescriptor(reader, pos, esEnd);
    if (descriptor.tag == 0x04) {
      if (decoderConfig != null) {
        throw const Fmp4Exception('音频解码配置重复');
      }
      decoderConfig = descriptor;
    } else if (descriptor.tag != 0x06) {
      throw const Fmp4Exception('音频解码配置包含未知描述符');
    }
    pos = descriptor.next;
  }
  if (decoderConfig == null) {
    throw const Fmp4Exception('音频解码配置缺少解码器描述符');
  }
  final decoderStart = decoderConfig.contentStart;
  final decoderEnd = decoderConfig.contentEnd;
  if (decoderEnd - decoderStart < 13) {
    throw const Fmp4Exception('音频解码器描述符截断');
  }
  final objectType = reader.u8(decoderStart, decoderEnd);
  if (objectType != 0x40) {
    throw const Fmp4Exception('不支持的音频编码类型');
  }
  var inner = decoderStart + 13;
  _Descriptor? audioSpecificConfig;
  descriptorCount = 0;
  while (inner < decoderEnd) {
    descriptorCount++;
    if (descriptorCount > 256) {
      throw const Fmp4Exception('音频描述符数量过多');
    }
    final descriptor = _readDescriptor(reader, inner, decoderEnd);
    if (descriptor.tag == 0x05) {
      if (audioSpecificConfig != null) {
        throw const Fmp4Exception('音频专用配置重复');
      }
      audioSpecificConfig = descriptor;
    } else if (descriptor.tag != 0x06) {
      throw const Fmp4Exception('音频解码配置包含未知描述符');
    }
    inner = descriptor.next;
  }
  if (audioSpecificConfig == null ||
      audioSpecificConfig.contentEnd <= audioSpecificConfig.contentStart) {
    throw const Fmp4Exception('音频缺少专用配置');
  }
  final audioObjectType = _parseAudioObjectType(
    reader,
    audioSpecificConfig.contentStart,
    audioSpecificConfig.contentEnd,
  );
  return _EsdsInfo(audioObjectType: audioObjectType);
}

int _parseAudioObjectType(_ByteReader reader, int start, int end) {
  final bits = _BitCursor(reader, start, end);
  var audioObjectType = bits.read(5);
  if (audioObjectType == 31) {
    audioObjectType = 32 + bits.read(6);
  }
  if (audioObjectType < 1 || audioObjectType > 31) {
    throw const Fmp4Exception('不支持的音频对象类型');
  }
  const supportedTypes = {1, 2, 3, 4, 5, 29};
  if (!supportedTypes.contains(audioObjectType)) {
    throw const Fmp4Exception('不支持的音频对象类型');
  }
  final frequencyIndex = bits.read(4);
  if (frequencyIndex == 15) {
    final explicitRate = bits.read(24);
    if (explicitRate <= 0) {
      throw const Fmp4Exception('音频采样率无效');
    }
  } else if (frequencyIndex >= 13) {
    throw const Fmp4Exception('音频采样率索引无效');
  }
  final channelConfig = bits.read(4);
  if (channelConfig > 7) {
    throw const Fmp4Exception('音频声道配置无效');
  }
  return audioObjectType;
}

final class _BitCursor {
  _BitCursor(this.reader, int startByte, this.endByte)
    : _bit = startByte * 8,
      _limit = endByte * 8;

  final _ByteReader reader;
  final int endByte;
  final int _limit;
  int _bit;

  int read(int count) {
    if (count < 0 || count > 32 || _bit + count > _limit) {
      throw const Fmp4Exception('编码配置数据截断');
    }
    var value = 0;
    for (var i = 0; i < count; i++) {
      final byte = reader.u8(_bit >> 3, endByte);
      final bit = (byte >> (7 - (_bit & 7))) & 1;
      value = (value << 1) | bit;
      _bit++;
    }
    return value;
  }
}

String _hevcCodecString(String entryType, _HevcConfig config) {
  final reversed = _reverseBits32(config.compatibilityFlags);
  final buffer = StringBuffer(entryType)
    ..write('.')
    ..write(
      switch (config.profileSpace) {
        1 => 'A',
        2 => 'B',
        3 => 'C',
        _ => '',
      },
    )
    ..write(config.profileIdc)
    ..write('.')
    ..write(reversed.toRadixString(16))
    ..write('.')
    ..write(config.tier == 1 ? 'H' : 'L')
    ..write(config.levelIdc);
  var last = config.constraintBytes.length - 1;
  while (last >= 0 && config.constraintBytes[last] == 0) {
    last--;
  }
  for (var i = 0; i <= last; i++) {
    buffer
      ..write('.')
      ..write(
        config.constraintBytes[i]
            .toRadixString(16)
            .padLeft(2, '0')
            .toUpperCase(),
      );
  }
  return buffer.toString();
}

int _reverseBits32(int value) {
  var result = 0;
  var input = value;
  for (var i = 0; i < 32; i++) {
    result = (result << 1) | (input & 1);
    input >>= 1;
  }
  return result;
}

String _avcCodecString(String entryType, _AvcConfig config) {
  String hex2(int value) =>
      value.toRadixString(16).padLeft(2, '0').toUpperCase();
  return '$entryType.${hex2(config.profile)}${hex2(config.compatibility)}${hex2(config.level)}';
}

String _dvCodecString(String fourcc, int profile, int level) =>
    '$fourcc.${profile.toString().padLeft(2, '0')}.${level.toString().padLeft(2, '0')}';

String? _withCompatibilityBrand(String? codec, String? brand) {
  if (codec == null) return null;
  if (brand == null) return codec;
  return '$codec/$brand';
}
