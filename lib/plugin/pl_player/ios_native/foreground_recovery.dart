import 'dart:async';

/// A one-shot read of the engine, independent of queued Dart/KVO events.
typedef IosPlaybackHealth = ({
  Duration position,
  bool playing,
  bool waiting,
  bool ready,
  bool failed,
});

enum IosReturnAction { cancelled, healthy, reopen }

/// One trip away from an already presented video. The owner discards this
/// object when switching items, entering PiP or accepting a different intent.
final class IosForegroundRecovery {
  IosForegroundRecovery({
    required this.session,
    required this.position,
    required this.wantsPlay,
  });

  final int session;
  Duration position;
  bool wantsPlay;
  bool _backgrounded = false;
  bool _failed = false;
  int _revision = 0;
  Completer<void>? _wake;
  Timer? _timer;

  bool get failed => _failed;
  bool get backgrounded => _backgrounded;

  void leave({required bool hidden}) {
    invalidate();
    _backgrounded |= hidden;
  }

  void _signal() {
    _timer?.cancel();
    _timer = null;
    _wake?.complete();
    _wake = null;
  }

  /// Cancel pending native replies as well as the progress check. A quick
  /// second lock keeps its original position and any pending item failure.
  void invalidate() {
    ++_revision;
    _signal();
  }

  void fail() {
    _failed = true;
    _signal();
  }

  void remember(Duration current) {
    // A failed AVPlayerItem can transiently report zero. Explicit seeks to
    // the beginning are recorded by the caller before issuing the command.
    if (current > Duration.zero) position = current;
  }

  Future<void> _wait(Duration duration) {
    final wake = _wake = Completer<void>();
    _timer = Timer(duration, _signal);
    return wake.future;
  }

  /// Check once on return, then only while the resumed item needs proof of
  /// progress. Waiting for data is distinct from decoding advancing frames.
  Future<IosReturnAction> resume({
    required bool Function() current,
    required Future<IosPlaybackHealth> Function() read,
    required Future<bool> Function() activate,
    required Future<void> Function() play,
  }) async {
    invalidate();
    final revision = _revision;
    bool valid() => revision == _revision && current();
    if (!valid()) return .cancelled;
    IosPlaybackHealth? state;
    if (!_failed) {
      try {
        state = await read();
      } on Object {
        // The bridge may already have lost the session.
      }
      if (!valid()) return .cancelled;
      if (state != null) remember(state.position);
    }
    if (wantsPlay) {
      // Also check audio focus before authorizing autoplay on a new item.
      var granted = false;
      try {
        granted = await activate().timeout(const Duration(seconds: 5));
      } on Object {
        // An interruption or a denied audio session must not force playback.
      }
      if (!valid()) return .cancelled;
      if (!granted) wantsPlay = false;
    }
    if (_failed || state == null || state.failed) return .reopen;
    try {
      if (wantsPlay) {
        if (!state.playing && !state.waiting) await play();
        if (!valid()) return .cancelled;
      } else if (state.ready) {
        return .healthy;
      }

      final start = state.position;
      for (var pass = 0; pass < 2; pass++) {
        if (_failed) return .reopen;
        await _wait(Duration(seconds: pass == 0 ? 3 : 5));
        if (!valid()) return .cancelled;
        if (_failed) return .reopen;
        state = await read();
        if (!valid()) return .cancelled;
        if (_failed || state.failed) return .reopen;
        remember(state.position);
        final advancing =
            state.playing && !state.waiting && state.position > start;
        if (state.ready && (!wantsPlay || advancing)) {
          return .healthy;
        }
        // Give a genuinely buffering stream time to refill. A dead layer
        // or a stopped clock with no buffering needs just the first check.
        if (!state.waiting) break;
      }
      return .reopen;
    } on Object {
      return valid() ? .reopen : .cancelled;
    }
  }
}
