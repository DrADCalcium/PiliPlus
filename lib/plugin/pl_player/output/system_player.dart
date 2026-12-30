import 'dart:async';
import 'dart:ui' as ui;

import 'package:PiliPlus/plugin/pl_player/hdr/diagnostics_sanitizer.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/foreground_recovery.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/options.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/player_wire.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/viewport.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

typedef SystemAudioTrack = ({int index, String title, String language, bool selected});

enum SystemPlayGate {
  play,
  interrupted,
  background;

  static SystemPlayGate check({
    required bool interrupted,
    required bool visible,
    required bool allowBackground,
    required bool pipHolding,
  }) {
    if (interrupted) return .interrupted;
    if (!visible && !allowBackground && !pipHolding) return .background;
    return .play;
  }
}

/// The page's last explicit request outlives an AVPlayerItem replacement.
/// KVO also reports pauses for buffering, interruptions and route changes.
final class SystemPlayIntent {
  SystemPlayIntent(this.owner, this.session, this.requested);

  final Object owner;
  final int session;
  bool requested;

  bool? forOwner(Object page) => identical(owner, page) ? requested : null;

  void command(int current, bool play) {
    if (session == current) requested = play;
  }

  void pipChanged(int current, {required bool playing, required bool interrupted}) {
    if (!interrupted) command(current, playing);
  }
}

String _safeSystemMessage(Object? value, {required String fallback}) {
  if (value is! String) return fallback;
  final cleaned = DiagnosticsSanitizer.sanitize(value).trim();
  if (cleaned.isEmpty) return fallback;
  return cleaned.length > 160 ? '${cleaned.substring(0, 160)}…' : cleaned;
}

/// Readiness is tracked in three independent fields. `itemReady` only means
/// AVPlayerItem can play, `layerReady` means AVPlayerLayer has a displayable
/// frame, and the actual dynamic range on screen stays unknown in P8.
final class SystemPlaybackState {
  bool itemReady = false;
  bool layerReady = false;
  bool playing = false;
  bool buffering = false;
  bool completed = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  Duration buffer = Duration.zero;
  int width = 0;
  int height = 0;
  double rate = 1;
  List<SystemAudioTrack> audioTracks = const [];
  String? error;

  /// 若失败来自本地分轨传输层，保留可区分的失败类型与状态码，供恢复账本
  /// 区分网络/过期/续期与封装/显示失败；不保存地址或响应正文。
  DashFailureKind? failureKind;
  int? failureStatusCode;

  /// 系统 AVPlayerLayer 画中画状态。`pipRequested` 只表示原生已受理请求，
  /// `pipActive` 只由系统代理的启动成功回调推进。
  bool pipAvailable = false;
  bool pipPossible = false;
  bool pipActive = false;
  bool pipRequested = false;
  String pipState = 'idle';
  bool pipConflict = false;
  bool pipClosed = false;
  String? lastPipErrorCode;
  String? lastPipErrorMessage;

  /// 原生恢复界面请求编号，供 Flutter 确认后回传；旧编号或旧会话不得确认。
  int? pipRestoreRequestId;
}

/// Dart half of one native `AVPlaybackSession`. Every event carries the
/// session id; events of another id are dropped, so a replaced session can
/// never update the controller.
final class SystemPlayerSession {
  SystemPlayerSession._(this.id, this.input, this.owner)
    : _wire = IosPlayerOptions.current.enabled ? PlayerWire.forOwner(id, owner) : null;

  final PlayerWire? _wire;
  int? _view;
  int _seekSerial = 0;
  bool _seeking = false;
  int _rateSerial = 0;
  bool _pipRestoreRejected = false;
  bool _opened = false;
  String? _fit;

  Future<T?> _invoke<T>(String method, Map<String, Object?> args) =>
      _wire?.send<T>(_channel, method, args) ??
      _channel.invokeMethod<T>(method, {...args, 'session': id});

  double? get _captureRate {
    final manifest = input;
    return IosPlayerOptions.current.allowSystemCapture &&
            manifest is RegisteredManifestSystemInput
        ? manifest.sdrCaptureRate
        : null;
  }

  bool get supportsSdrCapture => !_released && _captureRate != null;

  Future<Uint8List?> screenshot() async {
    if (!supportsSdrCapture || !state.layerReady) return null;
    final serial = _seekSerial;
    final bytes = await _call<Uint8List>('screenshot');
    return !_released && serial == _seekSerial ? bytes : null;
  }

  /// Decode only on a user capture, keeping AVPlayerLayer as the video path.
  Future<ui.Image?> screenshotImage() async {
    final serial = _seekSerial;
    final bytes = await screenshot();
    if (bytes == null || bytes.isEmpty) return null;
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final image = (await codec.getNextFrame()).image;
      if (!_released && serial == _seekSerial) return image;
      image.dispose();
      return null;
    } finally {
      codec.dispose();
    }
  }

  Future<void> _mount(int view) async {
    if (_released) return;
    _view = view;
    if (!_created.isCompleted) _created.complete(view);
    if (_wire == null || !_opened) return;
    try {
      final ok = await _call<bool>('attach', {'view': view});
      if (_released || _view != view) return;
      if (ok != true) return _fail('系统播放器图层重绑失败');
      if (_fit case final fit?) await setFit(fit);
    } on Object {
      if (_view == view) _fail('系统播放器图层重绑失败');
    }
  }

  static const viewType = 'piliplus/avplayer-view';
  static const _channel = MethodChannel('piliplus/avplayer');
  static const _events = EventChannel('piliplus/avplayer/events');
  static Stream<dynamic>? _shared;
  static int _nextId = 0;

  final int id;
  final SystemPlaybackInput input;
  final Object owner;
  final state = SystemPlaybackState();
  final _changes = StreamController<String>.broadcast(sync: true);
  final _created = Completer<int?>();
  StreamSubscription<dynamic>? _subscription;
  StreamSubscription<DashTransportFailure>? _failuresSubscription;
  ({DashTransportFailure failure, String reason, int endMs})? _pendingSegment;
  Timer? _segmentStall;
  Future<void>? _releasing;
  Future<void>? _nativeRelease;
  bool _released = false;

  /// Event names: ready, layer, playing, buffering, position, duration,
  /// buffer, size, tracks, completed, error, pip, pipError, pipRestore.
  Stream<String> get changes => _changes.stream;
  bool get released => _released;
  bool get ready =>
      !_released &&
      state.error == null &&
      state.itemReady &&
      (input.audioOnly || state.layerReady);

  static SystemPlayerSession create(SystemPlaybackInput input, Object owner) =>
      SystemPlayerSession._(++_nextId, input, owner);

  late final IosViewport? viewport =
      !input.audioOnly && IosPlayerOptions.current.nativeGeometry
      ? IosViewport()
      : null;

  Widget buildView() {
    if (input.audioOnly) return const SizedBox.shrink();
    return IgnorePointer(
      child: UiKitView(
        key: ObjectKey(this),
        viewType: viewType,
        creationParams: viewport?.arguments,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (id) {
          viewport?.attach();
          _mount(id);
        },
      ),
    );
  }

  Future<T?> _call<T>(String method, [Map<String, Object?> args = const {}]) {
    if (_released) return Future<T?>.value();
    final native = _invoke<T>(method, args)
        .timeout(
          const Duration(seconds: 5),
          onTimeout: () => throw TimeoutException('系统播放器命令超时'),
        );
    // Release returns null at once instead of waiting for a pending command.
    return Future.any<T?>([native, _cancelled.future.then<T?>((_) => null)]);
  }

  /// Audio opens without a view. Video also requires a displayable frame.
  /// Every step is raced against [release], so a replaced or closed session
  /// stops waiting immediately instead of running into its timeout.
  Future<void> open({
    Duration? start,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    try {
      await _open(start: start, timeout: timeout);
    } on PlatformException {
      await release();
      throw StateError('系统播放器打开失败');
    } on Object {
      await release();
      rethrow;
    }
  }

  Future<void> _open({
    Duration? start,
    required Duration timeout,
  }) async {
    _check();
    // Subscribe before waiting for the view or the native open, so a fatal
    // transport failure during open is never missed.
    if (input case final RegisteredManifestSystemInput manifest) {
      _failuresSubscription ??= manifest.failures.listen(
        _onManifestFailure,
        onError: (Object _) => _fail('分轨传输中断'),
      );
    }
    _check();
    if (!input.audioOnly) {
      await _guard(
        _created.future.timeout(
          const Duration(seconds: 5),
          onTimeout: () => throw TimeoutException('系统播放器图层未就绪'),
        ),
      );
      _check();
    }
    _subscription = (_shared ??= _events.receiveBroadcastStream()).listen(
      _onEvent,
      onError: (Object _) => _fail('系统播放器事件通道中断'),
    );
    final ms = input.live ? null : start?.inMilliseconds;
    if (_wire case final wire?) {
      await _guard(wire.negotiate(_channel, 'avPlayer'));
      _check();
    }
    final opened = await _guard(
      _invoke<bool>('open', {
            ...input.channelArguments,
            'sdrCaptureRate': ?_captureRate,
            if (_wire == null) ...{
              'start': ms != null && ms > 0 ? ms / 1000 : null,
              'timeout': timeout.inMilliseconds / 1000,
            } else ...{
              'startMs': ms != null && ms > 0 ? ms : 0,
              'timeoutMs': timeout.inMilliseconds,
            },
          })
          .timeout(
            const Duration(seconds: 5),
            onTimeout: () => throw TimeoutException('系统播放器打开超时'),
          ),
    );
    _check();
    if (opened != true) throw StateError('系统播放器拒绝此输入');
    _opened = true;
    if (!input.audioOnly) {
      final target = _view;
      if (target == null) throw StateError('系统播放器宿主已取消');
      final attached = await _guard(_call<bool>('attach', {'view': target}));
      _check();
      if (attached != true && target == _view) throw StateError('系统播放器图层未绑定');
    }
    await _waitFor(() => ready, timeout + const Duration(seconds: 2));
  }

  /// Completes when [release] runs; used to abandon pending open steps.
  final _cancelled = Completer<void>();

  Future<T> _guard<T>(Future<T> future) => Future.any<T>([
    future,
    _cancelled.future.then<T>((_) => throw StateError('打开已取消')),
  ]);

  /// Throws when the session was released or has already failed.
  void _check() {
    if (_released) throw StateError('打开已取消');
    if (state.error case final error?) throw StateError(error);
  }

  Future<void> _waitFor(bool Function() test, Duration limit) async {
    // An error or release that happened before the subscription must not
    // wait for the timeout or, worse, be reported as success.
    _check();
    if (test()) return;
    final done = Completer<void>();
    late final StreamSubscription<String> sub;
    void settle() {
      if (done.isCompleted) return;
      // Cancellation and failure win over any readiness flag.
      if (_released) {
        done.completeError(StateError('打开已取消'));
      } else if (state.error case final error?) {
        done.completeError(StateError(error));
      } else if (test()) {
        done.complete();
      }
    }

    sub = changes.listen((_) => settle(), onDone: () {
      if (!done.isCompleted) done.completeError(StateError('打开已取消'));
    });
    try {
      await _guard(done.future).timeout(limit);
    } on TimeoutException {
      throw TimeoutException(
        state.itemReady ? '系统播放器图层未就绪' : '系统播放器打开超时',
      );
    } finally {
      await sub.cancel();
    }
    _check();
  }

  void _fail(
    String reason, {
    DashFailureKind? kind,
    int? statusCode,
  }) {
    if (_released || state.error != null) return;
    _clearSegmentFailure();
    state
      ..error = reason
      ..playing = false
      ..buffering = false
      ..failureKind = kind
      ..failureStatusCode = statusCode;
    _changes.add('error');
  }

  /// Map manifest failures to fixed, redacted Chinese messages.
  /// Cancellation, a closed transport and local read congestion (HTTP 503)
  /// are transient and must not fail the playback session.
  void _onManifestFailure(DashTransportFailure failure) {
    if (_released || state.error != null) return;
    final reason = switch (failure.kind) {
      DashFailureKind.cancelled || DashFailureKind.closed => null,
      DashFailureKind.limit when failure.statusCode == 503 => null,
      DashFailureKind.limit => '分轨读取超出限制',
      DashFailureKind.renewalFailed => '分轨地址续期失败',
      DashFailureKind.resource => '分轨资源读取失败',
      DashFailureKind.contentMismatch => '分片内容不一致',
      DashFailureKind.upstreamTimeout => '上游分片读取超时',
      DashFailureKind.upstreamUnavailable => '上游分片暂不可用',
      DashFailureKind.upstreamStatus when failure.statusCode == 416 =>
        '上游拒绝分片字节范围',
      DashFailureKind.upstreamStatus => '上游分片请求失败',
      DashFailureKind.requestInvalid => '分片请求无效',
      DashFailureKind.invalidResponse => '上游响应无效',
      DashFailureKind.localServer => '本地分轨服务异常',
    };
    if (reason == null) return;
    final number = failure.segment;
    final video = failure.video;
    final manifest = input;
    if (number != null &&
        video != null &&
        manifest is RegisteredManifestSystemInput) {
      final track = video ? manifest.video : manifest.audio;
      if (track != null && number >= 0 && number < track.segments.length) {
        final detail = [
          reason,
          video ? '视频轨' : '音频轨',
          '第 ${number + 1} 段',
          if (failure.check case final check?) check.label,
        ].join(' · ');
        // A rejected HTTP request can be an abandoned prefetch or a range
        // AVPlayer will retry. Never fail a healthy or paused item on it.
        if (state.itemReady) {
          if (_seeking || state.completed) return;
          final segment = track.segments[number];
          final end = segment.pts - track.segments.first.pts + segment.duration;
          // Match AVPlayer's whole-millisecond position and buffer events.
          final endMs = (end * 1000 / track.timescale).floor();
          if (state.position.inMilliseconds >= endMs) return;
          if (_pendingSegment == null || endMs <= _pendingSegment!.endMs) {
            _pendingSegment = (failure: failure, reason: detail, endMs: endMs);
          }
          _updateSegmentStall();
          return;
        }
        return _fail(
          detail,
          kind: failure.kind,
          statusCode: failure.statusCode,
        );
      }
    }
    _fail(reason, kind: failure.kind, statusCode: failure.statusCode);
  }

  void _clearSegmentFailure() {
    _pendingSegment = null;
    _segmentStall?.cancel();
    _segmentStall = null;
  }

  void _failPendingSegment() {
    final pending = _pendingSegment;
    if (pending == null) return;
    _fail(
      pending.reason,
      kind: pending.failure.kind,
      statusCode: pending.failure.statusCode,
    );
  }

  // A native item error is authoritative. Also bound a continuous stall
  // when the system keeps retrying without reporting an item error.
  void _updateSegmentStall({bool advanced = false}) {
    final pending = _pendingSegment;
    if (pending == null) return;
    if (state.position.inMilliseconds >= pending.endMs) {
      _clearSegmentFailure();
      return;
    }
    if (advanced || !state.playing || !state.buffering) {
      _segmentStall?.cancel();
      _segmentStall = null;
    }
    if (!state.playing || !state.buffering || _segmentStall != null) return;
    final position = state.position;
    _segmentStall = Timer(const Duration(seconds: 15), () async {
      final timer = _segmentStall;
      // After suspension the buffered Dart events may trail the native clock.
      IosPlaybackHealth? health;
      try {
        health = await playbackHealth();
      } on Object {
        // The native command is itself time-bounded.
      }
      if (_segmentStall != timer || _pendingSegment == null) return;
      _segmentStall = null;
      if (health == null ||
          health.failed ||
          (health.waiting && health.position <= position)) {
        _failPendingSegment();
      } else if (health.waiting) {
        _updateSegmentStall();
      }
    });
  }

  static Duration? _ms(Object? value) =>
      value is int && value >= 0 ? Duration(milliseconds: value) : null;

  static List<SystemAudioTrack> _tracks(Object? value) => [
    if (value is List)
      for (final e in value)
        if (e is Map && e['index'] is int)
          (
            index: e['index'] as int,
            title: e['title'] is String ? e['title'] as String : '',
            language: e['language'] is String ? e['language'] as String : '',
            selected: e['selected'] == true,
          ),
  ];

  void _onEvent(dynamic raw) {
    if (_released || raw is! Map || raw['session'] != id) return;
    if (_wire?.accept(raw) == false) return;
    final name = raw['event'];
    if (name is! String) return;
    // PiP may still need to close or restore its UI after a playback failure.
    if (state.error != null && !name.startsWith('pip')) return;
    switch (name) {
      case 'ready':
        state
          ..itemReady = true
          ..audioTracks = _tracks(raw['tracks']);
        if (!input.live) state.duration = _ms(raw['duration']) ?? state.duration;
        if (_ms(raw['position']) case final p?) state.position = p;
        if (!input.audioOnly) {
          if (raw['width'] case final int w when w > 0) state.width = w;
          if (raw['height'] case final int h when h > 0) state.height = h;
        }
      case 'layer':
        if (input.audioOnly) return;
        state.layerReady = raw['readyForDisplay'] == true;
      case 'playing':
        state.playing = raw['playing'] == true;
        if (state.playing) state.completed = false;
        _updateSegmentStall();
      case 'buffering':
        state.buffering = raw['buffering'] == true;
        _updateSegmentStall();
      case 'position':
        if (_seeking) return;
        final p = _ms(raw['position']);
        if (p == null) return;
        final advanced = p > state.position;
        state.position = p;
        _updateSegmentStall(advanced: advanced);
      case 'duration':
        if (input.live) return;
        final d = _ms(raw['duration']);
        if (d == null) return;
        state.duration = d;
      case 'buffer':
        final b = _ms(raw['buffer']);
        if (b == null) return;
        state.buffer = b;
        // The native buffer reports contiguous coverage from the playhead.
        // A successful retry must not explain a later unrelated item error.
        if (_pendingSegment case final pending?
            when b.inMilliseconds >= pending.endMs) {
          _clearSegmentFailure();
        }
      case 'size':
        if (input.audioOnly) return;
        if (raw['width'] case final int w) state.width = w;
        if (raw['height'] case final int h) state.height = h;
      case 'tracks':
        state.audioTracks = _tracks(raw['tracks']);
      case 'completed':
        _clearSegmentFailure();
        state
          ..completed = true
          ..buffering = false
          ..playing = false;
      case 'error':
        if (_pendingSegment != null &&
            (raw['code'] == 'item' || raw['code'] == 'playback')) {
          _failPendingSegment();
          return;
        }
        final message = raw['message'];
        _fail(_safeSystemMessage(message, fallback: '系统播放器错误'));
        return;
      case 'pip':
        _applyPipSnapshot(raw);
        state.pipClosed = raw['closed'] == true;
        if (state.pipState == 'idle' && !state.pipActive && !state.pipRequested) {
          // didStop also settles a timed-out restore. An app-initiated stop
          // may report closed=false even though the restore was rejected.
          state.pipClosed |=
              _pipRestoreRejected || state.pipRestoreRequestId != null;
          state.pipRestoreRequestId = null;
          _pipRestoreRejected = false;
        }
      case 'pipError':
        final code = raw['code'];
        final message = raw['message'];
        state
          ..lastPipErrorCode = code is String ? code : null
          ..lastPipErrorMessage = _safeSystemMessage(
            message,
            fallback: '画中画启动失败',
          );
      case 'pipRestore':
        final rawRequestId = raw['requestId'];
        final requestId = rawRequestId is int
            ? rawRequestId
            : rawRequestId is num
            ? rawRequestId.toInt()
            : null;
        if (requestId == null || requestId <= 0) return;
        _pipRestoreRejected = false;
        state.pipRestoreRequestId = requestId;
      default:
        return;
    }
    _changes.add(name);
  }

  void _applyPipSnapshot(Map raw) {
    state
      ..pipAvailable = raw['available'] == true
      ..pipPossible = raw['possible'] == true
      ..pipActive = raw['active'] == true
      ..pipRequested = raw['requested'] == true
      ..pipConflict = raw['conflict'] == true
      ..pipState = raw['state'] is String ? raw['state'] as String : 'idle';
  }

  // Commands. Each one is a no-op once released.
  Future<void> play() async {
    if (_released) return;
    state.completed = false;
    await _call<bool>('play');
  }

  Future<void> pause() => _call<bool>('pause');

  Future<bool> setRate(double rate) async {
    if (_released || !rate.isFinite || rate <= 0 || rate > 4) return false;
    final serial = ++_rateSerial;
    final accepted = await _call<bool>('rate', {'rate': rate});
    if (_released || serial != _rateSerial || accepted != true) return false;
    state.rate = rate;
    return true;
  }

  Future<void> setVolume(double volume) =>
      _call<bool>('volume', {'volume': volume.isFinite ? volume : 1.0});

  Future<bool> seek(Duration position) async {
    if (input.live || _released || state.error != null) return false;
    final serial = ++_seekSerial;
    _clearSegmentFailure();
    _seeking = true;
    try {
      return await _performSeek(position, serial);
    } finally {
      if (serial == _seekSerial) _seeking = false;
    }
  }

  Future<bool> _performSeek(Duration position, int serial) async {
    bool current() => !_released && serial == _seekSerial && state.error == null;
    final ms = position.isNegative ? 0 : position.inMilliseconds;
    if (input case final RegisteredManifestSystemInput manifest) {
      try {
        await _guard(manifest.beforeSeek());
      } on Object {
        if (current()) _fail('系统播放器定位失败', kind: DashFailureKind.localServer);
        return false;
      }
      if (!current()) return false;
    }
    final bool? ok;
    try {
      // AVPlayer replies after decoding the requested frame. Slow network
      // seeks can exceed the normal command deadline without an item failure.
      ok = await _guard(
        _invoke<bool>('seek', {'position': ms}),
      ).timeout(const Duration(seconds: 30));
    } on TimeoutException {
      return false;
    } on Object {
      if (current()) _fail('系统播放器定位失败');
      return false;
    }
    if (!current()) return false;
    if (ok == true) {
      state
        ..position = Duration(milliseconds: ms)
        ..completed = false;
      _changes.add('position');
    }
    return ok == true;
  }

  /// A later pause still permits publishing the new position, but retires
  /// the play request. A replaced item must receive neither callback.
  Future<void> seekFromControls(
    Duration position, {
    required bool Function() current,
    required int Function() intentRevision,
    required void Function(Duration) publish,
    Future<void> Function()? resume,
  }) async {
    final revision = intentRevision();
    final result = seek(position);
    final serial = _seekSerial;
    bool valid() =>
        !_released && state.error == null && serial == _seekSerial && current();
    if (!await result || !valid()) return;
    publish(state.position);
    if (resume != null && valid() && revision == intentRevision()) {
      await resume();
    }
  }

  Future<bool> selectAudio(int index) async =>
      await _call<bool>('audio', {'index': index}) == true;

  Future<void> setFit(String fit) async {
    _fit = fit;
    await _call<bool>('fit', {'fit': fit});
  }

  /// 查询原生画中画协调器当前状态；原生会按需创建协调器。
  Future<Map<Object?, Object?>> queryPipState() async {
    if (_released || input.audioOnly) return const {};
    final raw = await _call<Map<Object?, Object?>>('pipState');
    if (raw == null || _released) return const {};
    _applyPipSnapshot(raw);
    _changes.add('pip');
    return raw;
  }

  /// 只代表原生受理了启动请求，不等于已经进入画中画。
  Future<bool> startPip() async {
    if (_released || input.audioOnly) return false;
    state
      ..lastPipErrorCode = null
      ..lastPipErrorMessage = null;
    final accepted = await _call<bool>('pipStart') == true;
    if (accepted &&
        !_released &&
        !state.pipActive &&
        !state.pipRequested) {
      state
        ..pipRequested = true
        ..pipState = 'requested';
      _changes.add('pip');
    }
    return accepted;
  }

  Future<bool> stopPip() async {
    if (_released) return false;
    return await _call<bool>('pipStop') == true;
  }

  /// 只确认仍等待中的原生恢复请求；原生还会按请求编号与界面可见性复核。
  Future<bool> confirmPipRestore(
    int requestId, {
    required bool restored,
  }) async {
    if (_released || requestId <= 0 || state.pipRestoreRequestId != requestId) {
      return false;
    }
    var accepted = false;
    try {
      accepted = await _call<bool>('pipRestoreResult', {
        'requestId': requestId,
        'restored': restored,
      }) == true;
      return accepted;
    } on Object {
      return false;
    } finally {
      if (!_released && state.pipRestoreRequestId == requestId) {
        _pipRestoreRejected = !accepted || !restored;
        state.pipRestoreRequestId = null;
      }
    }
  }

  Future<IosPlaybackHealth> playbackHealth() async {
    final snapshot = await _call<Map>('playbackHealth');
    return (
      position: _ms(snapshot?['position']) ?? state.position,
      playing: snapshot?['playing'] == true,
      waiting: snapshot?['waiting'] == true,
      ready: snapshot?['ready'] == true &&
          (input.audioOnly || snapshot?['layerReady'] == true),
      failed: _released || state.error != null ||
          snapshot == null || snapshot['failed'] == true,
    );
  }

  Future<Map?> performance() => _call<Map>('performance');

  Future<Map<Object?, Object?>> evidence() async {
    _check();
    final result = await _call<Map<Object?, Object?>>('evidence');
    _check();
    return result ?? const {};
  }

  /// Idempotent. Sends the native release first, cancels every pending wait,
  /// and returns the same future to later callers so a new open can await the
  /// old native session before starting.
  Future<void> release() {
    if (_released) return _releasing ?? Future<void>.value();
    _released = true;
    _clearSegmentFailure();
    state
      ..playing = false
      ..buffering = false
      ..pipAvailable = false
      ..pipPossible = false
      ..pipActive = false
      ..pipRequested = false
      ..pipState = 'idle'
      ..pipConflict = false
      ..pipClosed = false
      ..pipRestoreRequestId = null
      ..lastPipErrorCode = null
      ..lastPipErrorMessage = null
      ..error = null
      // open 先释放再抛出。仅保留枚举和数字状态码供控制器区分取流和格式失败。
      ..audioTracks = const [];
    if (!_cancelled.isCompleted) _cancelled.complete();
    if (!_created.isCompleted) _created.complete(null);
    final future = _releaseNative();
    _releasing = future;
    return future;
  }

  Future<void> _releaseNative() {
    final pending = _nativeRelease;
    if (pending != null) return pending;
    final future = _performRelease();
    _nativeRelease = future;
    return future;
  }

  Future<void> _performRelease() async {
    // Start native release and input disposal together, before waiting on
    // Dart-side cleanup, so they never serialize behind a slow subscription.
    final native = () async {
      try {
        await _invoke<void>('release', const {})
            .timeout(const Duration(seconds: 5));
      } on Object {
        // The native side also releases when its platform view is disposed.
      }
    }();
    final dispose = () async {
      try {
        await input.dispose();
      } on Object {
        // Input cleanup failure must not block native release.
      }
    }();
    try {
      await _failuresSubscription?.cancel();
    } on Object {
      // Ignore cleanup errors after the session is already released.
    } finally {
      _failuresSubscription = null;
    }
    try {
      await _subscription?.cancel();
    } on Object {
      // Ignore cleanup errors after the session is already released.
    } finally {
      _subscription = null;
    }
    try {
      await _changes.close();
    } on Object {
      // The changes stream may already be closed.
    }
    await Future.wait([native, dispose]);
  }
}
