import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// 按实际目标 URI 生成请求头。只会在已授权的 HTTPS 主机和端口上调用；
/// 传输层会丢弃自己管理的头部，并拒绝含控制字符的头部。
typedef DashHeaderCallback = FutureOr<Map<String, String>> Function(Uri target);

/// 某一轨的地址续期回调。返回的新地址必须仍是已授权的 HTTPS 主机和端口；
/// 每次读取最多触发一次，并发读取共用同一次刷新。
typedef DashRenewCallback = FutureOr<List<Uri>> Function(bool video);

/// 会话是否已取消。返回 true 或抛出异常都按已取消处理，在途请求随之中断。
typedef DashCancelCheck = bool Function();

/// 运行时失败通知回调；消息里不含地址、会话路径或凭据。
typedef DashFailureListener = void Function(DashTransportFailure failure);

enum DashFailureKind {
  upstreamTimeout,
  upstreamUnavailable,
  upstreamStatus,
  requestInvalid,
  invalidResponse,
  contentMismatch,
  renewalFailed,
  resource,
  limit,
  localServer,
  closed,
  cancelled,
}

enum DashFailureCheck {
  timing('时间轴'),
  layout('分片结构'),
  identity('片源身份'),
  range('字节范围');

  const DashFailureCheck(this.label);
  final String label;
}

/// 交给集成层的运行时失败通知，不携带任何地址或凭据。
final class DashTransportFailure {
  const DashTransportFailure(
    this.kind,
    this.message, {
    this.video,
    this.statusCode,
    this.segment,
    this.check,
  });

  final DashFailureKind kind;
  final String message;
  final bool? video;
  final int? statusCode;

  /// 原生 HLS 单次请求的分片序号，从 0 开始。会话级错误无此字段。
  final int? segment;
  final DashFailureCheck? check;

  @override
  String toString() => 'DashTransportFailure(${kind.name}): $message';
}

/// 传输层内部错误也会作为 [DashTransportException] 抛给调用方。
final class DashTransportException implements Exception {
  DashTransportException(this.kind, this.message, {this.video, this.statusCode});

  final DashFailureKind kind;
  final String message;
  final bool? video;
  final int? statusCode;
  bool _notified = false;

  @override
  String toString() => 'DashTransportException(${kind.name}): $message';
}

/// 本地适配服务中的一个已登记资源。只接受内存字节或“长度 + 相对闭区间读取回调”
/// 两种来源；回调两端都包含，且必须返回长度正好为 end - start + 1 的字节。
final class DashResource {
  DashResource._(this.length, this._bytes, this._read);

  /// 内存字节资源。会复制输入，避免调用方之后修改内容。
  factory DashResource.bytes(List<int> bytes) {
    final copy = Uint8List.fromList(bytes);
    return DashResource._(copy.length, copy, null);
  }

  /// 指定总长度的异步读取资源。回调参数是相对本资源起点的闭区间。
  factory DashResource.reader(
    int length,
    Future<List<int>> Function(int start, int end) read,
  ) {
    if (length < 0) {
      throw RangeError('资源长度不能为负数');
    }
    return DashResource._(length, null, read);
  }

  final int length;
  final Uint8List? _bytes;
  final Future<List<int>> Function(int start, int end)? _read;
}

/// Owns a single, revocable loopback URL. The AVPlayer adapter never accepts
/// an arbitrary URI from an external source.
abstract interface class ManifestTransport {
  bool get isClosed;
  bool ownsManifest(Uri uri);
  Stream<DashTransportFailure> get failures;
  Future<void> close();
  Future<void> beforeSeek();
  String get label;
}

/// 有界会话资源层：向上游按绝对闭区间读取 fMP4 字节，并可通过仅监听
/// IPv4 127.0.0.1 临时端口的本地服务，把固定名称的清单和分片交给系统播放器。
///
/// 约束：
/// - 只请求构造时授权的 HTTPS 视频或音频地址，以及同一主机和端口上的受限重定向。
/// - 本地服务只登记固定的 master/video/audio 清单、初始化段和编号分片，不接受查询串、
///   目录穿越或任意远程地址。
/// - 并发、单次读取大小、重定向次数和续期次数都有上限；关闭或会话取消会中断在途请求。
/// - 不记录地址、会话路径或请求头；错误消息和响应体也不包含这些信息。
final class DashTransport implements ManifestTransport {
  @override
  String get label => 'Dart 本地清单';

  @override
  Future<void> beforeSeek() async {}

  List<Uri> currentUris(bool video) =>
      List.unmodifiable((video ? _video : _audio).uris);

  int? totalLength(bool video) => (video ? _video : _audio).totalLength;

  DashTransport({
    required List<Uri> videoUris,
    required List<Uri> audioUris,
    this._headersFor,
    this._renewTrack,
    this._isCancelled,
    this._onFailure,
    int maxConcurrentReads = defaultMaxConcurrentReads,
    int maxReadBytes = defaultMaxReadBytes,
    Duration upstreamTimeout = defaultUpstreamTimeout,
    int maxRedirects = defaultMaxRedirects,
    int maxAttempts = defaultMaxAttempts,
  }) : _maxConcurrentReads = maxConcurrentReads,
       _maxReadBytes = maxReadBytes,
       _upstreamTimeout = upstreamTimeout,
       _maxRedirects = maxRedirects,
       _maxAttempts = maxAttempts {
    if (maxConcurrentReads <= 0) {
      throw ArgumentError('并发读取上限必须大于 0');
    }
    if (maxReadBytes <= 0) {
      throw ArgumentError('单次读取上限必须大于 0');
    }
    if (upstreamTimeout <= Duration.zero) {
      throw ArgumentError('上游超时时间必须大于 0');
    }
    if (maxRedirects < 0) {
      throw ArgumentError('重定向次数不能为负数');
    }
    if (maxAttempts <= 0) {
      throw ArgumentError('上游尝试次数必须大于 0');
    }
    final video = _validateInitialUris(videoUris);
    final audio = _validateInitialUris(audioUris);
    if (video.isEmpty && audio.isEmpty) {
      throw ArgumentError('至少需要一个已授权的视频或音频地址');
    }
    _video = _TrackState(true, video);
    _audio = _TrackState(false, audio);
    _client = HttpClient()
      ..connectionTimeout = upstreamTimeout
      ..autoUncompress = false;
  }

  static const int defaultMaxConcurrentReads = 4;
  static const int defaultMaxReadBytes = 32 * 1024 * 1024;
  static const Duration defaultUpstreamTimeout = Duration(seconds: 5);
  static const int defaultMaxRedirects = 3;
  static const int defaultMaxAttempts = 6;

  static const int _maxLocalRequests = 8;
  static const int _maxQueuedReads = _maxLocalRequests;
  static const int _serveChunkSize = 1024 * 1024;
  static const Duration _cancelPollInterval = Duration(milliseconds: 50);

  static const Set<int> _redirectStatuses = {
    301,
    302,
    303,
    307,
    308,
  };
  static const Set<int> _expiryStatuses = {401, 403, 404, 410};
  static const Set<String> _managedRequestHeaders = {
    'host',
    'range',
    'content-length',
    'transfer-encoding',
    'connection',
    'keep-alive',
    'proxy-connection',
    'proxy-authorization',
    'upgrade',
    'expect',
    'te',
    'trailer',
    'accept-encoding',
    'content-encoding',
    'if-range',
  };
  static const Set<String> _rejectedContentTypes = {
    'text/html',
    'application/xhtml+xml',
    'application/json',
    'text/xml',
    'application/xml',
  };
  static const Set<String> _fixedResourceNames = {
    'master.m3u8',
    'video.m3u8',
    'audio.m3u8',
    'video-init.mp4',
    'audio-init.mp4',
  };
  static final RegExp _segmentNamePattern = RegExp(
    r'^(?:video|audio)-(?:0|[1-9][0-9]*)\.m4s$',
  );
  static final RegExp _contentRangePattern = RegExp(
    r'^bytes[ \t]+([0-9]+)-([0-9]+)/([0-9]+)$',
    caseSensitive: false,
  );
  static final RegExp _headerNamePattern = RegExp(
    r"^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$",
  );

  DashHeaderCallback? _headersFor;
  DashRenewCallback? _renewTrack;
  DashCancelCheck? _isCancelled;
  DashFailureListener? _onFailure;
  final int _maxConcurrentReads;
  final int _maxReadBytes;
  final Duration _upstreamTimeout;
  final int _maxRedirects;
  final int _maxAttempts;

  late final _TrackState _video;
  late final _TrackState _audio;
  late final HttpClient _client;

  final StreamController<DashTransportFailure> _failures =
      StreamController<DashTransportFailure>.broadcast(sync: true);
  final Set<_Attempt> _activeAttempts = {};
  final Set<void Function()> _closeWaiters = {};
  final ListQueue<_ReadWaiter> _readWaiters = ListQueue<_ReadWaiter>();

  HttpServer? _server;
  StreamSubscription<HttpRequest>? _serverSub;
  Future<void>? _closing;
  bool _closed = false;
  bool _sessionCancelled = false;
  bool _serving = false;
  String? _manifestUri;
  int _activeReads = 0;
  int _activeLocal = 0;
  int _activeOps = 0;
  Timer? _cancelPoll;
  DashTransportFailure? _lastFailure;

  /// 运行时失败通知。订阅后只收到不含地址和凭据的摘要。
  @override
  Stream<DashTransportFailure> get failures => _failures.stream;

  /// 最近一次运行时失败；没有则为 null。
  DashTransportFailure? get lastFailure => _lastFailure;

  /// 是否已关闭或因会话取消而停止。
  @override
  bool get isClosed => _closed;

  /// 判断 [uri] 是否为当前未关闭传输通过 [serve] 返回的清单地址。
  /// 只比较精确规范字符串，不记录或输出地址。
  @override
  bool ownsManifest(Uri uri) {
    if (_closed) return false;
    final manifest = _manifestUri;
    if (manifest == null) return false;
    return uri.toString() == manifest;
  }

  /// 读取某轨原始的绝对闭区间 [start, end]，两端都包含，返回字节正好为
  /// end - start + 1。只用于已验证的 fMP4 解析器，不用于本地 HTTP 服务。
  Future<Uint8List> read(bool video, int start, int end) async {
    if (start < 0 || end < start) {
      throw RangeError('字节范围无效：起点不得为负且终点不得小于起点');
    }
    final span = end - start;
    if (span >= _maxReadBytes) {
      final error = DashTransportException(
        DashFailureKind.limit,
        '单次读取范围超出上限',
        video: video,
      );
      _emit(error);
      throw error;
    }
    _throwIfUnavailable();
    final waiting = _acquireReadSlot(video);
    if (waiting != null) {
      await waiting;
    }
    _beginOp();
    try {
      final track = video ? _video : _audio;
      if (track.uris.isEmpty) {
        throw DashTransportException(
          DashFailureKind.upstreamUnavailable,
          '该轨没有授权地址',
          video: video,
        );
      }
      var current = List<Uri>.of(track.uris);
      var attempts = 0;
      var renewed = false;
      var sawExpired = false;
      DashTransportException? lastError;
      while (!_closed) {
        final seenThisRound = <String>{};
        final reserveRenewal =
            !renewed && _renewTrack != null && _maxAttempts > 1;
        final roundLimit = reserveRenewal ? _maxAttempts - 1 : _maxAttempts;
        for (final uri in current) {
          if (_closed) throw _closedException();
          if (!seenThisRound.add(uri.toString())) continue;
          if (attempts >= roundLimit) break;
          attempts++;
          try {
            return await _fetchFromUri(
              track: track,
              uri: uri,
              start: start,
              end: end,
            );
          } on DashTransportException catch (error) {
            if (error.kind == DashFailureKind.closed ||
                error.kind == DashFailureKind.cancelled) {
              rethrow;
            }
            lastError = error;
            final code = error.statusCode;
            if (code != null && _expiryStatuses.contains(code)) {
              sawExpired = true;
            }
          }
        }
        if (_closed) throw _closedException();
        if (renewed ||
            !sawExpired ||
            _renewTrack == null ||
            attempts >= _maxAttempts) {
          break;
        }
        renewed = true;
        final refreshed = await _renewFor(track);
        if (_closed) throw _closedException();
        current = List<Uri>.of(refreshed);
      }
      if (_closed) throw _closedException();
      throw lastError ??
          DashTransportException(
            DashFailureKind.upstreamUnavailable,
            '没有可用的上游地址',
            video: video,
          );
    } on DashTransportException catch (error) {
      _emit(error);
      rethrow;
    } on Object {
      final error = DashTransportException(
        DashFailureKind.upstreamUnavailable,
        '上游读取失败',
        video: video,
      );
      _emit(error);
      throw error;
    } finally {
      _releaseReadSlot();
      _endOp();
    }
  }

  /// 启动仅监听 IPv4 127.0.0.1 临时端口的本地服务，返回本会话 master.m3u8
  /// 的随机不可猜地址。资源名称必须是固定的清单、初始化段或编号分片。
  Future<Uri> serve(Map<String, DashResource> resources) async {
    _throwIfUnavailable();
    if (_serving || _server != null) {
      throw StateError('本地服务已启动');
    }
    if (resources.isEmpty) {
      throw ArgumentError('没有可登记的资源');
    }
    final copy = <String, DashResource>{};
    for (final entry in resources.entries) {
      if (!_validResourceName(entry.key)) {
        throw ArgumentError('资源名称不受支持');
      }
      copy[entry.key] = entry.value;
    }
    final served = Map<String, DashResource>.unmodifiable(copy);
    _manifestUri = null;
    _serving = true;
    _beginOp();
    try {
      HttpServer server;
      try {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      } on Object {
        final error = DashTransportException(
          DashFailureKind.localServer,
          '无法启动本地服务',
        );
        _emit(error);
        throw error;
      }
      if (_closed) {
        try {
          await server.close(force: true);
        } on Object {
          // 关闭阶段忽略清理错误。
        }
        throw _closedException();
      }
      if (_takeCancelled()) {
        try {
          await server.close(force: true);
        } on Object {
          // 关闭阶段忽略清理错误。
        }
        _sessionCancelled = true;
        unawaited(close());
        throw DashTransportException(DashFailureKind.cancelled, '会话已取消');
      }
      server.autoCompress = false;
      final port = server.port;
      final token = _newSessionToken();
      _server = server;
      _serverSub = server.listen(
        (request) {
          unawaited(_handleLocal(request, server, port, token, served));
        },
        onError: (Object error, StackTrace stack) {
          _emit(
            DashTransportException(
              DashFailureKind.localServer,
              '本地服务接收请求失败',
            ),
          );
        },
      );
      final manifest = Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: port,
        path: '/$token/master.m3u8',
      );
      _manifestUri = manifest.toString();
      return manifest;
    } finally {
      _serving = false;
      _endOp();
    }
  }

  /// 幂等关闭：中断在途上游请求、强制关闭本地服务并结束失败通知。
  @override
  Future<void> close() {
    if (_closing case final closing?) return closing;
    final completer = Completer<void>();
    final closing = completer.future;
    _closing = closing;
    _closed = true;
    _manifestUri = null;
    _cancelPoll?.cancel();
    _cancelPoll = null;
    _wakeReadWaiters();
    unawaited(
      _doClose().then<void>(
        (_) {
          if (!completer.isCompleted) completer.complete();
        },
        onError: (Object error, StackTrace stack) {
          if (!completer.isCompleted) completer.completeError(error, stack);
        },
      ),
    );
    return closing;
  }

  Future<void> _doClose() async {
    final waiters = _closeWaiters.toList();
    _closeWaiters.clear();
    for (final waiter in waiters) {
      try {
        waiter();
      } on Object {
        // 等待方已结束或出错，不影响关闭。
      }
    }
    final attempts = _activeAttempts.toList();
    _activeAttempts.clear();
    for (final attempt in attempts) {
      attempt.abort(_closedException());
    }
    final server = _server;
    _server = null;
    try {
      await server?.close(force: true);
    } on Object {
      // 关闭阶段忽略清理错误。
    }
    try {
      await _serverSub?.cancel();
    } on Object {
      // 关闭阶段忽略清理错误。
    } finally {
      _serverSub = null;
    }
    try {
      _client.close(force: true);
    } on Object {
      // 关闭阶段忽略清理错误。
    }
    try {
      await _failures.close();
    } on Object {
      // 通知流可能已经关闭。
    }
    _video.uris = const [];
    _audio.uris = const [];
    _video.allowedOrigins.clear();
    _audio.allowedOrigins.clear();
    _video.renewal = null;
    _audio.renewal = null;
    _headersFor = null;
    _renewTrack = null;
    _isCancelled = null;
    _onFailure = null;
  }

  Future<Uint8List> _fetchFromUri({
    required _TrackState track,
    required Uri uri,
    required int start,
    required int end,
  }) {
    return _runCancellable(track.video, (attempt) async {
      var current = uri;
      for (var hop = 0; hop <= _maxRedirects; hop++) {
        if (attempt.aborted || _closed) throw _closedException();
        if (!_isAuthorized(track, current)) {
          throw DashTransportException(
            DashFailureKind.requestInvalid,
            '上游地址未授权',
            video: track.video,
          );
        }
        final headers = await _prepareHeaders(current, track.video);
        if (attempt.aborted || _closed) throw _closedException();
        HttpClientRequest request;
        try {
          request = await _client.openUrl('GET', current);
        } on Object {
          if (attempt.aborted || _closed) throw _closedException();
          throw DashTransportException(
            DashFailureKind.upstreamUnavailable,
            '无法连接上游',
            video: track.video,
          );
        }
        if (attempt.aborted || _closed) {
          try {
            request.abort();
          } on Object {
            // 请求可能已结束。
          }
          throw _closedException();
        }
        attempt.request = request;
        try {
          request
            ..followRedirects = false
            ..maxRedirects = 0
            ..persistentConnection = true;
          for (final entry in headers.entries) {
            request.headers.set(entry.key, entry.value);
          }
          request.headers
            ..set('accept-encoding', 'identity')
            ..set('range', 'bytes=$start-$end');
        } on Object {
          try {
            request.abort();
          } on Object {
            // 请求可能已经失败。
          }
          throw DashTransportException(
            DashFailureKind.requestInvalid,
            '无法设置上游请求头',
            video: track.video,
          );
        }
        HttpClientResponse response;
        try {
          response = await request.close();
        } on Object {
          if (attempt.aborted || _closed) throw _closedException();
          throw DashTransportException(
            DashFailureKind.upstreamUnavailable,
            '上游连接失败',
            video: track.video,
          );
        }
        attempt.request = null;
        if (attempt.aborted || _closed) {
          await _discardResponse(response);
          throw _closedException();
        }
        final status = response.statusCode;
        if (_redirectStatuses.contains(status)) {
          final locations = response.headers['location'];
          await _discardResponse(response);
          if (locations == null || locations.length != 1) {
            throw DashTransportException(
              DashFailureKind.invalidResponse,
              '上游重定向缺少目标',
              video: track.video,
            );
          }
          final Uri next;
          try {
            next = current.resolve(locations.first.trim());
          } on Object {
            throw DashTransportException(
              DashFailureKind.invalidResponse,
              '上游重定向目标无效',
              video: track.video,
            );
          }
          if (!_isAuthorized(track, next)) {
            throw DashTransportException(
              DashFailureKind.requestInvalid,
              '上游重定向目标未授权',
              video: track.video,
            );
          }
          if (hop == _maxRedirects) {
            throw DashTransportException(
              DashFailureKind.invalidResponse,
              '上游重定向次数过多',
              video: track.video,
            );
          }
          current = next;
          continue;
        }
        if (status != 206) {
          await _discardResponse(response);
          throw DashTransportException(
            status == 416
                ? DashFailureKind.contentMismatch
                : DashFailureKind.upstreamStatus,
            status == 416 ? '上游拒绝字节范围' : '上游返回异常状态 $status',
            video: track.video,
            statusCode: status,
          );
        }
        final expected = end - start + 1;
        var total = -1;
        try {
          total = _validateResponseHeaders(
            response,
            video: track.video,
            start: start,
            end: end,
            expected: expected,
          );
          track.checkTotal(total, track.video);
        } on Object {
          await _discardResponse(response);
          rethrow;
        }
        final bytes = await _readResponseBody(
          response,
          attempt: attempt,
          video: track.video,
          expected: expected,
        );
        track.commitTotal(total, track.video);
        return bytes;
      }
      throw DashTransportException(
        DashFailureKind.invalidResponse,
        '上游重定向次数过多',
        video: track.video,
      );
    });
  }

  int _validateResponseHeaders(
    HttpClientResponse response, {
    required bool video,
    required int start,
    required int end,
    required int expected,
  }) {
    final contentRanges = response.headers['content-range'];
    if (contentRanges == null || contentRanges.length != 1) {
      throw DashTransportException(
        DashFailureKind.invalidResponse,
        '上游缺少有效的字节范围',
        video: video,
      );
    }
    final match = _contentRangePattern.firstMatch(contentRanges.first.trim());
    if (match == null) {
      throw DashTransportException(
        DashFailureKind.invalidResponse,
        '上游字节范围格式无效',
        video: video,
      );
    }
    final rangeStart = int.tryParse(match.group(1)!);
    final rangeEnd = int.tryParse(match.group(2)!);
    final total = int.tryParse(match.group(3)!);
    if (rangeStart == null ||
        rangeEnd == null ||
        total == null ||
        rangeStart != start ||
        rangeEnd != end ||
        rangeStart >= total ||
        rangeEnd >= total) {
      throw DashTransportException(
        DashFailureKind.contentMismatch,
        '上游返回的字节范围不匹配',
        video: video,
      );
    }
    final lengths = response.headers['content-length'];
    if (lengths != null) {
      if (lengths.length != 1) {
        throw DashTransportException(
          DashFailureKind.invalidResponse,
          '上游响应长度头重复',
          video: video,
        );
      }
      final declared = int.tryParse(lengths.first.trim());
      if (declared == null || declared != expected) {
        throw DashTransportException(
          DashFailureKind.contentMismatch,
          '上游响应长度不符',
          video: video,
        );
      }
    }
    final encodings = response.headers['content-encoding'];
    if (encodings != null) {
      for (final value in encodings) {
        final encoding = value.trim().toLowerCase();
        if (encoding.isNotEmpty && encoding != 'identity') {
          throw DashTransportException(
            DashFailureKind.invalidResponse,
            '上游响应内容编码不受支持',
            video: video,
          );
        }
      }
    }
    final types = response.headers['content-type'];
    if (types != null) {
      final lower = types.join(',').toLowerCase();
      for (final rejected in _rejectedContentTypes) {
        if (lower.contains(rejected)) {
          throw DashTransportException(
            DashFailureKind.invalidResponse,
            '上游返回了非媒体内容',
            video: video,
          );
        }
      }
    }
    return total;
  }

  Future<Uint8List> _readResponseBody(
    HttpClientResponse response, {
    required _Attempt attempt,
    required bool video,
    required int expected,
  }) async {
    final builder = BytesBuilder(copy: false);
    final bodyDone = Completer<void>();
    late final StreamSubscription<List<int>> subscription;
    void failBody(DashTransportException error) {
      if (!bodyDone.isCompleted) bodyDone.completeError(error);
    }

    subscription = response.listen(
      (chunk) {
        if (bodyDone.isCompleted) return;
        if (builder.length + chunk.length > expected) {
          failBody(
            DashTransportException(
              DashFailureKind.contentMismatch,
              '上游响应超出请求范围',
              video: video,
            ),
          );
          attempt.subscription = null;
          _ignoreFuture(subscription.cancel());
          return;
        }
        builder.add(chunk);
      },
      onError: (Object error, StackTrace stack) {
        if (bodyDone.isCompleted) return;
        failBody(
          DashTransportException(
            attempt.aborted
                ? DashFailureKind.closed
                : DashFailureKind.upstreamUnavailable,
            attempt.aborted ? '上游请求已中断' : '上游响应读取失败',
            video: video,
          ),
        );
      },
      onDone: () {
        if (bodyDone.isCompleted) return;
        if (builder.length != expected) {
          failBody(
            DashTransportException(
              DashFailureKind.contentMismatch,
              '上游响应长度不足',
              video: video,
            ),
          );
        } else {
          bodyDone.complete();
        }
      },
      cancelOnError: true,
    );
    attempt
      ..subscription = subscription
      ..onAbort = () {
        failBody(
          DashTransportException(
            DashFailureKind.closed,
            '上游请求已中断',
            video: video,
          ),
        );
      };
    try {
      await bodyDone.future;
    } finally {
      attempt
        ..subscription = null
        ..onAbort = null;
    }
    if (attempt.aborted || _closed) throw _closedException();
    final bytes = builder.takeBytes();
    if (bytes.length != expected) {
      throw DashTransportException(
        DashFailureKind.contentMismatch,
        '上游响应长度不足',
        video: video,
      );
    }
    return bytes;
  }

  Future<Map<String, String>> _prepareHeaders(Uri target, bool video) async {
    final headersFor = _headersFor;
    if (headersFor == null) return const <String, String>{};
    Map<String, String> raw;
    try {
      raw = await Future<Map<String, String>>.sync(() => headersFor(target));
    } on Object {
      throw DashTransportException(
        DashFailureKind.requestInvalid,
        '无法生成目标请求头',
        video: video,
      );
    }
    final safe = <String, String>{};
    for (final entry in raw.entries) {
      final name = entry.key;
      final value = entry.value;
      if (_managedRequestHeaders.contains(name.toLowerCase())) {
        continue;
      }
      if (!_headerNamePattern.hasMatch(name) ||
          value.contains('\r') ||
          value.contains('\n') ||
          value.contains('\x00')) {
        throw DashTransportException(
          DashFailureKind.requestInvalid,
          '目标请求头格式无效',
          video: video,
        );
      }
      safe[name] = value;
    }
    return safe;
  }

  Future<List<Uri>> _renewFor(_TrackState track) async {
    final pending = track.renewal;
    if (pending != null) {
      try {
        return await pending;
      } on Object {
        if (_closed) throw _closedException();
        throw DashTransportException(
          DashFailureKind.renewalFailed,
          '刷新授权地址失败',
          video: track.video,
        );
      }
    }
    final callback = _renewTrack;
    if (callback == null) {
      throw DashTransportException(
        DashFailureKind.renewalFailed,
        '未提供地址续期回调',
        video: track.video,
      );
    }
    final future = () async {
      // callback 只能读取一次，避免关闭后仍持有续期闭包。
      List<Uri> raw;
      try {
        raw = await _raceClosed(
          Future<List<Uri>>.sync(() => callback(track.video)),
          timeout: _upstreamTimeout,
        );
      } on Object {
        if (_closed) throw _closedException();
        throw DashTransportException(
          DashFailureKind.renewalFailed,
          '刷新授权地址失败',
          video: track.video,
        );
      }
      if (_closed) throw _closedException();
      if (raw.isEmpty) {
        throw DashTransportException(
          DashFailureKind.renewalFailed,
          '刷新未返回可用地址',
          video: track.video,
        );
      }
      final result = <Uri>[];
      final seen = <String>{};
      for (final uri in raw) {
        if (!_isAuthorized(track, uri)) {
          throw DashTransportException(
            DashFailureKind.renewalFailed,
            '刷新返回了未授权地址',
            video: track.video,
          );
        }
        if (seen.add(uri.toString())) result.add(uri);
      }
      if (result.isEmpty) {
        throw DashTransportException(
          DashFailureKind.renewalFailed,
          '刷新未返回可用地址',
          video: track.video,
        );
      }
      final updated = List<Uri>.unmodifiable(result);
      track.uris = updated;
      return updated;
    }();
    track.renewal = future;
    try {
      return await future;
    } finally {
      if (identical(track.renewal, future)) track.renewal = null;
    }
  }

  Future<T> _raceClosed<T>(Future<T> future, {Duration? timeout}) {
    if (_closed) return Future<T>.error(_closedException());
    final done = Completer<T>();
    Timer? timer;
    void onClose() {
      timer?.cancel();
      timer = null;
      if (!done.isCompleted) done.completeError(_closedException());
    }

    void cleanup() {
      _closeWaiters.remove(onClose);
      timer?.cancel();
      timer = null;
    }

    _closeWaiters.add(onClose);
    if (timeout != null) {
      timer = Timer(timeout, () {
        cleanup();
        if (!done.isCompleted) {
          done.completeError(TimeoutException('刷新授权地址超时'));
        }
      });
    }
    future.then(
      (value) {
        cleanup();
        if (!done.isCompleted) done.complete(value);
      },
      onError: (Object error, StackTrace stack) {
        cleanup();
        if (!done.isCompleted) done.completeError(error, stack);
      },
    );
    return done.future;
  }

  Future<T> _runCancellable<T>(
    bool video,
    Future<T> Function(_Attempt attempt) body,
  ) {
    _throwIfUnavailable();
    final done = Completer<T>();
    late final _Attempt attempt;
    Timer? timer;
    var settled = false;

    void settle() {
      if (settled) return;
      settled = true;
      timer?.cancel();
      timer = null;
      _activeAttempts.remove(attempt);
      _endOp();
    }

    void fail(Object error, [StackTrace? stackTrace]) {
      if (done.isCompleted) return;
      settle();
      done.completeError(error, stackTrace ?? StackTrace.current);
    }

    attempt = _Attempt(fail);
    _activeAttempts.add(attempt);
    _beginOp();
    timer = Timer(_upstreamTimeout, () {
      attempt.abort(
        DashTransportException(
          DashFailureKind.upstreamTimeout,
          '上游请求超时',
          video: video,
        ),
      );
    });
    Future<T>.sync(() => body(attempt)).then(
      (value) {
        if (done.isCompleted) return;
        settle();
        done.complete(value);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (done.isCompleted) return;
        final mapped = _mapError(error, video);
        settle();
        done.completeError(mapped, stackTrace);
      },
    );
    return done.future;
  }

  DashTransportException _mapError(Object error, bool video) {
    if (error is DashTransportException) {
      if (error.video == null) {
        return DashTransportException(
          error.kind,
          error.message,
          video: video,
          statusCode: error.statusCode,
        );
      }
      return error;
    }
    if (error is TimeoutException) {
      return DashTransportException(
        DashFailureKind.upstreamTimeout,
        '上游请求超时',
        video: video,
      );
    }
    return DashTransportException(
      DashFailureKind.upstreamUnavailable,
      '上游请求失败',
      video: video,
    );
  }

  Future<void> _discardResponse(HttpClientResponse response) async {
    try {
      final subscription = response.listen(
        null,
        onError: (Object error, StackTrace stack) {},
      );
      await subscription.cancel();
    } on Object {
      // 丢弃响应体失败时不再继续处理该响应。
    }
  }

  Future<void> _handleLocal(
    HttpRequest request,
    HttpServer server,
    int port,
    String token,
    Map<String, DashResource> resources,
  ) async {
    if (_closed || !identical(_server, server)) {
      try {
        await request.response.close();
      } on Object {
        // 服务已关闭。
      }
      return;
    }
    if (_activeLocal >= _maxLocalRequests) {
      await _respondEmpty(request, HttpStatus.serviceUnavailable);
      return;
    }
    _activeLocal++;
    _beginOp();
    try {
      if (_closed || !identical(_server, server)) return;
      if (_takeCancelled()) {
        _sessionCancelled = true;
        unawaited(close());
        await _respondEmpty(request, HttpStatus.serviceUnavailable);
        return;
      }
      final hosts = request.headers['host'];
      if (hosts == null ||
          hosts.length != 1 ||
          hosts.first.trim() != '127.0.0.1:$port') {
        await _respondEmpty(request, HttpStatus.forbidden);
        return;
      }
      final method = request.method;
      if (method != 'GET' && method != 'HEAD') {
        request.response.headers.set('allow', 'GET, HEAD');
        await _respondEmpty(request, HttpStatus.methodNotAllowed);
        return;
      }
      final uri = request.uri;
      if (uri.hasQuery || uri.hasFragment) {
        await _respondEmpty(request, HttpStatus.badRequest);
        return;
      }
      final path = uri.path;
      if (path.contains('%') ||
          path.contains('..') ||
          path.contains(r'\')) {
        await _respondEmpty(request, HttpStatus.notFound);
        return;
      }
      final prefix = '/$token/';
      if (!path.startsWith(prefix)) {
        await _respondEmpty(request, HttpStatus.notFound);
        return;
      }
      final name = path.substring(prefix.length);
      final resource = resources[name];
      if (resource == null || !_validResourceName(name)) {
        await _respondEmpty(request, HttpStatus.notFound);
        return;
      }
      final total = resource.length;
      final rangeHeaders = request.headers['range'];
      ({int start, int end})? range;
      var badRange = false;
      if (rangeHeaders != null) {
        if (rangeHeaders.length != 1) {
          badRange = true;
        } else {
          final value = rangeHeaders.first.trim();
          if (value.toLowerCase().startsWith('bytes=')) {
            range = _parseLocalRange(value, total);
            if (range == null) badRange = true;
          }
        }
      }
      if (badRange) {
        request.response.headers
          ..set('accept-ranges', 'bytes')
          ..set('content-range', 'bytes */$total');
        await _respondEmpty(request, HttpStatus.requestedRangeNotSatisfiable);
        return;
      }
      final start = range?.start ?? 0;
      final end = range?.end ?? (total == 0 ? -1 : total - 1);
      final length = total == 0 ? 0 : end - start + 1;
      final isHead = method == 'HEAD';
      if (isHead || length == 0 || resource._bytes != null) {
        _setResourceHeaders(
          request.response,
          name,
          partial: range != null,
          start: start,
          end: end,
          total: total,
          length: length,
        );
        if (isHead || length == 0) {
          try {
            await request.response.close();
          } on Object {
            // 客户端可能已断开。
          }
          return;
        }
        await _streamMemoryResource(
          request,
          resource._bytes!,
          start,
          end,
        );
        return;
      }
      await _streamReaderResource(
        request,
        resource,
        name,
        start,
        end,
        total,
        partial: range != null,
      );
    } on Object {
      try {
        await request.response.close();
      } on Object {
        // 响应可能已关闭。
      }
    } finally {
      _activeLocal--;
      _endOp();
    }
  }

  Future<void> _streamMemoryResource(
    HttpRequest request,
    Uint8List bytes,
    int start,
    int end,
  ) async {
    final response = request.response;
    var offset = start;
    try {
      while (offset <= end && !_closed) {
        final chunkEnd = min(end + 1, offset + _serveChunkSize);
        response.add(Uint8List.sublistView(bytes, offset, chunkEnd));
        await response.flush();
        offset = chunkEnd;
      }
      if (!_closed) await response.close();
    } on Object {
      // 客户端取消或断开时不视为会话失败。
    }
  }

  Future<void> _streamReaderResource(
    HttpRequest request,
    DashResource resource,
    String name,
    int start,
    int end,
    int total, {
    required bool partial,
  }) async {
    final firstEnd = min(end, start + _serveChunkSize - 1);
    List<int> first;
    try {
      first = await _readResourceChunk(resource, name, start, firstEnd);
    } on Object catch (error) {
      if (_closed) return;
      if (_isCancellation(error) || _isRetryableBusy(error)) {
        await _respondEmpty(request, HttpStatus.serviceUnavailable);
        return;
      }
      _notify(error, DashFailureKind.resource, '资源读取失败', name);
      await _respondEmpty(request, HttpStatus.badGateway);
      return;
    }
    if (_closed) return;
    final response = request.response;
    _setResourceHeaders(
      response,
      name,
      partial: partial,
      start: start,
      end: end,
      total: total,
      length: end - start + 1,
    );
    final chunks = _resourceChunks(resource, name, first, firstEnd + 1, end);
    try {
      await response.addStream(chunks);
    } on Object {
      // 本机连接取消或断开时结束当前响应，不视为传输故障。
    } finally {
      try {
        await response.close();
      } on Object {
        // 响应可能已关闭或连接已断开。
      }
    }
  }

  Stream<List<int>> _resourceChunks(
    DashResource resource,
    String name,
    List<int> first,
    int offset,
    int end,
  ) async* {
    if (_closed) return;
    yield first;
    var current = offset;
    while (current <= end) {
      if (_closed) return;
      final chunkEnd = min(end, current + _serveChunkSize - 1);
      List<int> chunk;
      try {
        chunk = await _readResourceChunk(resource, name, current, chunkEnd);
      } on Object catch (error) {
        if (_closed || _isCancellation(error) || _isRetryableBusy(error)) {
          return;
        }
        _notify(error, DashFailureKind.resource, '资源读取失败', name);
        return;
      }
      if (_closed) return;
      yield chunk;
      current = chunkEnd + 1;
    }
  }

  Future<List<int>> _readResourceChunk(
    DashResource resource,
    String name,
    int start,
    int end,
  ) async {
    final expected = end - start + 1;
    final read = resource._read;
    if (read == null) {
      throw DashTransportException(
        DashFailureKind.resource,
        '资源读取方式无效',
        video: _resourceVideo(name),
      );
    }
    List<int> bytes;
    try {
      bytes = await read(start, end);
    } on DashTransportException {
      rethrow;
    } on Object {
      throw DashTransportException(
        DashFailureKind.resource,
        '资源读取失败',
        video: _resourceVideo(name),
      );
    }
    if (bytes.length != expected) {
      throw DashTransportException(
        DashFailureKind.resource,
        '资源读取长度不符',
        video: _resourceVideo(name),
      );
    }
    return bytes;
  }

  void _setResourceHeaders(
    HttpResponse response,
    String name, {
    required bool partial,
    required int start,
    required int end,
    required int total,
    required int length,
  }) {
    response
      ..statusCode = partial ? HttpStatus.partialContent : HttpStatus.ok
      ..headers.contentType = _contentTypeFor(name)
      ..headers.set('accept-ranges', 'bytes')
      ..headers.set('cache-control', 'no-store')
      ..headers.set('content-length', '$length');
    if (partial) {
      response.headers.set('content-range', 'bytes $start-$end/$total');
    }
  }

  Future<void> _respondEmpty(HttpRequest request, int status) async {
    try {
      final response = request.response
        ..statusCode = status
        ..headers.set('cache-control', 'no-store')
        ..headers.set('content-length', '0');
      await response.close();
    } on Object {
      // 客户端可能已断开，或服务已关闭。
    }
  }

  static bool _isRetryableBusy(Object error) =>
      error is DashTransportException &&
      error.kind == DashFailureKind.limit &&
      error.statusCode == HttpStatus.serviceUnavailable;

  static bool _isCancellation(Object error) =>
      error is DashTransportException &&
      (error.kind == DashFailureKind.closed ||
          error.kind == DashFailureKind.cancelled);

  void _notify(
    Object error,
    DashFailureKind fallbackKind,
    String fallbackMessage,
    String? resourceName,
  ) {
    if (error is DashTransportException) {
      _emit(error);
      return;
    }
    _emit(
      DashTransportException(
        fallbackKind,
        fallbackMessage,
        video: resourceName == null ? null : _resourceVideo(resourceName),
      ),
    );
  }

  void _emit(DashTransportException error) {
    if (_closed || error._notified) return;
    error._notified = true;
    final failure = DashTransportFailure(
      error.kind,
      error.message,
      video: error.video,
      statusCode: error.statusCode,
    );
    _lastFailure = failure;
    if (!_failures.isClosed) {
      try {
        _failures.add(failure);
      } on Object {
        // 订阅方异常不应影响传输层。
      }
    }
    final listener = _onFailure;
    if (listener != null) {
      try {
        listener(failure);
      } on Object {
        // 订阅方异常不应影响传输层。
      }
    }
  }

  void _throwIfUnavailable() {
    if (_closed) throw _closedException();
    if (_takeCancelled()) {
      _sessionCancelled = true;
      unawaited(close());
      throw DashTransportException(DashFailureKind.cancelled, '会话已取消');
    }
  }

  bool _takeCancelled() {
    final isCancelled = _isCancelled;
    if (isCancelled == null) return false;
    try {
      return isCancelled();
    } on Object {
      return true;
    }
  }

  void _beginOp() {
    _activeOps++;
    _cancelPoll ??= Timer.periodic(_cancelPollInterval, (timer) {
      if (_closed) return;
      if (_takeCancelled()) {
        _sessionCancelled = true;
        unawaited(close());
      }
    });
  }

  void _endOp() {
    if (_activeOps > 0) _activeOps--;
    if (_activeOps == 0) {
      _cancelPoll?.cancel();
      _cancelPoll = null;
    }
  }

  DashTransportException _closedException() => DashTransportException(
    _sessionCancelled ? DashFailureKind.cancelled : DashFailureKind.closed,
    _sessionCancelled ? '会话已取消' : '传输已关闭',
  );

  DashTransportException _readBusyException(bool video, String message) =>
      DashTransportException(
        DashFailureKind.limit,
        message,
        video: video,
        statusCode: HttpStatus.serviceUnavailable,
      );

  Future<void>? _acquireReadSlot(bool video) {
    _throwIfUnavailable();
    if (_readWaiters.isEmpty && _activeReads < _maxConcurrentReads) {
      _activeReads++;
      return null;
    }
    if (_readWaiters.length >= _maxQueuedReads) {
      throw _readBusyException(video, '并发读取超出上限');
    }
    final waiter = _ReadWaiter();
    _readWaiters.add(waiter);
    waiter.timer = Timer(_upstreamTimeout, () {
      if (waiter.settled) return;
      waiter.settled = true;
      _readWaiters.remove(waiter);
      waiter.completer.completeError(
        _readBusyException(video, '等待并发读取超时'),
      );
    });
    return waiter.completer.future;
  }

  void _releaseReadSlot() {
    while (_readWaiters.isNotEmpty) {
      final waiter = _readWaiters.removeFirst();
      if (waiter.settled) continue;
      waiter.settled = true;
      waiter.timer?.cancel();
      waiter.timer = null;
      if (_closed) {
        waiter.completer.completeError(_closedException());
        continue;
      }
      waiter.completer.complete();
      return;
    }
    if (_activeReads > 0) {
      _activeReads--;
    }
  }

  void _wakeReadWaiters() {
    final waiters = _readWaiters.toList();
    _readWaiters.clear();
    for (final waiter in waiters) {
      if (waiter.settled) continue;
      waiter.settled = true;
      waiter.timer?.cancel();
      waiter.timer = null;
      waiter.completer.completeError(_closedException());
    }
  }

  static List<Uri> _validateInitialUris(List<Uri> input) {
    final result = <Uri>[];
    final seen = <String>{};
    for (final uri in input) {
      if (!_isValidAuthorizedUri(uri)) {
        throw ArgumentError('授权地址必须是 HTTPS 且不能包含凭据或片段');
      }
      if (seen.add(uri.toString())) result.add(uri);
    }
    return List<Uri>.unmodifiable(result);
  }

  static bool _isValidAuthorizedUri(Uri uri) {
    if (uri.scheme != 'https') return false;
    if (uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasFragment) {
      return false;
    }
    final port = _effectivePort(uri);
    return port > 0 && port <= 65535;
  }

  static int _effectivePort(Uri uri) {
    if (uri.hasPort) return uri.port;
    if (uri.scheme == 'https') return 443;
    if (uri.scheme == 'http') return 80;
    return 0;
  }

  static String _originKey(Uri uri) =>
      '${uri.host.toLowerCase()}:${_effectivePort(uri)}';

  bool _isAuthorized(_TrackState track, Uri uri) {
    if (!_isValidAuthorizedUri(uri)) return false;
    return track.allowedOrigins.contains(_originKey(uri));
  }

  static bool _validResourceName(String name) =>
      _fixedResourceNames.contains(name) || _segmentNamePattern.hasMatch(name);

  static bool? _resourceVideo(String name) {
    if (name.startsWith('video')) return true;
    if (name.startsWith('audio')) return false;
    return null;
  }

  static ContentType _contentTypeFor(String name) {
    if (name.endsWith('.m3u8')) {
      return ContentType('application', 'vnd.apple.mpegurl');
    }
    if (name.startsWith('video')) {
      return ContentType('video', 'mp4');
    }
    return ContentType('audio', 'mp4');
  }

  static ({int start, int end})? _parseLocalRange(String header, int total) {
    if (total <= 0) return null;
    final match = RegExp(
      r'^bytes=([0-9]*)-([0-9]*)$',
      caseSensitive: false,
    ).firstMatch(header.trim());
    if (match == null) return null;
    final rawStart = match.group(1)!;
    final rawEnd = match.group(2)!;
    if (rawStart.isEmpty && rawEnd.isEmpty) return null;
    if (rawStart.isEmpty) {
      final suffix = int.tryParse(rawEnd);
      if (suffix == null || suffix <= 0) return null;
      final start = suffix >= total ? 0 : total - suffix;
      return (start: start, end: total - 1);
    }
    final start = int.tryParse(rawStart);
    if (start == null || start >= total) return null;
    int end;
    if (rawEnd.isEmpty) {
      end = total - 1;
    } else {
      final parsedEnd = int.tryParse(rawEnd);
      if (parsedEnd == null || parsedEnd < start) return null;
      end = parsedEnd >= total ? total - 1 : parsedEnd;
    }
    return (start: start, end: end);
  }

  static String _newSessionToken() {
    final random = Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < 32; i++) {
      buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  static void _ignoreFuture(Future<void> future) {
    unawaited(
      future.then<void>((_) {}, onError: (Object error, StackTrace stack) {}),
    );
  }
}

final class _TrackState {
  _TrackState(this.video, List<Uri> initial)
    : uris = initial,
      allowedOrigins = {
        for (final uri in initial) DashTransport._originKey(uri),
      };

  final bool video;
  List<Uri> uris;
  final Set<String> allowedOrigins;
  int? totalLength;
  Future<List<Uri>>? renewal;

  void checkTotal(int total, bool trackVideo) {
    final known = totalLength;
    if (known != null && known != total) {
      throw DashTransportException(
        DashFailureKind.contentMismatch,
        '上游内容总长度不一致',
        video: trackVideo,
      );
    }
  }

  void commitTotal(int total, bool trackVideo) {
    final known = totalLength;
    if (known == null) {
      totalLength = total;
      return;
    }
    if (known != total) {
      throw DashTransportException(
        DashFailureKind.contentMismatch,
        '上游内容总长度不一致',
        video: trackVideo,
      );
    }
  }
}

final class _ReadWaiter {
  final Completer<void> completer = Completer<void>();
  Timer? timer;
  bool settled = false;
}

final class _Attempt {
  _Attempt(this._fail);

  final void Function(Object error, [StackTrace? stackTrace]) _fail;
  bool aborted = false;
  HttpClientRequest? request;
  StreamSubscription<List<int>>? subscription;
  void Function()? onAbort;

  void abort(Object error, [StackTrace? stackTrace]) {
    if (aborted) return;
    aborted = true;
    final request = this.request;
    this.request = null;
    if (request != null) {
      try {
        request.abort(error);
      } on Object {
        // 请求可能已结束。
      }
    }
    final subscription = this.subscription;
    this.subscription = null;
    if (subscription != null) {
      DashTransport._ignoreFuture(subscription.cancel());
    }
    final callback = onAbort;
    onAbort = null;
    if (callback != null) {
      try {
        callback();
      } on Object {
        // 中断回调不应抛出。
      }
    }
    _fail(error, stackTrace);
  }
}
