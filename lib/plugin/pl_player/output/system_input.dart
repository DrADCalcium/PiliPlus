import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';

/// Verification files, direct media and registered manifests use distinct
/// channel keys so a direct URL can never be interpreted as a local lease.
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

  bool get audioOnly => false;
  bool get live => false;

  /// 释放输入持有的资源。默认无需释放，重复调用保持幂等。
  Future<void> dispose() async {}
}

/// Single-file playback for page content. Keep signed URLs byte-for-byte
/// intact. The native side supplies fixed headers for Bilibili hosts only.
final class DirectSystemInput extends SystemPlaybackInput {
  DirectSystemInput({
    required String source,
    required this.local,
    this.live = false,
    this.audioOnly = false,
  }) : _source = source {
    if (source.isEmpty ||
        _control.hasMatch(source) ||
        !(local ? _validFile(source) : _validUrl(source))) {
      throw ArgumentError('系统播放器直连输入无效');
    }
  }

  final bool local;
  @override
  final bool live;
  @override
  final bool audioOnly;
  String? _source;

  static final _control = RegExp(r'[\x00-\x1f\x7f]');
  static final _audioFile = RegExp(r'\.(m4a|m4s|mp3|aac|flac|wav|caf|aiff?)$');
  static final _authority = RegExp(
    r'^https://([a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)*\.[a-zA-Z]{2,63})(?::[0-9]{1,5})?/',
  );
  static const _accountKeys = {
    'access_key',
    'access_token',
    'refresh_token',
    'sessdata',
    'bili_jct',
    'authorization',
    'cookie',
    'password',
  };

  bool _validFile(String path) {
    final lower = path.toLowerCase();
    if (live ||
        !(lower.endsWith('.mp4') ||
            lower.endsWith('.mov') ||
            (audioOnly && _audioFile.hasMatch(lower))) ||
        path.startsWith('//') ||
        path.startsWith(r'\\') ||
        path.split(RegExp(r'[/\\]')).contains('..')) {
      return false;
    }
    try {
      final file = File(path);
      return file.isAbsolute &&
          FileSystemEntity.typeSync(path, followLinks: false) ==
              FileSystemEntityType.file &&
          file.lengthSync() > 0;
    } on FileSystemException {
      return false;
    }
  }

  bool _validUrl(String source) {
    final match = _authority.firstMatch(source);
    if (match == null ||
        source.contains(RegExp(r'[\s\\]|%(?![a-fA-F0-9]{2})'))) {
      return false;
    }
    final uri = Uri.tryParse(source);
    if (uri == null ||
        uri.host != match[1]!.toLowerCase() ||
        uri.host.endsWith('.localhost') ||
        uri.host.endsWith('.local') ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.port < 1 ||
        uri.port > 65535 ||
        uri.path.length <= 1) {
      return false;
    }
    if (live && !uri.path.toLowerCase().endsWith('.m3u8')) return false;
    try {
      return !uri.queryParameters.keys.any(
        (name) => _accountKeys.contains(name.toLowerCase()),
      );
    } on FormatException {
      return false;
    }
  }

  @override
  Map<String, Object> get channelArguments {
    final source = _source;
    if (source == null) throw StateError('直连输入已释放');
    return {
      (local ? 'directPath' : 'directUrl'): source,
      if (audioOnly) 'audioOnly': true,
      if (live) 'live': true,
    };
  }

  @override
  bool get isLocalVerification => false;

  @override
  String get label => live
      ? '直播 HLS'
      : local
      ? (audioOnly ? '本地音频' : '本地视频')
      : (audioOnly ? '在线音频' : '在线单文件');

  @override
  Future<void> dispose() async {
    _source = null;
  }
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
    return LocalSystemInput._(File(path).absolute.path);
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
    this.audioOnly = false,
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
  @override
  final bool audioOnly;

  /// Only opt in after inspecting this exact AVC + AAC pair. A missing
  /// transfer, high-bit-depth profile or verification input never adds a
  /// pixel buffer output to AVPlayer.
  bool get isRegistered {
    final uri = _manifestUri;
    return uri != null && !_transport.isClosed && _transport.ownsManifest(uri);
  }

  double? get sdrCaptureRate =>
      audioOnly || !isRegistered
      ? null
      : _provenCaptureRate;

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
    return {
      'manifestUrl': manifestUri.toString(),
      if (audioOnly) 'audioOnly': true,
    };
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
