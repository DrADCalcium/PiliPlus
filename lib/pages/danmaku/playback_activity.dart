/// Applies visibility and playback changes to the animation controller.
/// A hidden layer drops old items so they cannot reappear at an obsolete time.
final class DanmakuPlaybackActivity {
  DanmakuPlaybackActivity({
    required this.pause,
    required this.resume,
    required this.clear,
    required this.suspendCursor,
  });

  final void Function() pause;
  final void Function() resume;
  final void Function() clear;
  final void Function() suspendCursor;
  bool? _visible;
  bool? _running;
  bool get running => _running == true;

  void update({
    required bool visible,
    required bool playing,
    required bool buffering,
    required bool seeking,
  }) {
    final running = visible && playing && !buffering && !seeking;
    if (!running) suspendCursor();
    if (_running != running) {
      if (running) {
        resume();
      } else {
        pause();
      }
    }
    if (!visible && _visible != false) clear();
    _visible = visible;
    _running = running;
  }
}
