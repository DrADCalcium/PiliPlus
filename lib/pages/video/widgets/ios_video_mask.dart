import 'package:material_ui/material_ui.dart';

/// Leave only a near-black corner for Core Animation to composite while
/// waiting for the first Metal presentation. Keep the picture area opaque.
class IosVideoMask extends StatelessWidget {
  const IosVideoMask({super.key});

  @override
  Widget build(BuildContext context) => const Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: Color(0xFE000000)),
      Positioned.fill(right: 1, child: ColoredBox(color: Colors.black)),
      Positioned(
        right: 0,
        width: 1,
        top: 1,
        bottom: 0,
        child: ColoredBox(color: Colors.black),
      ),
      Center(child: CircularProgressIndicator()),
    ],
  );
}
