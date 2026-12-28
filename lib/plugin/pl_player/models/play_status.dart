enum PlayerStatus {
  completed,
  playing,
  paused,
  ;

  bool get isCompleted => this == PlayerStatus.completed;
  bool get isPlaying => this == PlayerStatus.playing;
  bool get isPaused => this == PlayerStatus.paused;
}

/// Engine-facing contract used by the same play button on every output.
abstract interface class PlayPauseController {
  bool get enginePlaying;
  Future<void> onDoubleTapCenter();
  void addEngineStatusListener(void Function(PlayerStatus) listener);
  void removeEngineStatusListener(void Function(PlayerStatus) listener);
}
