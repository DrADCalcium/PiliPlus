import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/plugin/pl_player/output/dash/dash_segment_reader.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/hls_manifest.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';

/// 系统播放器转换输入的准备结果。
final class DashSystemPrepareResult {
  const DashSystemPrepareResult({
    required this.input,
    required this.videoTrack,
    required this.audioTrack,
    required this.diagnostics,
  });

  /// 交给系统播放器的登记清单输入。
  final RegisteredManifestSystemInput input;

  /// 已解析并预检首段的视频轨道。
  final Fmp4Track videoTrack;

  /// 已解析并预检首段的音频轨道。
  final Fmp4Track audioTrack;

  /// 不含地址、令牌或路径的诊断摘要。
  final String diagnostics;
}

/// 读取两条 DASH 轨道的初始化段和分片索引，生成点播 HLS 清单并登记到
/// 仅监听本机的 [DashTransport]，返回可直接交给系统播放器的输入。
///
/// 分片字节按本地请求的闭区间按需从上游读取，并在交付任何字节前逐段
/// 校验真实 moof/mdat 头部；同一分片的并发校验共用同一次在途校验。
/// 准备失败或被取消时会关闭传输层，错误消息只包含固定中文说明。
Future<DashSystemPrepareResult> prepareDashSystemInput({
  required List<Uri> videoUris,
  required List<Uri> audioUris,
  required String videoInitialization,
  required String videoIndexRange,
  required String audioInitialization,
  required String audioIndexRange,
  required int videoBandwidth,
  required int audioBandwidth,
  double? frameRate,
  DashHeaderCallback? headersFor,
  DashRenewCallback? renewTrack,
  required DashCancelCheck isCancelled,
  DashFailureListener? onFailure,
  bool isLocalVerification = true,
}) async {
  final cancelled = _safeCancelCheck(isCancelled);
  if (cancelled()) {
    throw DashTransportException(DashFailureKind.cancelled, '会话已取消');
  }
  final transport = DashTransport(
    videoUris: videoUris,
    audioUris: audioUris,
    headersFor: headersFor,
    renewTrack: renewTrack,
    isCancelled: isCancelled,
    onFailure: onFailure,
  );
  try {
    final (
      track: videoTrack,
      firstSegmentPrefix: videoPrefix,
    ) = await inspectFmp4(
      video: true,
      initialization: videoInitialization,
      indexRange: videoIndexRange,
      read: (start, end) => transport.read(true, start, end),
      cancelled: cancelled,
    );
    _throwIfCancelled(cancelled);
    final (
      track: audioTrack,
      firstSegmentPrefix: audioPrefix,
    ) = await inspectFmp4(
      video: false,
      initialization: audioInitialization,
      indexRange: audioIndexRange,
      read: (start, end) => transport.read(false, start, end),
      cancelled: cancelled,
    );
    _throwIfCancelled(cancelled);
    final manifests = buildHlsManifests(
      video: videoTrack,
      audio: audioTrack,
      videoBandwidth: videoBandwidth,
      audioBandwidth: audioBandwidth,
      frameRate: frameRate,
      audioFrameDurationTicks: audioTrack.audioFrameDurationTicks,
    );
    final diagnostics = _buildDiagnostics(videoTrack, audioTrack);
    final videoReader = DashSegmentReader(
      track: videoTrack,
      firstSegmentPrefix: videoPrefix,
      read: (start, end) => transport.read(true, start, end),
      isCancelled: cancelled,
    );
    final audioReader = DashSegmentReader(
      track: audioTrack,
      firstSegmentPrefix: audioPrefix,
      read: (start, end) => transport.read(false, start, end),
      isCancelled: cancelled,
    );
    final resources = <String, DashResource>{
      for (final entry in manifests.entries)
        entry.key: DashResource.bytes(utf8.encode(entry.value)),
      'video-init.mp4': DashResource.bytes(videoTrack.initBytes),
      'audio-init.mp4': DashResource.bytes(audioTrack.initBytes),
    };
    for (var i = 0; i < videoTrack.segments.length; i++) {
      resources['video-$i.m4s'] = videoReader.resourceAt(i);
    }
    for (var i = 0; i < audioTrack.segments.length; i++) {
      resources['audio-$i.m4s'] = audioReader.resourceAt(i);
    }
    final manifestUri = await transport.serve(resources);
    _throwIfCancelled(cancelled);
    if (transport.isClosed) {
      throw DashTransportException(DashFailureKind.closed, '传输已关闭');
    }
    final input = RegisteredManifestSystemInput(
      transport: transport,
      manifestUri: manifestUri,
      isLocalVerification: isLocalVerification,
    );
    return DashSystemPrepareResult(
      input: input,
      videoTrack: videoTrack,
      audioTrack: audioTrack,
      diagnostics: diagnostics,
    );
  } on Object {
    try {
      await transport.close();
    } on Object {
      // 清理失败不覆盖原始错误。
    }
    rethrow;
  }
}

bool Function() _safeCancelCheck(DashCancelCheck isCancelled) {
  return () {
    try {
      return isCancelled();
    } on Object {
      return true;
    }
  };
}

void _throwIfCancelled(bool Function() cancelled) {
  if (cancelled()) {
    throw DashTransportException(DashFailureKind.cancelled, '会话已取消');
  }
}

String _buildDiagnostics(Fmp4Track video, Fmp4Track audio) {
  final videoStart = video.ticksToMicros(video.segments.first.pts);
  final audioStart = audio.ticksToMicros(audio.segments.first.pts);
  final videoDuration = video.ticksToMicros(_sumDurationTicks(video));
  final audioDuration = audio.ticksToMicros(_sumDurationTicks(audio));
  final startDifference = audioStart - videoStart;
  final durationDifference = audioDuration - videoDuration;
  final lines = <String>[
    '视频编码 ${video.codec}',
    if (video.supplementalCodec case final supplemental?)
      '视频补充编码 $supplemental',
    if (video.videoRange case final range?) '视频动态范围声明 $range',
    if (video.dolbyProfile case final profile?)
      '杜比视界声明 Profile $profile'
          '${video.compatibilityId != null ? '，兼容标识 ${video.compatibilityId}' : ''}'
          '${video.dolbyLevel != null ? '，Level ${video.dolbyLevel}' : ''}'
          '（未验证原生生效）',
    if (video.initNormalizations.isNotEmpty)
      '视频初始化规范化 ${video.initNormalizations.join('、')}',
    '音频编码 ${audio.codec}',
    if (audio.audioObjectType case final objectType?)
      '音频对象类型 $objectType',
    if (audio.initNormalizations.isNotEmpty)
      '音频初始化规范化 ${audio.initNormalizations.join('、')}',
    '音视频起始时差 $startDifference 微秒',
    '音视频总时长差 $durationDifference 微秒',
  ];
  return lines.join('\n');
}

int _sumDurationTicks(Fmp4Track track) {
  var total = 0;
  for (final segment in track.segments) {
    total += segment.duration;
  }
  return total;
}
