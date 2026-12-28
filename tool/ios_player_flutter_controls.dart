// Simulator host for the app's real Flutter bars and play/pause button.
// Only the engine callbacks and the page-specific menu contents are supplied
// here, so the test target can run without login, Hive or the rest of the app.
import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/app_bar_ani.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/common_btn.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/play_pause_btn.dart';
import 'package:material_ui/material_ui.dart';

class SmokeControls extends StatefulWidget {
  const SmokeControls({
    required super.key,
    required this.playing,
    required this.changes,
    required this.play,
    required this.pause,
  });

  final bool Function() playing;
  final Stream<bool> changes;
  final Future<void> Function() play;
  final Future<void> Function() pause;

  @override
  SmokeControlsState createState() => SmokeControlsState();
}

class SmokeControlsState extends State<SmokeControls>
    with SingleTickerProviderStateMixin
    implements PlayPauseController {
  final _header = GlobalKey();
  final _button = GlobalKey<PlayOrPauseButtonState>();
  final _listeners = <ValueChanged<PlayerStatus>>{};
  late final _bars = AnimationController(
    vsync: this,
    duration: PlayerControlBars.duration,
  );
  late final StreamSubscription<bool> _changes;

  @override
  void initState() {
    super.initState();
    _changes = widget.changes.distinct().listen((playing) {
      for (final notify in _listeners) {
        notify(playing ? PlayerStatus.playing : PlayerStatus.paused);
      }
    });
  }

  @override
  bool get enginePlaying => widget.playing();

  @override
  Future<void> onDoubleTapCenter() =>
      enginePlaying ? widget.pause() : widget.play();

  @override
  void addEngineStatusListener(ValueChanged<PlayerStatus> listener) {
    _listeners.add(listener);
  }

  @override
  void removeEngineStatusListener(ValueChanged<PlayerStatus> listener) {
    _listeners.remove(listener);
  }

  @override
  void dispose() {
    _changes.cancel();
    _bars.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PlayerControlBars(
    controller: _bars,
    isFullScreen: false,
    removeSafeArea: false,
    header: ComBtn(key: _header, icon: const Icon(Icons.arrow_back)),
    bottom: PlayOrPauseButton(key: _button, plPlayerController: this),
  );

  Future<void> checkPlaying(bool value) async {
    for (var i = 0; i < 40; i++) {
      final icon = _button.currentState?.controller;
      if (mounted &&
          _listeners.length == 1 &&
          enginePlaying == value &&
          (value ? icon?.isCompleted : icon?.isDismissed) == true) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    throw StateError('Flutter play button did not reach playing=$value');
  }

  Future<void> checkMotion() async {
    final binding = WidgetsBinding.instance;
    double y(GlobalKey key) {
      final box = key.currentContext!.findRenderObject()! as RenderBox;
      return box.localToGlobal(Offset.zero).dy;
    }

    await checkPlaying(false);
    final top = y(_header);
    final bottom = y(_button);
    await _bars.forward().orCancel;
    await binding.endOfFrame;
    if ((y(_header) - top - 34).abs() > 0.1 ||
        (bottom - y(_button) - 40.8).abs() > 0.1) {
      throw StateError('Incorrect Flutter bar travel');
    }
    await _bars.reverse().orCancel;
    await binding.endOfFrame;
    if ((y(_header) - top).abs() > 0.1 || (y(_button) - bottom).abs() > 0.1) {
      throw StateError('Flutter bars failed to hide after reattachment');
    }
    await _bars.forward().orCancel;
  }
}
