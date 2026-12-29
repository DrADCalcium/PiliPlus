import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/plugin/pl_player/ios_native/native_dash.dart';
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

/// Read just the cached init, sidx and first moof headers. The native lease
/// then pins both files and serves the media without a CDN or account.
Future<DashSystemPrepareResult> prepareCachedDashSystemInput({
  required File video,
  required File audio,
  required DashCancelCheck isCancelled,
  required bool isLocalVerification,
  double? frameRate,
  bool audioOnly = false,
}) async {
  final cancelled = _safeCancelCheck(isCancelled);
  _throwIfCancelled(cancelled);
  final videoProbe = DashProbe.file(video, true);
  final audioProbe = DashProbe.file(audio, false);
  final native = NativeDashTransport(cancelled: cancelled);
  try {
    final tracks = await Future.wait([
      videoProbe.inspectFile(cancelled),
      audioProbe.inspectFile(cancelled),
    ]);
    _throwIfCancelled(cancelled);
    final videoTrack = tracks.first;
    final audioTrack = tracks.last;
    final lists = _manifests(
      audioOnly: audioOnly,
      video: videoTrack,
      audio: audioTrack,
      // The builder computes peak bandwidth from each actual segment.
      videoBandwidth: 1,
      audioBandwidth: 1,
      frameRate: frameRate,
    );
    final uri = await native.start(videoProbe, audioProbe, lists);
    _throwIfCancelled(cancelled);
    return DashSystemPrepareResult(
      input: RegisteredManifestSystemInput(
        audioOnly: audioOnly,
        transport: native,
        manifestUri: uri,
        video: videoTrack,
        audio: audioTrack,
        frameRate: frameRate,
        isLocalVerification: isLocalVerification,
      ),
      videoTrack: videoTrack,
      audioTrack: audioTrack,
      diagnostics: _buildDiagnostics(videoTrack, audioTrack),
    );
  } catch (error) {
    try {
      await native.close();
    } on Object {
      // Preserve the preparation failure without disclosing a file path.
    }
    if (error is FileSystemException) {
      throw DashTransportException(DashFailureKind.resource, '无法读取离线音视频');
    }
    rethrow;
  }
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
  bool audioOnly = false,
  DashHeaderCallback? headersFor,
  DashRenewCallback? renewTrack,
  required DashCancelCheck isCancelled,
  DashFailureListener? onFailure,
  bool isLocalVerification = true,
  bool useSwift = false,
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
  final videoProbe = useSwift ? DashProbe(transport, true) : null;
  final audioProbe = useSwift ? DashProbe(transport, false) : null;
  NativeDashTransport? native;
  try {
    final Fmp4Track videoTrack;
    final Fmp4Track audioTrack;
    if (videoProbe != null && audioProbe != null) {
      final tracks = await Future.wait([
        videoProbe.inspect(videoInitialization, videoIndexRange, cancelled),
        audioProbe.inspect(audioInitialization, audioIndexRange, cancelled),
      ], eagerError: true);
      videoTrack = tracks[0];
      audioTrack = tracks[1];
    } else {
      videoTrack = await inspectFmp4(
        video: true,
        initialization: videoInitialization,
        indexRange: videoIndexRange,
        read: (start, end) => transport.read(true, start, end),
        cancelled: cancelled,
      );
      _throwIfCancelled(cancelled);
      audioTrack = await inspectFmp4(
        video: false,
        initialization: audioInitialization,
        indexRange: audioIndexRange,
        read: (start, end) => transport.read(false, start, end),
        cancelled: cancelled,
      );
    }
    _throwIfCancelled(cancelled);
    final manifests = _manifests(
      audioOnly: audioOnly,
      video: videoTrack,
      audio: audioTrack,
      videoBandwidth: videoBandwidth,
      audioBandwidth: audioBandwidth,
      frameRate: frameRate,
    );
    final diagnostics = _buildDiagnostics(videoTrack, audioTrack);
    if (videoProbe != null && audioProbe != null) {
      native = NativeDashTransport(
        cancelled: cancelled,
        headers: headersFor,
        renew: renewTrack,
        onFailure: onFailure,
      );
      final url = await native.start(videoProbe, audioProbe, manifests);
      await transport.close();
      _throwIfCancelled(cancelled);
      return DashSystemPrepareResult(
        input: RegisteredManifestSystemInput(
          audioOnly: audioOnly,
          transport: native,
          manifestUri: url,
          video: videoTrack,
          audio: audioTrack,
          frameRate: frameRate,
          isLocalVerification: isLocalVerification,
        ),
        videoTrack: videoTrack,
        audioTrack: audioTrack,
        diagnostics: diagnostics,
      );
    }
    final videoReader = _TrackSegmentReader(
      track: videoTrack,
      video: true,
      transport: transport,
      isCancelled: cancelled,
    );
    final audioReader = _TrackSegmentReader(
      track: audioTrack,
      video: false,
      transport: transport,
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
      audioOnly: audioOnly,
      transport: transport,
      manifestUri: manifestUri,
      video: videoTrack,
      audio: audioTrack,
      isLocalVerification: isLocalVerification,
    );
    return DashSystemPrepareResult(
      input: input,
      videoTrack: videoTrack,
      audioTrack: audioTrack,
      diagnostics: diagnostics,
    );
  } on Object catch (error) {
    // inspectFmp4 deliberately masks reader exceptions. A failed network
    // read is still a transport failure, even after a successful init/sidx.
    final failure = transport.lastFailure;
    try {
      await native?.close();
    } on Object {
      // Keep the original preparation failure.
    }
    try {
      await transport.close();
    } on Object {
      // 清理失败不覆盖原始错误。
    }
    if (error is Fmp4Exception && failure != null) {
      _throwIfCancelled(cancelled);
      throw DashTransportException(
        failure.kind,
        failure.message,
        video: failure.video,
        statusCode: failure.statusCode,
      );
    }
    rethrow;
  }
}

// Only the local HLS builder's bounded validation messages may enter a
// playback report. Do not propagate generic FormatExceptions from I/O.
Map<String, String> _manifests({
  required Fmp4Track video,
  required Fmp4Track audio,
  required bool audioOnly,
  required int videoBandwidth,
  required int audioBandwidth,
  required double? frameRate,
}) {
  try {
    return buildHlsManifests(
      video: video,
      audio: audio,
      audioOnly: audioOnly,
      videoBandwidth: videoBandwidth,
      audioBandwidth: audioBandwidth,
      frameRate: frameRate,
      audioFrameDurationTicks: audio.audioFrameDurationTicks,
    );
  } on FormatException catch (error) {
    throw Fmp4Exception('HLS 清单 · ${error.message}');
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
  final videoStart = video.ticksToMicros(video.presentationStart);
  final audioStart = audio.ticksToMicros(audio.presentationStart);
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
    if (audio.audioObjectType case final objectType?) '音频对象类型 $objectType',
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

/// 单轨分片读取器。已确认分片按序号缓存；未确认分片在交付前校验，
/// 同段并发请求共用同一次在途校验，失败不会写入已确认缓存。
final class _TrackSegmentReader {
  _TrackSegmentReader({
    required this.track,
    required this.video,
    required this.transport,
    required this.isCancelled,
  }) : _confirmed = <int, Fmp4Segment>{
         for (var i = 0; i < track.segments.length; i++)
           if (track.segments[i].confirmed) i: track.segments[i],
       };

  final Fmp4Track track;
  final bool video;
  final DashTransport transport;
  final bool Function() isCancelled;
  final Map<int, Fmp4Segment> _confirmed;
  final Map<int, Future<Fmp4Segment>> _inFlight = {};

  DashResource resourceAt(int index) {
    final segment = track.segments[index];
    return DashResource.reader(segment.length, (start, end) async {
      if (start < 0 || end < start || end >= segment.length) {
        throw const Fmp4Exception('分片读取范围无效');
      }
      await _ensureValidated(index);
      final bytes = await transport.read(
        video,
        segment.start + start,
        segment.start + end,
      );
      if (bytes.length != end - start + 1) {
        throw const Fmp4Exception('分片读取长度不符');
      }
      return bytes;
    });
  }

  Future<Fmp4Segment> _ensureValidated(int index) {
    final cached = _confirmed[index];
    if (cached != null) return Future<Fmp4Segment>.value(cached);
    final pending = _inFlight[index];
    if (pending != null) return pending;
    late final Future<Fmp4Segment> future;
    future = _validate(index)
        .then((segment) {
          // validateSegment already checks DTS and the presentation interval
          // against the first segment and sidx, including bounded rounding.
          _confirmed[index] = segment;
          return segment;
        })
        .whenComplete(() {
          if (identical(_inFlight[index], future)) {
            _inFlight.remove(index);
          }
        });
    _inFlight[index] = future;
    return future;
  }

  Future<Fmp4Segment> _validate(int index) async {
    if (isCancelled()) {
      throw DashTransportException(DashFailureKind.cancelled, '会话已取消');
    }
    try {
      return await track.validateSegment(
        track.segments[index],
        read: (start, end) => transport.read(video, start, end),
        cancelled: isCancelled,
      );
    } on Fmp4CancelledException {
      throw DashTransportException(DashFailureKind.cancelled, '会话已取消');
    }
  }
}
