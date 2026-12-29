import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';

final RegExp _unsafeAttributeText = RegExp(r'["\r\n,\s]');
final RegExp _dolbyCodecPattern = RegExp(
  r'^(dvh1|dvhe)\.(\d{2})\.(\d{2})$',
);

/// 根据双轨 fMP4 索引生成点播 HLS 清单。
///
/// 返回 `master.m3u8`、`video.m3u8`、`audio.m3u8` 三个键。清单只引用
/// `video-init.mp4`、`audio-init.mp4` 和 `video-0.m4s`、`audio-0.m4s`
/// 这类相对路径；每个资源由本地服务映射到原文件的真实闭区间，清单不再
/// 附加字节范围。时间轴无法对齐或声明冲突时抛出 [FormatException]，
/// 不修改样本。
///
/// [audioFrameDurationTicks] 由集成方从已验证的 trun/tfhd/trex 实际音频
/// 样本时长取得，单位为音频轨的时间基。传入时允许起点有一帧误差，否则
/// 要求起点精确对齐。AAC 末尾允许最多 100 ms 的填充差异。
/// 首段已确认且 DTS 有效时，有界的 B 帧重排偏移会按
/// 解码时间轴起止校验，原始 PTS 与样本数据保持不变。
///
/// [audioOnly] 仅让主清单指向音频，保留本地服务所需的双轨资源。
Map<String, String> buildHlsManifests({
  required Fmp4Track video,
  required Fmp4Track audio,
  required int videoBandwidth,
  required int audioBandwidth,
  double? frameRate,
  int? audioFrameDurationTicks,
  bool audioOnly = false,
}) {
  if (videoBandwidth <= 0) {
    throw const FormatException('视频带宽必须大于 0');
  }
  if (audioBandwidth <= 0) {
    throw const FormatException('音频带宽必须大于 0');
  }
  if (frameRate != null && (!frameRate.isFinite || frameRate <= 0)) {
    throw const FormatException('帧率必须是正的有限数值');
  }

  if (!video.isVideo || audio.isVideo) {
    throw const FormatException('音视频轨道类型不匹配');
  }
  final width = video.width;
  final height = video.height;
  if (width != null || height != null) {
    if (width == null || height == null || width <= 0 || height <= 0) {
      throw const FormatException('视频分辨率声明不完整或无效');
    }
  }

  final videoDeclaration = _readVideoDeclaration(video);
  final audioCodec = _readAudioCodec(audio);
  _validateTrack(video, '视频');
  _validateTrack(audio, '音频');
  _validateAlignment(video, audio, audioFrameDurationTicks);

  final allIndependent =
      video.segments.every((segment) => segment.independent) &&
      audio.segments.every((segment) => segment.independent);
  var targetDuration = _targetDuration(video);
  final audioTargetDuration = _targetDuration(audio);
  if (audioTargetDuration > targetDuration) {
    targetDuration = audioTargetDuration;
  }

  var masterVersion = 7;
  if (videoDeclaration.videoRange != null) {
    masterVersion = 8;
  }
  if (videoDeclaration.supplementalCodec != null) {
    masterVersion = 10;
  }

  final audioPeak = _peakBandwidth(audio, audioBandwidth);
  final totalBandwidth = _peakBandwidth(video, videoBandwidth) + audioPeak;
  final channels = switch (audio.sampleEntry) {
    'ec-3' when audio.jocComplexity != null => '${audio.jocComplexity}/JOC',
    'ec-3' || 'fLaC' => '${audio.channelCount}',
    _ => null,
  };
  final channelAttribute = channels == null ? '' : 'CHANNELS="$channels",';
  final streamAttributes = <String>[
    'BANDWIDTH=$totalBandwidth',
    if (width != null && height != null) 'RESOLUTION=${width}x$height',
    if (frameRate != null) 'FRAME-RATE=${frameRate.toStringAsFixed(3)}',
    'CODECS="${videoDeclaration.codec},$audioCodec"',
    if (videoDeclaration.supplementalCodec != null)
      'SUPPLEMENTAL-CODECS="${videoDeclaration.supplementalCodec}"',
    if (videoDeclaration.videoRange != null)
      'VIDEO-RANGE=${videoDeclaration.videoRange}',
    'AUDIO="audio"',
  ];
  final master = audioOnly
      ? <String>[
          '#EXTM3U',
          '#EXT-X-VERSION:7',
          '#EXT-X-STREAM-INF:BANDWIDTH=$audioPeak,CODECS="$audioCodec"',
          'audio.m3u8',
        ].join('\n')
      : <String>[
          '#EXTM3U',
          '#EXT-X-VERSION:$masterVersion',
          if (allIndependent) '#EXT-X-INDEPENDENT-SEGMENTS',
          '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="audio",LANGUAGE="und",DEFAULT=YES,AUTOSELECT=YES,${channelAttribute}URI="audio.m3u8"',
          '#EXT-X-STREAM-INF:${streamAttributes.join(',')}',
          'video.m3u8',
        ].join('\n');

  return {
    'master.m3u8': '$master\n',
    'video.m3u8': _buildMediaPlaylist(video, 'video', targetDuration),
    'audio.m3u8': _buildMediaPlaylist(audio, 'audio', targetDuration),
  };
}

({String codec, String? supplementalCodec, String? videoRange})
_readVideoDeclaration(Fmp4Track video) {
  final codec = _cleanCodec(video.codec, '视频编码');
  final sampleEntry = video.sampleEntry;
  final fourcc = _codecFourcc(codec);
  final supplemental = video.supplementalCodec == null
      ? null
      : _cleanSupplemental(video.supplementalCodec!);
  final range = video.videoRange == null
      ? null
      : _normalizeVideoRange(video.videoRange!);
  final profile = video.dolbyProfile;
  final compatibility = video.compatibilityId;
  final nativeDolbyEntry = sampleEntry == 'dvh1' || sampleEntry == 'dvhe';
  final baseDolbyEntry = sampleEntry == 'hvc1' || sampleEntry == 'hev1';
  final isDolbyCodec = const {'dvh1', 'dvhe', 'dav1'}.contains(fourcc);
  if ((nativeDolbyEntry || baseDolbyEntry) && fourcc != sampleEntry) {
    throw const FormatException('视频编码声明与样本条目不一致');
  }
  if (!nativeDolbyEntry && !baseDolbyEntry && isDolbyCodec) {
    throw const FormatException('视频编码声明与样本条目不一致');
  }
  final hasDolby =
      profile != null ||
      compatibility != null ||
      supplemental != null ||
      nativeDolbyEntry;

  if (!hasDolby) {
    if (isDolbyCodec) {
      throw const FormatException('视频编码声明了杜比视界，但缺少杜比配置');
    }
    return (codec: codec, supplementalCodec: null, videoRange: range);
  }

  if (!nativeDolbyEntry && !baseDolbyEntry) {
    throw const FormatException('杜比视界样本条目类型无效');
  }
  if (profile == null) {
    throw const FormatException('杜比视界声明缺少 Profile');
  }
  final level = video.dolbyLevel;
  if (level == null || level <= 0) {
    throw const FormatException('杜比视界声明缺少有效 Level');
  }
  final effectiveCompatibility = _resolveCompatibility(profile, compatibility);
  final requiredRange = effectiveCompatibility == 4 ? 'HLG' : 'PQ';
  if (range != requiredRange) {
    throw const FormatException('视频动态范围声明与杜比视界兼容层冲突');
  }

  if (nativeDolbyEntry) {
    if (!isDolbyCodec) {
      throw const FormatException('原生杜比视界条目必须声明杜比视界编码');
    }
    if (supplemental != null) {
      throw const FormatException('原生杜比视界条目不应声明补充编码');
    }
    final parsed = _parseDolbyCodec(codec);
    if (parsed.fourcc != sampleEntry) {
      throw const FormatException('视频编码声明与样本条目不一致');
    }
    if (parsed.profile != profile) {
      throw const FormatException('视频编码中的杜比视界 Profile 与配置冲突');
    }
    if (parsed.level != level) {
      throw const FormatException('视频编码中的杜比视界 Level 与配置冲突');
    }
    return (codec: codec, supplementalCodec: null, videoRange: requiredRange);
  }

  if (profile != 8) {
    throw const FormatException('杜比视界 Profile 5 必须使用原生杜比视界条目');
  }
  if (supplemental == null) {
    throw const FormatException('杜比视界兼容层缺少补充编码声明');
  }
  final expectedDvFourcc = sampleEntry == 'hvc1' ? 'dvh1' : 'dvhe';
  final normalizedSupplemental = _normalizeSupplemental(
    supplemental,
    profile: profile,
    compatibility: effectiveCompatibility,
    level: level,
    expectedFourcc: expectedDvFourcc,
  );
  return (
    codec: codec,
    supplementalCodec: normalizedSupplemental,
    videoRange: requiredRange,
  );
}

int _resolveCompatibility(int profile, int? compatibility) {
  switch (profile) {
    case 5:
      if (compatibility != 0) {
        throw const FormatException('杜比视界 Profile 5 必须显式声明兼容标识 0');
      }
      return 0;
    case 8:
      if (compatibility == 1) {
        return 1;
      }
      if (compatibility == 4) {
        return 4;
      }
      throw const FormatException('杜比视界 Profile 8 的兼容标识未验证或无效');
    default:
      throw FormatException('不支持的杜比视界 Profile $profile');
  }
}

({String fourcc, int profile, int level}) _parseDolbyCodec(String codec) {
  final match = _dolbyCodecPattern.firstMatch(codec);
  if (match == null) {
    throw const FormatException('杜比视界编码声明缺少明确的 Profile 或 Level');
  }
  final profile = int.parse(match.group(2)!);
  final level = int.parse(match.group(3)!);
  if (profile <= 0 || level <= 0) {
    throw const FormatException('杜比视界编码声明的 Profile 或 Level 无效');
  }
  return (fourcc: match.group(1)!, profile: profile, level: level);
}

String _normalizeSupplemental(
  String text, {
  required int profile,
  required int compatibility,
  required int level,
  required String expectedFourcc,
}) {
  final parts = text.split('/');
  final codecPart = parts.first;
  if (codecPart.isEmpty) {
    throw const FormatException('杜比补充编码声明缺失');
  }
  final parsed = _parseDolbyCodec(codecPart);
  if (parsed.fourcc != expectedFourcc) {
    throw const FormatException('杜比补充编码类型与基础层不匹配');
  }
  if (parsed.profile != profile) {
    throw const FormatException('杜比补充编码中的 Profile 与配置冲突');
  }
  if (parsed.level != level) {
    throw const FormatException('杜比补充编码中的 Level 与配置冲突');
  }
  final brands = parts.skip(1).toList();
  if (brands.any((brand) => brand.isEmpty)) {
    throw const FormatException('杜比补充编码的兼容品牌格式无效');
  }
  final allowedBrands = compatibility == 1
      ? const {'db1p'}
      : const {'db4h', 'db4g'};
  if (brands.isEmpty) {
    final defaultBrand = compatibility == 1 ? 'db1p' : 'db4h';
    return '$codecPart/$defaultBrand';
  }
  if (brands.any((brand) => !allowedBrands.contains(brand))) {
    throw const FormatException('杜比补充编码的兼容品牌与兼容层冲突');
  }
  return '$codecPart/${brands.join('/')}';
}

String _readAudioCodec(Fmp4Track audio) {
  if (audio.supplementalCodec != null ||
      audio.dolbyProfile != null ||
      audio.compatibilityId != null) {
    throw const FormatException('音轨不应声明杜比视界参数');
  }
  return _cleanCodec(audio.codec, '音频编码');
}

String _cleanCodec(String value, String label) {
  final codec = value.trim();
  if (codec.isEmpty) {
    throw FormatException('$label 声明缺失');
  }
  if (_unsafeAttributeText.hasMatch(codec)) {
    throw FormatException('$label 声明格式无效');
  }
  return codec;
}

String _cleanSupplemental(String value) {
  final supplemental = value.trim();
  if (supplemental.isEmpty) {
    throw const FormatException('杜比补充编码声明缺失');
  }
  if (_unsafeAttributeText.hasMatch(supplemental)) {
    throw const FormatException('杜比补充编码声明格式无效');
  }
  return supplemental;
}

String _normalizeVideoRange(String value) {
  final range = value.trim().toUpperCase();
  if (range != 'SDR' && range != 'HLG' && range != 'PQ') {
    throw const FormatException('视频动态范围声明无效');
  }
  return range;
}

String _codecFourcc(String codec) {
  final lower = codec.toLowerCase();
  final dot = lower.indexOf('.');
  return dot < 0 ? lower : lower.substring(0, dot);
}

void _validateTrack(Fmp4Track track, String label) {
  if (track.timescale <= 0) {
    throw FormatException('$label 时间基必须大于 0');
  }
  final segments = track.segments;
  if (segments.isEmpty) {
    throw FormatException('$label 没有可播放分片');
  }
  for (var i = 0; i < segments.length; i++) {
    final segment = segments[i];
    if (segment.start < 0 || segment.end < segment.start) {
      throw FormatException('$label 第 ${i + 1} 个分片字节范围无效');
    }
    if (segment.pts < 0) {
      throw FormatException('$label 第 ${i + 1} 个分片起始时间为负');
    }
    if (segment.duration <= 0) {
      throw FormatException('$label 第 ${i + 1} 个分片时长必须大于 0');
    }
    if (i > 0) {
      final previous = segments[i - 1];
      if (segment.pts != previous.pts + previous.duration) {
        throw FormatException('$label 第 ${i + 1} 个分片时间轴不连续');
      }
    }
  }
}

void _validateAlignment(
  Fmp4Track video,
  Fmp4Track audio,
  int? audioFrameDurationTicks,
) {
  final videoTimescale = BigInt.from(video.timescale);
  final audioTimescale = BigInt.from(audio.timescale);
  if (audioFrameDurationTicks != null &&
      (audioFrameDurationTicks <= 0 ||
          audioFrameDurationTicks > audio.timescale)) {
    throw const FormatException('音频单帧时长容差无效');
  }
  final frameTicks = audioFrameDurationTicks == null
      ? null
      : BigInt.from(audioFrameDurationTicks);

  bool aligned(int videoTicks, int audioTicks, {bool end = false}) {
    final difference =
        (BigInt.from(videoTicks) * audioTimescale -
                BigInt.from(audioTicks) * videoTimescale)
            .abs();
    if (end && audio.sampleEntry == 'mp4a') {
      return difference * BigInt.from(10) <= audioTimescale * videoTimescale;
    }
    if (frameTicks == null) {
      return difference == BigInt.zero;
    }
    // 两端时间差换算为音频时间基后，不得超过一个音频帧。
    return difference <= frameTicks * videoTimescale;
  }

  final videoFirst = video.segments.first;
  final audioFirst = audio.segments.first;
  final videoLast = video.segments.last;
  final audioLast = audio.segments.last;
  final reorderOffset = _videoReorderOffset(videoFirst);
  if (reorderOffset != null) {
    if (reorderOffset < 0) {
      throw const FormatException('视频首段解码时间晚于展示时间');
    }
    if (reorderOffset > 0) {
      final maxOffset = _maxVideoReorderOffset(video, videoFirst);
      if (maxOffset == null ||
          reorderOffset >= videoFirst.duration ||
          BigInt.from(reorderOffset) > BigInt.from(maxOffset)) {
        throw const FormatException('视频首段重排偏移超出合理范围');
      }
      for (var i = 1; i < video.segments.length; i++) {
        final segment = video.segments[i];
        final dts = segment.dts;
        if (dts != null && segment.pts - dts != reorderOffset) {
          throw const FormatException('视频后续分片重排偏移不一致');
        }
      }
      // 只参与对齐判断，不修改分片和初始化段中的原始 PTS/DTS。
      final videoDecodeStart = videoFirst.dts!;
      final lastDts = videoLast.dts;
      final videoDecodeEnd = lastDts != null
          ? lastDts + videoLast.duration
          : videoLast.pts + videoLast.duration - reorderOffset;
      if (!aligned(videoDecodeStart, audioFirst.pts)) {
        throw const FormatException('视频与音频解码起始时间不一致');
      }
      if (!aligned(
        videoDecodeEnd,
        audioLast.pts + audioLast.duration,
        end: true,
      )) {
        throw const FormatException('视频与音频解码结尾时间差超过容差');
      }
      return;
    }
  }
  if (!aligned(videoFirst.pts, audioFirst.pts)) {
    throw const FormatException('视频与音频起始时间不一致');
  }
  if (!aligned(
    videoLast.pts + videoLast.duration,
    audioLast.pts + audioLast.duration,
    end: true,
  )) {
    throw const FormatException('视频与音频结尾时间差超过容差');
  }
}

int? _videoReorderOffset(Fmp4Segment first) {
  final dts = first.dts;
  if (!first.confirmed || dts == null) {
    return null;
  }
  return first.pts - dts;
}

int? _maxVideoReorderOffset(Fmp4Track track, Fmp4Segment first) {
  int? frameTicks;
  final sampleDuration = first.sampleDuration;
  if (sampleDuration != null && sampleDuration > 0) {
    frameTicks = sampleDuration;
  } else {
    final sampleCount = first.sampleCount;
    if (sampleCount != null && sampleCount > 0) {
      // Avoid truncating each of the four frames. Fractional frame rates
      // encoded with millisecond timestamps can round either way.
      return first.duration * 4 ~/ sampleCount + track.timescale ~/ 1000;
    }
    if (track.defaultSampleDuration > 0) {
      frameTicks = track.defaultSampleDuration;
    }
  }
  if (frameTicks == null) {
    return null;
  }
  return (BigInt.from(frameTicks) * BigInt.from(4)).toInt();
}

BigInt _peakBandwidth(Fmp4Track track, int declaredBandwidth) {
  var peak = BigInt.from(declaredBandwidth);
  final timescale = BigInt.from(track.timescale);
  final bitsPerByte = BigInt.from(8);
  for (final segment in track.segments) {
    final bytes =
        BigInt.from(segment.end) - BigInt.from(segment.start) + BigInt.one;
    final duration = BigInt.from(segment.duration);
    final upperBound =
        (bytes * bitsPerByte * timescale + duration - BigInt.one) ~/ duration;
    if (upperBound > peak) {
      peak = upperBound;
    }
  }
  return peak;
}

String _buildMediaPlaylist(
  Fmp4Track track,
  String prefix,
  int targetDuration,
) {
  final lines = <String>[
    '#EXTM3U',
    '#EXT-X-VERSION:7',
    '#EXT-X-TARGETDURATION:$targetDuration',
    '#EXT-X-MEDIA-SEQUENCE:0',
    '#EXT-X-PLAYLIST-TYPE:VOD',
    '#EXT-X-MAP:URI="$prefix-init.mp4"',
  ];
  for (var i = 0; i < track.segments.length; i++) {
    final segment = track.segments[i];
    lines
      ..add(
        '#EXTINF:${_formatDuration(segment.duration, track.timescale)},',
      )
      ..add('$prefix-$i.m4s');
  }
  lines.add('#EXT-X-ENDLIST');
  return '${lines.join('\n')}\n';
}

int _targetDuration(Fmp4Track track) {
  var target = 1;
  for (final segment in track.segments) {
    final seconds = (segment.duration + track.timescale - 1) ~/ track.timescale;
    if (seconds > target) {
      target = seconds;
    }
  }
  return target;
}

String _formatDuration(int ticks, int timescale) {
  const scale = 1000000;
  final bigScale = BigInt.from(scale);
  final bigTimescale = BigInt.from(timescale);
  final micros =
      (BigInt.from(ticks) * bigScale + bigTimescale ~/ BigInt.from(2)) ~/
      bigTimescale;
  if (micros <= BigInt.zero) {
    throw const FormatException('分片时长过短，无法写入清单');
  }
  final whole = micros ~/ bigScale;
  final fraction = micros % bigScale;
  return '$whole.${fraction.toString().padLeft(6, '0')}';
}
