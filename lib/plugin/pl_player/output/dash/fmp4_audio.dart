part of 'fmp4.dart';

// A single STREAMINFO block covers the lossless DASH tracks we accept.
// The 16.16 field cannot represent rates above 65535 Hz. FFmpeg halves
// such rates until they fit. The authoritative rate remains in dfLa.
int _parseFlac(
  _ByteReader reader,
  _Box box,
  int entryRate,
  int channels,
  int depth,
) {
  final p = box.payloadStart;
  if (box.payloadSize != 42 ||
      reader.u32(p, box.end) != 0 ||
      reader.u32(p + 4, box.end) != 0x80000022) {
    throw const Fmp4Exception('FLAC 需要唯一、完整的 STREAMINFO 元数据块');
  }
  final minBlock = reader.u16(p + 8, box.end);
  final maxBlock = reader.u16(p + 10, box.end);
  final minFrame = reader.u32(p + 12, box.end) >> 8;
  final maxFrame = reader.u32(p + 15, box.end) >> 8;
  if (minBlock < 16 ||
      minBlock > maxBlock ||
      (maxFrame != 0 && minFrame > maxFrame)) {
    throw const Fmp4Exception('FLAC 块或帧长度无效');
  }
  final params = reader.u32(p + 18, box.end);
  final rate = params >> 12;
  final bits = ((params >> 4) & 31) + 1;
  var reducedRate = rate;
  while (reducedRate > 65535) {
    reducedRate >>= 1;
  }
  if (rate == 0 ||
      rate > 655350 ||
      (entryRate != reducedRate && !(rate > 65535 && entryRate == 0)) ||
      channels != ((params >> 9) & 7) + 1 ||
      depth != bits ||
      bits < 4) {
    throw const Fmp4Exception('FLAC 采样率、声道或位深与 STREAMINFO 不符');
  }
  return rate;
}

typedef _Ec3Config = ({int channels, int layout, int bsid, int? joc});

const _ec3Rates = [48000, 44100, 32000];

_Ec3Config _parseEc3(
  _ByteReader reader,
  _Box box,
  int entryRate,
  int entryChannels,
  int depth,
) {
  // Only one independent substream, no dependent channel map. The optional
  // two-byte extension carries the JOC complexity used by HLS CHANNELS.
  final p = box.payloadStart;
  if (box.payloadSize != 5 && box.payloadSize != 7) {
    throw const Fmp4Exception('不支持的 E-AC-3 子流或扩展配置');
  }
  final header = reader.u16(p, box.end);
  final flags = reader.u8(p + 2, box.end);
  final rateIndex = flags >> 6;
  final bsid = (flags >> 1) & 31;
  final mode = reader.u8(p + 3, box.end);
  final layout = mode & 15;
  final channels = const [2, 1, 2, 3, 3, 4, 4, 5][layout >> 1] + (layout & 1);
  if (header >> 3 == 0 ||
      header & 7 != 0 ||
      rateIndex >= _ec3Rates.length ||
      _ec3Rates[rateIndex] != entryRate ||
      bsid < 11 ||
      bsid > 16 ||
      flags & 1 != 0 ||
      reader.u8(p + 4, box.end) != 0 ||
      depth != 16 ||
      (entryChannels != 2 && entryChannels != channels)) {
    throw const Fmp4Exception('E-AC-3 独立子流配置无效或与样本条目不符');
  }
  int? joc;
  if (box.payloadSize == 7) {
    joc = reader.u8(p + 6, box.end);
    if (reader.u8(p + 5, box.end) != 1 || joc == 0) {
      throw const Fmp4Exception('E-AC-3 JOC 配置无效');
    }
  }
  return (channels: channels, layout: layout, bsid: bsid, joc: joc);
}

void _validateEc3Frame(Fmp4Track track, Uint8List bytes, int size) {
  final config = track._ec3!;
  if (bytes.length < 6 ||
      bytes[0] != 0x0b ||
      bytes[1] != 0x77 ||
      bytes[2] & 0xf8 != 0 ||
      (((bytes[2] & 7) << 8) + bytes[3] + 1) * 2 != size ||
      bytes[4] >> 6 != _ec3Rates.indexOf(track.sampleRate!) ||
      bytes[4] & 0x30 != 0x30 ||
      bytes[4] & 15 != config.layout ||
      bytes[5] >> 3 != config.bsid) {
    throw const Fmp4Exception('E-AC-3 首帧与独立子流配置不符');
  }
}

void _validateFlacFrame(Fmp4Track track, Uint8List bytes) {
  if (bytes.length < 8 ||
      bytes[0] != 0xff ||
      bytes[1] & 0xfe != 0xf8 ||
      bytes[2] >> 4 == 0 ||
      bytes[3] & 1 != 0) {
    throw const Fmp4Exception('FLAC 首帧头无效');
  }
  final layout = bytes[3] >> 4;
  final depth = const [0, 8, 12, -1, 16, 20, 24, 32][(bytes[3] >> 1) & 7];
  final rate = const [
    0,
    88200,
    176400,
    192000,
    8000,
    16000,
    22050,
    24000,
    32000,
    44100,
    48000,
    96000,
    -1,
    -1,
    -1,
    -1,
  ][bytes[2] & 15];
  if (layout > 10 ||
      (layout < 8 ? layout + 1 : 2) != track.channelCount ||
      (depth != 0 && depth != track.bitDepth) ||
      (rate != 0 && rate != track.sampleRate)) {
    throw const Fmp4Exception('FLAC 首帧与 STREAMINFO 不符或使用不支持的采样率');
  }
}
