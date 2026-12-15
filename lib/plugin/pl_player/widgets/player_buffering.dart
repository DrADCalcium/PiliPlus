import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:material_ui/material_ui.dart';

class PlayerBuffering extends StatelessWidget {
  const PlayerBuffering({super.key, this.buffered, this.onTap});

  /// Null shows the animation alone while the playback source is opening.
  final int? buffered;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final seconds = buffered;
    return Center(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [Colors.black26, Colors.transparent],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                Assets.buffering,
                height: 25,
                cacheHeight: 25.cacheSize(context),
                semanticLabel: '加载中',
                color: Colors.white,
              ),
              if (seconds != null)
                Text(
                  seconds == 0
                      ? '加载中...'
                      : DurationUtils.formatDuration(seconds),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
