import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';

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
  LocalSystemInput._(this._path);

  String? _path;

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
  String get label => '本地单文件';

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
    this.video,
    this.audio,
    this.frameRate,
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

  /// Tracks actually inspected when this exact manifest was registered.
  final Fmp4Track? video;
  final Fmp4Track? audio;
  final double? frameRate;

  /// Only opt in after inspecting this exact AVC + AAC pair. A missing
  /// transfer, high-bit-depth profile or verification input never adds a
  /// pixel buffer output to AVPlayer.
  double? get sdrCaptureRate =>
      _manifestUri == null || _transport.isClosed ? null : _provenCaptureRate;

  late final double? _provenCaptureRate = _checkedCaptureRate();

  double? _checkedCaptureRate() {
    final v = video;
    final a = audio;
    final fps = frameRate;
    if (_isLocalVerification ||
        v == null ||
        a == null ||
        fps == null ||
        !fps.isFinite ||
        fps < 1 ||
        fps > 120 ||
        !v.isVideo ||
        a.isVideo ||
        v.segments.firstOrNull?.confirmed != true ||
        a.segments.firstOrNull?.confirmed != true ||
        v.sampleEntry != 'avc1' ||
        !RegExp(
          r'^avc1\.(42|4d|64)[0-9a-f]{4}$',
          caseSensitive: false,
        ).hasMatch(v.codec) ||
        v.videoRange != 'SDR' ||
        v.bitDepth != 8 ||
        v.transferCharacteristics != 1 ||
        v.colorPrimaries != 1 ||
        v.matrixCoefficients != 1 ||
        v.fullRange == true ||
        v.dolbyProfile != null ||
        v.supplementalCodec != null ||
        (v.width ?? 0) <= 0 ||
        (v.height ?? 0) <= 0 ||
        a.sampleEntry != 'mp4a' ||
        a.audioObjectType != 2 ||
        (a.sampleRate ?? 0) <= 0 ||
        (a.channelCount ?? 0) <= 0) {
      return null;
    }
    return fps;
  }

  final ManifestTransport _transport;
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
  String get label => _transport.label;

  Future<void> beforeSeek() => _transport.beforeSeek();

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
