import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:material_ui/material_ui.dart';

class PlayOrPauseButton extends StatefulWidget {
  final PlPlayerController plPlayerController;

  const PlayOrPauseButton({
    super.key,
    required this.plPlayerController,
  });

  @override
  PlayOrPauseButtonState createState() => PlayOrPauseButtonState();
}

class PlayOrPauseButtonState extends State<PlayOrPauseButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;
  late final ValueChanged<PlayerStatus> _statusListener;

  void _update(bool playing) {
    if (playing) {
      controller.forward();
    } else {
      controller.reverse();
    }
  }

  @override
  void initState() {
    super.initState();
    final ctr = widget.plPlayerController;
    controller = AnimationController(
      vsync: this,
      value: ctr.enginePlaying ? 1 : 0,
      duration: const Duration(milliseconds: 200),
    );
    // Use the controller's engine status listener for both mpv and AVPlayer:
    // a local verification session also drives it, while page business
    // listeners stay isolated from the sample.
    _statusListener = (status) => _update(status == PlayerStatus.playing);
    ctr.addEngineStatusListener(_statusListener);
  }

  @override
  void didUpdateWidget(PlayOrPauseButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final current = widget.plPlayerController;
    if (identical(oldWidget.plPlayerController, current)) return;
    oldWidget.plPlayerController.removeEngineStatusListener(_statusListener);
    current.addEngineStatusListener(_statusListener);
    _update(current.enginePlaying);
  }

  @override
  void dispose() {
    widget.plPlayerController.removeEngineStatusListener(_statusListener);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 42,
      height: 34,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.plPlayerController.onDoubleTapCenter,
        child: Center(
          child: AnimatedIcon(
            semanticLabel: widget.plPlayerController.enginePlaying
                ? '暂停'
                : '播放',
            progress: controller,
            icon: AnimatedIcons.play_pause,
            color: Colors.white,
            size: 20,
          ),
        ),
      ),
    );
  }
}
