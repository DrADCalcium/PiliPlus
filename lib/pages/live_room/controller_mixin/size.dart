part of 'package:PiliPlus/pages/live_room/controller.dart';

mixin _LiveSizeMixin on GetxController, _LiveDataMixin {
  StreamSubscription<int>? _outputEpochSub;
  StreamSubscription? _sizeSub;
  StreamSubscription? _systemSizeSub;
  Object? _sizePlayer;
  Object? _sizeSystem;
  int _lastVideoWidth = 0;
  int _lastVideoHeight = 0;

  void _applyLiveVideoSize(int width, int height) {
    if (isClosed || width <= 0 || height <= 0) return;
    final changed = width != _lastVideoWidth || height != _lastVideoHeight;
    _lastVideoWidth = width;
    _lastVideoHeight = height;
    final isVertical = height > width;
    if (isPortrait.value != isVertical) {
      isPortrait.value = isVertical;
    }
    if (plPlayerController.isVertical != isVertical) {
      plPlayerController.isVertical = isVertical;
    }
    if (changed) {
      plPlayerController
        ..width = width
        ..height = height;
    }
  }

  void _onSizeChanged((int, int) value) {
    _applyLiveVideoSize(value.$1, value.$2);
  }

  void _syncLiveVideoSize() {
    if (isClosed) return;
    final system = plPlayerController.systemFor(videoOwner);
    if (system != null) {
      if (system.state.width > 0 && system.state.height > 0) {
        _applyLiveVideoSize(system.state.width, system.state.height);
      }
      return;
    }
    if (avPlayerOnly) return;
    final player = plPlayerController.videoPlayerController;
    if (player != null) {
      final state = player.state;
      if (state.width > 0 && state.height > 0) {
        _applyLiveVideoSize(state.width, state.height);
      }
      return;
    }
    final width = plPlayerController.width;
    final height = plPlayerController.height;
    if (width != null && height != null) {
      _applyLiveVideoSize(width, height);
    }
  }

  void _bindLiveSizeSources() {
    if (isClosed) return;
    final player = avPlayerOnly
        ? null
        : plPlayerController.videoPlayerController;
    if (!identical(player, _sizePlayer)) {
      _sizeSub?.cancel();
      _sizeSub = null;
      _sizePlayer = player;
      if (player != null) {
        _sizeSub = player.stream.size.listen((value) {
          if (isClosed ||
              !identical(_sizePlayer, player) ||
              !identical(plPlayerController.videoPlayerController, player) ||
              plPlayerController.systemSession != null) {
            return;
          }
          _onSizeChanged(value);
        });
      }
    }
    final system = plPlayerController.systemFor(videoOwner);
    if (!identical(system, _sizeSystem)) {
      _systemSizeSub?.cancel();
      _systemSizeSub = null;
      _sizeSystem = system;
      if (system != null) {
        _systemSizeSub = system.changes.listen((name) {
          if (isClosed ||
              !identical(_sizeSystem, system) ||
              !identical(plPlayerController.systemFor(videoOwner), system) ||
              (name != 'size' && name != 'ready')) {
            return;
          }
          _applyLiveVideoSize(system.state.width, system.state.height);
        });
      }
    }
    _syncLiveVideoSize();
  }

  void _startSizeSub() {
    if (isClosed) return;
    _stopSizeSub();
    late final StreamSubscription<int> sub;
    sub = plPlayerController.outputEpoch.listen((_) {
      if (isClosed || !identical(sub, _outputEpochSub)) return;
      _bindLiveSizeSources();
    });
    _outputEpochSub = sub;
    // AVPlayer is about to open. The previous session may still be attached
    // until the new output epoch, so don't read its dimensions here.
    if (!avPlayerOnly) _bindLiveSizeSources();
  }

  void _stopSizeSub() {
    _outputEpochSub?.cancel();
    _outputEpochSub = null;
    _sizeSub?.cancel();
    _sizeSub = null;
    _systemSizeSub?.cancel();
    _systemSizeSub = null;
    _sizePlayer = null;
    _sizeSystem = null;
    _lastVideoWidth = 0;
    _lastVideoHeight = 0;
  }

  @override
  void onClose() {
    _stopSizeSub();
    super.onClose();
  }
}
