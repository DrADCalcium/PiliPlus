import 'dart:typed_data';

import 'package:PiliPlus/plugin/pl_player/hdr/avc_color.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/hevc_color.dart';

part 'fmp4_av1.dart';
part 'fmp4_audio.dart';
part 'fmp4_binary.dart';
part 'fmp4_init.dart';
part 'fmp4_segment.dart';

/// 单个 fMP4 分片在原始资源中的绝对闭区间，以及本轨时间轴信息。
final class Fmp4Segment {
  const Fmp4Segment({
    required this.start,
    required this.end,
    required this.pts,
    required this.duration,
    required this.independent,
    this.dts,
    this.sequenceNumber,
    this.sampleCount,
    this.sampleDuration,
    this.confirmed = false,
  });

  /// 分片首字节的绝对偏移（闭区间）。
  final int start;

  /// 分片末字节的绝对偏移（闭区间）。
  final int end;

  /// 分片最早展示时间，单位为所属轨道的时间基。
  final int pts;

  /// 分片时长，单位为所属轨道的时间基。
  final int duration;

  /// 分片首帧是否为可独立解码的关键帧。
  final bool independent;

  /// 实际解析得到的解码起始时间；未逐段确认前为 null。
  final int? dts;

  /// 实际解析得到的 moof 序号；未逐段确认前为 null。
  final int? sequenceNumber;

  /// 实际解析得到的样本数量；未逐段确认前为 null。
  final int? sampleCount;

  /// 实际样本时长一致时的单帧时长（本轨刻度）；不一致或未确认时为 null。
  final int? sampleDuration;

  /// 是否已经读取真实 moof/mdat 头部确认，而不是只来自 sidx。
  final bool confirmed;

  /// 分片字节长度。
  int get length => end - start + 1;
}

/// 初始化段解析结果以及绝对闭区间分片列表。
final class Fmp4Track {
  Fmp4Track._({
    required this.initBytes,
    required this.timescale,
    required this.segments,
    required this.codec,
    required this.supplementalCodec,
    required this.videoRange,
    required this.dolbyProfile,
    required this.compatibilityId,
    required this.width,
    required this.height,
    required this.trackId,
    required this.isVideo,
    required this.handler,
    required this.sampleEntry,
    required this.initNormalizations,
    required this.sidxEarliestPresentationTime,
    required this.editMediaTime,
    required this.supplementalCodecAttribute,
    this.dolbyLevel,
    this.rpuPresentFlag,
    this.elPresentFlag,
    this.blPresentFlag,
    this.colorPrimaries,
    this.transferCharacteristics,
    this.matrixCoefficients,
    this.fullRange,
    this.bitDepth,
    this.sampleRate,
    this.channelCount,
    this.audioObjectType,
    this._av1,
    this._ec3,
    this.dolbyCompatibilityBrand,
    required this.defaultSampleDuration,
    required this.defaultSampleSize,
    required this.defaultSampleFlags,
    required this.lengthSize,
  });

  /// 已做安全规范化的初始化段字节，可直接放入 HLS 的初始化分片。
  final Uint8List initBytes;

  /// 轨道时间基。
  final int timescale;

  /// 分片列表。首项已经预检确认，其余项在交付前必须逐段确认；
  /// 各项的 [Fmp4Segment.pts] 都已换算到展示时间轴。
  final List<Fmp4Segment> segments;

  /// 供 HLS `CODECS` 使用的主编码字符串。
  final String codec;

  /// 供 HLS `SUPPLEMENTAL-CODECS` 使用的补充编码字符串。
  final String? supplementalCodec;

  /// HLS 动态范围：`SDR`、`PQ`、`HLG`，无法确认时为 null。
  final String? videoRange;

  /// 杜比视界 Profile，非杜比视界时为 null。
  final int? dolbyProfile;

  /// 杜比视界基础层兼容标识，非杜比视界时为 null。
  final int? compatibilityId;

  /// 视频宽度，非视频轨道时为 null。
  final int? width;

  /// 视频高度，非视频轨道时为 null。
  final int? height;

  /// 初始化段中的轨道编号。
  final int trackId;

  /// 是否为视频轨道。
  final bool isVideo;

  /// 轨道处理器类型。
  final String handler;

  /// 原始样本条目四字符码，例如 `dvh1`、`hvc1` 或 `mp4a`。
  final String sampleEntry;

  /// 规范化时执行过的安全调整说明。
  final List<String> initNormalizations;

  /// 分片索引中的最早展示时间。
  final int sidxEarliestPresentationTime;

  /// Media time removed by the single unit-rate edit, in track ticks.
  final int? editMediaTime;
  int get presentationStart => segments.first.pts - (editMediaTime ?? 0);

  /// 补充编码字符串附带兼容品牌后的完整属性值，便于直接写入清单。
  final String? supplementalCodecAttribute;

  /// 杜比视界 Level。
  final int? dolbyLevel;

  /// 杜比视界配置中的 RPU 标记。
  final bool? rpuPresentFlag;

  /// 杜比视界配置中的增强层标记。
  final bool? elPresentFlag;

  /// 杜比视界配置中的基础层标记。
  final bool? blPresentFlag;

  /// 容器声明的色彩原色。
  final int? colorPrimaries;

  /// 容器声明的传递函数。
  final int? transferCharacteristics;

  /// 容器声明的矩阵系数。
  final int? matrixCoefficients;

  /// `colr` 中的全范围标记，未知时为 null。
  final bool? fullRange;

  /// 视频位深或音频样本宽度。FLAC 取自 STREAMINFO，E-AC-3 无 PCM 位深。
  final int? bitDepth;

  /// 音频采样率，非音频轨道时为 null。
  final int? sampleRate;

  /// 音频声道数，非音频轨道时为 null。
  final int? channelCount;

  final _Av1Config? _av1;
  final _Ec3Config? _ec3;

  /// E-AC-3 JOC 的 complexity_index_type_a，不等于基础声道数。
  int? get jocComplexity => _ec3?.joc;

  /// MPEG-4 音频对象类型，例如 AAC-LC 为 2。FLAC、E-AC-3 为 null。
  final int? audioObjectType;

  /// 杜比视界兼容品牌，例如 `db1p` 或 `db4h`。
  final String? dolbyCompatibilityBrand;

  /// 初始化段声明的默认样本时长，单位为本轨时间基。
  final int defaultSampleDuration;

  /// 初始化段声明的默认样本字节数。
  final int defaultSampleSize;

  /// 初始化段声明的默认样本标志。
  final int defaultSampleFlags;

  /// AVC/HEVC 的 NAL 长度字段字节数。AV1、FLAC、E-AC-3 不使用此字段。
  final int lengthSize;

  /// 音频轨首分片确认后的统一单帧时长；未确认或样本时长不一致时为 null。
  int? get audioFrameDurationTicks {
    if (isVideo || segments.isEmpty) return null;
    final first = segments.first;
    if (!first.confirmed) return null;
    final value = first.sampleDuration;
    return value != null && value > 0 ? value : null;
  }

  /// 逐段确认分片，返回已确认的新分片对象。必须在交付该分片前调用。
  Future<Fmp4Segment> validateSegment(
    Fmp4Segment segment, {
    required Future<Uint8List> Function(int start, int end) read,
    required bool Function() cancelled,
  }) => validateFmp4Segment(this, segment, read: read, cancelled: cancelled);

  /// 将时间基刻度换算为微秒，供时间轴对齐和清单时长计算使用。
  int ticksToMicros(int ticks) {
    if (ticks < 0 || timescale <= 0) {
      throw const Fmp4Exception('时间轴数据无效');
    }
    if (ticks > _maxInt64 ~/ 1000000) {
      throw const Fmp4Exception('时间轴数值超出支持范围');
    }
    return (ticks * 1000000 + timescale ~/ 2) ~/ timescale;
  }

  Fmp4Track _withSegments(
    List<Fmp4Segment> newSegments,
    _ColorInfo? av1Color,
  ) => Fmp4Track._(
    av1: _av1,
    ec3: _ec3,
    initBytes: initBytes,
    timescale: timescale,
    segments: newSegments,
    codec: av1Color == null ? codec : _av1!.codec(av1Color),
    supplementalCodec: supplementalCodec,
    videoRange: av1Color == null ? videoRange : 'SDR',
    dolbyProfile: dolbyProfile,
    compatibilityId: compatibilityId,
    width: width,
    height: height,
    trackId: trackId,
    isVideo: isVideo,
    handler: handler,
    sampleEntry: sampleEntry,
    initNormalizations: initNormalizations,
    sidxEarliestPresentationTime: sidxEarliestPresentationTime,
    editMediaTime: editMediaTime,
    supplementalCodecAttribute: supplementalCodecAttribute,
    dolbyLevel: dolbyLevel,
    rpuPresentFlag: rpuPresentFlag,
    elPresentFlag: elPresentFlag,
    blPresentFlag: blPresentFlag,
    colorPrimaries: av1Color?.primaries ?? colorPrimaries,
    transferCharacteristics: av1Color?.transfer ?? transferCharacteristics,
    matrixCoefficients: av1Color?.matrix ?? matrixCoefficients,
    fullRange: av1Color?.fullRange ?? fullRange,
    bitDepth: bitDepth,
    sampleRate: sampleRate,
    channelCount: channelCount,
    audioObjectType: audioObjectType,
    dolbyCompatibilityBrand: dolbyCompatibilityBrand,
    defaultSampleDuration: defaultSampleDuration,
    defaultSampleSize: defaultSampleSize,
    defaultSampleFlags: defaultSampleFlags,
    lengthSize: lengthSize,
  );
}

/// 音视频双轨起始时间和总时长的对齐结果。
final class Fmp4Alignment {
  const Fmp4Alignment({
    required this.aligned,
    required this.startOffsetMicros,
    required this.durationDifferenceMicros,
    required this.videoStartMicros,
    required this.audioStartMicros,
    required this.videoDurationMicros,
    required this.audioDurationMicros,
    required this.reason,
  });

  /// 是否在给定容差内对齐。
  final bool aligned;

  /// 音频起始时间减去视频起始时间，单位微秒。
  final int startOffsetMicros;

  /// 音频总时长减去视频总时长，单位微秒。
  final int durationDifferenceMicros;

  final int videoStartMicros;
  final int audioStartMicros;
  final int videoDurationMicros;
  final int audioDurationMicros;

  /// 平实中文说明。
  final String reason;
}

/// 解析初始化段和分片索引，并预检首个分片。
///
/// [initialization] 和 [indexRange] 都是 `起始-结束` 形式的绝对闭区间。
/// [read] 接收绝对闭区间偏移并返回对应字节；[cancelled] 返回 true 时抛出
/// [Fmp4CancelledException]。初始化段只做可证明安全的规范化，原始 mdat 从不修改。
Future<Fmp4Track> inspectFmp4({
  required bool video,
  required String initialization,
  required String indexRange,
  required Future<Uint8List> Function(int start, int end) read,
  required bool Function() cancelled,
}) async {
  var stage = '初始化段';
  try {
    _checkCancelled(cancelled);
    final initBounds = _parseRange(
      initialization,
      maxBytes: _maxInitBytes,
      label: '初始化段范围',
    );
    _checkCancelled(cancelled);
    stage = '分片索引';
    final indexBounds = _parseRange(
      indexRange,
      maxBytes: _maxIndexBytes,
      label: '分片索引范围',
    );
    stage = '初始化段';
    final initData = await _readRange(
      read,
      initBounds.start,
      initBounds.end,
      '初始化段',
      cancelled,
    );
    final init = _parseInit(initData, video: video, cancelled: cancelled);
    stage = '分片索引';
    _checkCancelled(cancelled);
    final indexData = await _readRange(
      read,
      indexBounds.start,
      indexBounds.end,
      '分片索引',
      cancelled,
    );
    final sidx = _parseIndex(
      indexData,
      indexBounds.start,
      trackId: init.trackId,
      timescale: init.timescale,
      cancelled: cancelled,
    );
    final provisional = sidx.segments;
    if (provisional.isEmpty) {
      throw const Fmp4Exception('分片索引为空');
    }
    final track = init.toTrack(
      List<Fmp4Segment>.unmodifiable(provisional),
      sidx.earliestPresentationTime,
    );
    stage = '首段';
    final (first, av1Color) = await _validateSegmentData(
      track,
      0,
      read: read,
      cancelled: cancelled,
    );
    if (init.editMediaTime != null &&
        init.editMediaTime != first.pts - first.dts!) {
      throw const Fmp4Exception('编辑列表与首段重排偏移不匹配');
    }
    final shift = first.pts - track.segments.first.pts;
    final confirmedSegments = <Fmp4Segment>[
      first,
      for (final segment in track.segments.skip(1))
        _shiftSegmentPts(segment, shift),
    ];
    _checkCancelled(cancelled);
    return track._withSegments(
      List<Fmp4Segment>.unmodifiable(confirmedSegments),
      av1Color,
    );
  } on Fmp4Exception catch (error) {
    throw Fmp4Exception('${video ? '视频' : '音频'}轨 · $stage · ${error.message}');
  }
}

/// 逐段校验一个尚未交付的分片，必须读取真实 moof/mdat 头部确认。
///
/// 校验内容包括轨道号、时间基、tfhd/tfdt/trun、样本偏移与长度、首帧关键帧、
/// 实际 PTS/DTS 和总时长，并要求与初始化段及 sidx 记录一致。返回的新分片
/// [Fmp4Segment.confirmed] 为 true。
Future<Fmp4Segment> validateFmp4Segment(
  Fmp4Track track,
  Fmp4Segment segment, {
  required Future<Uint8List> Function(int start, int end) read,
  required bool Function() cancelled,
}) async {
  _checkCancelled(cancelled);
  final index = _findSegmentIndex(track, segment);
  if (index < 0) {
    throw const Fmp4Exception('分片范围与轨道索引不匹配');
  }
  final (result, _) = await _validateSegmentData(
    track,
    index,
    read: read,
    cancelled: cancelled,
  );
  _checkCancelled(cancelled);
  return result;
}

/// 比较音视频双轨起始时间和总时长，检查是否在容差内对齐。
Fmp4Alignment checkFmp4Alignment(
  Fmp4Track video,
  Fmp4Track audio, {
  Duration tolerance = const Duration(milliseconds: 100),
}) {
  if (!video.isVideo || audio.isVideo) {
    throw const Fmp4Exception('轨道类型与对齐检查不匹配');
  }
  if (video.segments.isEmpty || audio.segments.isEmpty) {
    throw const Fmp4Exception('轨道没有可对齐的分片');
  }
  final videoStart = video.ticksToMicros(video.presentationStart);
  final audioStart = audio.ticksToMicros(audio.presentationStart);
  final videoDuration = video.ticksToMicros(_totalDurationTicks(video));
  final audioDuration = audio.ticksToMicros(_totalDurationTicks(audio));
  final startOffset = audioStart - videoStart;
  final durationDifference = audioDuration - videoDuration;
  final toleranceMicros = tolerance.inMicroseconds;
  final aligned =
      startOffset.abs() <= toleranceMicros &&
      durationDifference.abs() <= toleranceMicros;
  final String reason;
  if (aligned) {
    reason = '音视频起始时间与总时长在容差内';
  } else if (startOffset.abs() > toleranceMicros) {
    reason = '音视频起始时间偏差超出容差';
  } else {
    reason = '音视频总时长偏差超出容差';
  }
  return Fmp4Alignment(
    aligned: aligned,
    startOffsetMicros: startOffset,
    durationDifferenceMicros: durationDifference,
    videoStartMicros: videoStart,
    audioStartMicros: audioStart,
    videoDurationMicros: videoDuration,
    audioDurationMicros: audioDuration,
    reason: reason,
  );
}

int _totalDurationTicks(Fmp4Track track) {
  var total = 0;
  for (final segment in track.segments) {
    total = _checkedAdd(total, segment.duration);
  }
  return total;
}
