import 'package:PiliPlus/plugin/pl_player/widgets/player_buffering.dart';
import 'package:material_ui/material_ui.dart';

/// Leave only a near-black corner for Core Animation to composite while
/// waiting for the first Metal presentation. Keep the picture area opaque.
///
/// 当 [probe] 为 true 时，画面主体保持纯黑，只在四周最外一个物理像素留
/// 近黑合成边框，避免完整不透明合成，也绝不显示未校验的画面。
class IosVideoMask extends StatelessWidget {
  const IosVideoMask({super.key, this.probe = false, this.buffered});

  final bool probe;
  final int? buffered;

  @override
  Widget build(BuildContext context) {
    if (!probe) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFE000000)),
          const Positioned.fill(
            right: 1,
            child: ColoredBox(color: Colors.black),
          ),
          const Positioned(
            right: 0,
            width: 1,
            top: 1,
            bottom: 0,
            child: ColoredBox(color: Colors.black),
          ),
          PlayerBuffering(buffered: buffered),
        ],
      );
    }
    final devicePixelRatio =
        MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;
    final border = 1 / devicePixelRatio;
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xFE000000)),
        Positioned.fill(
          left: border,
          top: border,
          right: border,
          bottom: border,
          child: const ColoredBox(color: Colors.black),
        ),
        PlayerBuffering(buffered: buffered),
      ],
    );
  }
}
