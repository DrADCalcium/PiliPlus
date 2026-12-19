import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';
import 'package:flutter/services.dart';

/// Reuse the audited codec / Dolby parser for both transports. Keep the
/// original initialization bytes separate from the normalized HLS init so a
/// CDN switch can be checked against the source, not our normalized copy.
final class DashProbe {
  DashProbe(this.transport, this.video);
  final DashTransport transport;
  final bool video;
  late Uint8List _init, _index;
  late int _initOffset, _indexOffset;
  late Fmp4Track _track;

  Future<Fmp4Track> inspect(
    String initialization,
    String indexRange,
    DashCancelCheck cancelled,
  ) async {
    final init = initialization.trim().split('-').map(int.tryParse).toList();
    final index = indexRange.trim().split('-').map(int.tryParse).toList();
    Uint8List? metadata;
    int? metadataStart;
    if (init case [final int start, final int end]) {
      if (index case [final int first, final int last]
          when start >= 0 &&
              end >= start &&
              end - start < 4 << 20 &&
              first == end + 1 &&
              last >= first &&
              last - first < 1 << 20) {
        metadataStart = start;
        metadata = await transport.read(video, start, last);
      }
    }
    int? prefixStart;
    Uint8List? prefix;
    var step = 0;
    _track = await inspectFmp4(
      video: video,
      initialization: initialization,
      indexRange: indexRange,
      cancelled: cancelled,
      read: (start, end) async {
        if (step < 2) {
          final bytes = metadata == null
              ? await transport.read(video, start, end)
              : Uint8List.sublistView(
                  metadata,
                  start - metadataStart!,
                  end - metadataStart + 1,
                );
          if (step++ == 0) {
            _initOffset = start;
            _init = bytes;
          } else {
            _indexOffset = start;
            _index = bytes;
          }
          return bytes;
        }
        // moof, tfhd and mdat headers are normally close together. Avoid a
        // round trip per box without reading a whole media segment.
        final total = transport.totalLength(video);
        if (prefixStart == null && total != null && total > end) {
          prefixStart = start;
          prefix = await transport.read(
            video,
            start,
            (start + 32767).clamp(end, total - 1),
          );
        }
        final from = prefixStart;
        final data = prefix;
        if (from != null &&
            data != null &&
            start >= from &&
            end - from < data.length) {
          return Uint8List.sublistView(data, start - from, end - from + 1);
        }
        return transport.read(video, start, end);
      },
    );
    return _track;
  }

  Future<Map<String, Object?>> describe(DashHeaderCallback? headers) async => {
    'endpoints': await _endpoints(transport.currentUris(video), headers),
    'total': transport.totalLength(video),
    'original': _init,
    'initOffset': _initOffset,
    'initialization': _track.initBytes,
    'index': _index,
    'indexOffset': _indexOffset,
    'trackId': _track.trackId,
    'timescale': _track.timescale,
    'pts': _track.segments.first.pts,
    'dts': _track.segments.first.dts,
    'duration': _track.defaultSampleDuration,
    'size': _track.defaultSampleSize,
    'flags': _track.defaultSampleFlags,
    'count': _track.segments.length,
    'last': _track.segments.last.end,
  };
}

Future<List<Map<String, Object>>> _endpoints(
  List<Uri> uris,
  DashHeaderCallback? headersFor,
) async {
  final result = <Map<String, Object>>[];
  for (final uri in uris.take(6)) {
    final headers = await headersFor?.call(uri) ?? const <String, String>{};
    result.add({
      'address': uri.toString(),
      'headers': {
        for (final entry in headers.entries)
          if (const {'user-agent', 'referer'}.contains(entry.key.toLowerCase()))
            entry.key.toLowerCase(): entry.value,
      },
    });
  }
  return result;
}

/// The only native callbacks during playback are a bounded URL renewal and
/// typed fatal failures. The Swift server owns all fragment and socket I/O.
final class NativeDashTransport implements ManifestTransport {
  NativeDashTransport({
    required this.cancelled,
    this.headers,
    this.renew,
    this.onFailure,
  });

  static const _channel = MethodChannel('piliplus/native-dash');
  static final _leases = <int, NativeDashTransport>{};
  static int _next = 0;
  final int _id = ++_next;
  final DashCancelCheck cancelled;
  final DashHeaderCallback? headers;
  final DashRenewCallback? renew;
  final DashFailureListener? onFailure;
  final _failures = StreamController<DashTransportFailure>.broadcast();
  Uri? _uri;
  Future<void>? _closing;

  @override
  String get label => 'Swift 本地清单';

  @override
  bool get isClosed => _closing != null || cancelled();

  @override
  Stream<DashTransportFailure> get failures => _failures.stream;

  @override
  bool ownsManifest(Uri uri) => !isClosed && _uri?.toString() == uri.toString();

  static Future<Object?> _handle(MethodCall call) async {
    final input = call.arguments;
    if (input is! Map) return null;
    final lease = _leases[input['id']];
    if (lease == null || lease.isClosed) return null;
    if (call.method == 'renew') {
      try {
        final urls = await lease.renew?.call(input['video'] == true);
        if (urls == null || lease.isClosed) return null;
        return await _endpoints(urls, lease.headers);
      } on Object {
        return null;
      }
    }
    if (call.method == 'failure') {
      final kind =
          DashFailureKind.values
              .where((k) => k.name == input['kind'])
              .firstOrNull ??
          DashFailureKind.resource;
      final failure = DashTransportFailure(
        kind,
        '原生分片服务异常',
        statusCode: input['status'] as int?,
      );
      lease._failures.add(failure);
      lease.onFailure?.call(failure);
    }
    return null;
  }

  Future<Uri> start(
    DashProbe video,
    DashProbe audio,
    Map<String, String> manifests,
  ) async {
    if (isClosed) {
      throw DashTransportException(DashFailureKind.closed, '分片服务已关闭');
    }
    final args = {
      'id': _id,
      'video': await video.describe(headers),
      'audio': await audio.describe(headers),
      'manifests': manifests,
    };
    if (isClosed) {
      throw DashTransportException(DashFailureKind.cancelled, '已取消');
    }
    if (_leases.isEmpty) _channel.setMethodCallHandler(_handle);
    _leases[_id] = this;
    final raw = await _channel
        .invokeMethod<String>('open', args)
        .timeout(const Duration(seconds: 4));
    if (raw == null || isClosed) {
      throw DashTransportException(DashFailureKind.localServer, '原生清单创建失败');
    }
    return _uri = Uri.parse(raw);
  }

  @override
  Future<void> beforeSeek() async {
    if (isClosed) return;
    await _channel
        .invokeMethod<void>('seek', {'id': _id})
        .timeout(const Duration(seconds: 2));
  }

  @override
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _uri = null;
    try {
      if (_leases.remove(_id) != null) {
        await _channel
            .invokeMethod<void>('close', {'id': _id})
            .timeout(const Duration(seconds: 3));
      }
    } finally {
      await _failures.close();
    }
  }
}
