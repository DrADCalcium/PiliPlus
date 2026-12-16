import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models_new/download/offline_media_probe.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';

/// What the system player may open. P8 only has [LocalSystemInput]; P9 adds
/// a converted, system-playable input (for example a registered manifest)
/// by implementing this interface, without touching the session or host.
sealed class SystemPlaybackInput {
  const SystemPlaybackInput();

  /// Native `open` arguments. Never logged.
  Map<String, Object> get channelArguments;

  /// Redacted description for diagnostics; no path, address or credential.
  String get label;

  /// True for a user-chosen sample that is unrelated to the page's video.
  /// Such a session must never report history, heartbeat, progress or
  /// completion as the page's content. A P9 content input returns false.
  bool get isLocalVerification;

  /// 释放输入持有的资源。默认无需释放，重复调用保持幂等。
  Future<void> dispose() async {}
}

/// A single, already compatible local container file chosen by the user for
/// verification. Cached DASH tracks must never be passed here.
final class LocalSystemInput extends SystemPlaybackInput {
  LocalSystemInput._(this._path, {this.sdrFormat});

  String? _path;
  final VideoDecodeFormatType? sdrFormat;

  /// Probe the actual MP4 already used by mpv. Missing colour metadata is
  /// insufficient to classify the input, even if no DV record was found.
  static Future<LocalSystemInput?> trySdrComparison(String path) async {
    if (!path.toLowerCase().endsWith('.mp4')) return null;
    final meta = await readLocalTrack(File(path));
    if (meta == null ||
        (meta.format != VideoDecodeFormatType.AVC &&
            meta.format != VideoDecodeFormatType.HEVC) ||
        HdrTransferFunction.fromCode(meta.transfer) != HdrTransferFunction.sdr ||
        meta.dvProfile != null ||
        meta.rpuPresentFlag != null) {
      return null;
    }
    return LocalSystemInput._(path, sdrFormat: meta.format);
  }

  /// Returns null unless [path] is an existing single `.mp4`/`.mov` file.
  static LocalSystemInput? tryCreate(String path) {
    final lower = path.toLowerCase();
    if (!lower.endsWith('.mp4') && !lower.endsWith('.mov')) return null;
    if (!File(path).existsSync()) return null;
    return LocalSystemInput._(path);
  }

  @override
  Map<String, Object> get channelArguments {
    final path = _path;
    if (path == null) throw StateError('本地输入已释放');
    return {'path': path};
  }

  @override
  String get label => sdrFormat == null ? '本地单文件' : '本地 SDR 单文件对照';

  @override
  bool get isLocalVerification => true;

  @override
  Future<void> dispose() async {
    _path = null;
  }
}

/// A manifest served by the current [DashTransport] on IPv4 loopback only.
/// The [manifestUri] must be the exact value returned by that transport's
/// `serve` call; arbitrary look-alike addresses are rejected.
final class RegisteredManifestSystemInput extends SystemPlaybackInput {
  RegisteredManifestSystemInput({
    required this._transport,
    required this._manifestUri,
    this._isLocalVerification = true,
  }) {
    final manifestUri = _manifestUri;
    if (manifestUri == null || !_isLoopbackManifestUri(manifestUri)) {
      throw ArgumentError('清单地址无效');
    }
    if (_transport.isClosed) {
      throw StateError('传输已关闭');
    }
    if (!_transport.ownsManifest(manifestUri)) {
      throw ArgumentError('清单地址无效');
    }
  }

  static final RegExp _pathPattern = RegExp(
    r'^/[0-9a-f]{64}/master\.m3u8$',
  );

  final DashTransport _transport;
  Uri? _manifestUri;
  final bool _isLocalVerification;
  Future<void>? _disposing;

  static bool _isLoopbackManifestUri(Uri uri) {
    if (uri.scheme != 'http' ||
        uri.host != '127.0.0.1' ||
        uri.userInfo.isNotEmpty ||
        !uri.hasPort ||
        uri.hasQuery ||
        uri.hasFragment) {
      return false;
    }
    final port = uri.port;
    if (port < 1 || port > 65535) return false;
    final text = uri.toString();
    if (text.contains('%')) return false;
    if (!_pathPattern.hasMatch(uri.path)) return false;
    return text.startsWith('http://127.0.0.1:$port/');
  }

  @override
  Map<String, Object> get channelArguments {
    final manifestUri = _manifestUri;
    if (manifestUri == null || !_transport.ownsManifest(manifestUri)) {
      throw StateError('清单地址已失效');
    }
    return {'manifestUrl': manifestUri.toString()};
  }

  @override
  String get label => '本地清单';

  @override
  bool get isLocalVerification => _isLocalVerification;

  /// 传输层运行时失败通知，不携带地址、令牌或路径。
  Stream<DashTransportFailure> get failures => _transport.failures;

  @override
  Future<void> dispose() {
    final pending = _disposing;
    if (pending != null) return pending;
    _manifestUri = null;
    final future = _transport.close();
    _disposing = future;
    return future;
  }
}
