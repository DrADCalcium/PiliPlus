/// Maps AVPlayer's periodic media times to the 100 ms buckets used by
/// PlDanmakuController. An explicit seek starts a new window, even if small.
final class DanmakuPlaybackCursor {
  int? _last;
  int? _seek;
  int? _session;

  void reset() => _last = null;

  void advance({
    required int milliseconds,
    required int session,
    required int seek,
    required bool fillGaps,
    required void Function(int) emit,
  }) {
    if (milliseconds < 0) return;
    final now = milliseconds ~/ 100 * 100;
    final previous = _last;
    final continuous = _session == session && _seek == seek;
    if (continuous && now == previous) return;

    var start = now;
    if (fillGaps) {
      // A delayed clock sample must not replay an already visited bucket.
      // Larger backwards jumps can come from automatic repeat.
      if (continuous &&
          previous != null &&
          now < previous &&
          previous - now <= 500) {
        return;
      }
      if (continuous &&
          previous != null &&
          now > previous &&
          now - previous <= 500) {
        start = previous + 100;
      } else if (_session == null && now <= 300 && seek == 0) {
        start = 0;
      }
    }
    _last = now;
    _session = session;
    _seek = seek;
    for (var time = start; time <= now; time += 100) {
      emit(time);
    }
  }
}
