/// Dispatches each elapsed media-time bucket once, even with sparse ticks.
final class DanmakuBucketCursor {
  static const bucketMillis = 100;
  static const maxLagMillis = 800;

  int? _lastBucket;
  final Set<int> _waiting = {};
  bool _skipElapsed = false;

  void reset() {
    _lastBucket = null;
    _waiting.clear();
    _skipElapsed = false;
  }

  /// Skip the time spent hidden or inactive without replaying the last bucket.
  void suspend() {
    _waiting.clear();
    _skipElapsed = true;
  }

  /// [visit] returns false if the bucket's data is still being loaded.
  void advance(int milliseconds, bool Function(int bucket) visit) {
    if (milliseconds < 0) return;
    final current = milliseconds ~/ bucketMillis;
    final last = _lastBucket;
    if (last != null && current < last) return;

    // A large clock discontinuity should not dump old comments on screen.
    final oldest = current - maxLagMillis ~/ bucketMillis;
    final skipElapsed = _skipElapsed || (last != null && last < oldest);
    if (skipElapsed) _waiting.clear();
    _waiting.removeWhere((bucket) => bucket < oldest);
    _waiting.removeWhere(visit);
    _skipElapsed = false;
    _lastBucket = current;
    if (current == last) return;
    final first = last == null || skipElapsed ? current : last + 1;
    for (var bucket = first; bucket <= current; bucket++) {
      if (!visit(bucket)) _waiting.add(bucket);
    }
  }
}
