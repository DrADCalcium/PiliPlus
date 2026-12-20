import 'dart:async';

import 'package:flutter/foundation.dart';

/// Position events come from the active engine, including AVPlayer sessions
/// that have no media_kit Player. Only one preview may be armed at a time.
class SegmentPreview {
  SegmentPreview({
    required this.listen,
    required this.unlisten,
    required this.seek,
    required this.resume,
    required this.valid,
  });

  final void Function(ValueChanged<Duration>) listen;
  final void Function(ValueChanged<Duration>) unlisten;
  final Future<void> Function(Duration) seek;
  final Future<void> Function() resume;
  final bool Function() valid;
  int _revision = 0;
  Timer? _timer;
  ValueChanged<Duration>? _callback;

  void cancel() {
    ++_revision;
    _timer?.cancel();
    _timer = null;
    final callback = _callback;
    _callback = null;
    if (callback != null) unlisten(callback);
  }

  Future<void> start(double from, double to) async {
    cancel();
    if (!valid() || !from.isFinite || !to.isFinite || from < 0 || to < from) {
      return;
    }
    final start = Duration(milliseconds: (from * 1000).round());
    final end = Duration(milliseconds: (to * 1000).round());
    final revision = _revision;
    final playFrom = start.inMilliseconds > 2000
        ? start - const Duration(seconds: 2)
        : Duration.zero;
    await seek(start == Duration.zero ? end : playFrom);
    if (revision != _revision || !valid()) return;
    if (start > Duration.zero && end > start) {
      void tick(Duration pos) {
        if (revision != _revision) return;
        if (!valid() || pos < playFrom - const Duration(seconds: 1)) {
          cancel();
        } else if (pos >= start) {
          cancel();
          if (pos < end) unawaited(seek(end));
        }
      }

      _callback = tick;
      _timer = Timer(const Duration(seconds: 10), cancel);
      listen(tick);
    }
    if (revision == _revision && valid()) await resume();
  }
}
