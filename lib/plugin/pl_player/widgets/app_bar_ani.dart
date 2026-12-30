import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:material_ui/material_ui.dart';

/// The original pair of sliding bars, shared by the player and the iOS
/// playback test host. Clip the translated children at the video bounds.
class PlayerControlBars extends StatelessWidget {
  const PlayerControlBars({
    super.key,
    required this.controller,
    required this.isFullScreen,
    required this.removeSafeArea,
    this.useBottomSafeArea = false,
    required this.header,
    required this.bottom,
  });

  static const duration = Duration(milliseconds: 100);

  final AnimationController controller;
  final bool isFullScreen;
  final bool removeSafeArea;
  final bool useBottomSafeArea;
  final Widget header;
  final Widget bottom;

  @override
  Widget build(BuildContext context) {
    final bottomInset = useBottomSafeArea && isFullScreen && !removeSafeArea
        ? MediaQuery.viewPaddingOf(context).bottom
        : 0.0;
    return Positioned.fill(
      top: -1,
      bottom: bottomInset > 0 ? 0 : -1,
      child: ClipRect(
        child: RepaintBoundary(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              AppBarAni(
                isTop: true,
                controller: controller,
                isFullScreen: isFullScreen,
                removeSafeArea: removeSafeArea,
                child: header,
              ),
              AppBarAni(
                isTop: false,
                controller: controller,
                isFullScreen: isFullScreen,
                removeSafeArea: removeSafeArea,
                child: useBottomSafeArea
                    ? Padding(
                        padding: EdgeInsets.only(bottom: bottomInset),
                        child: bottom,
                      )
                    : bottom,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AppBarAni extends StatelessWidget {
  const AppBarAni({
    super.key,
    required this.child,
    required this.controller,
    required this.isTop,
    required this.isFullScreen,
    required this.removeSafeArea,
  });

  final Widget child;
  final AnimationController controller;
  final bool isTop;
  final bool isFullScreen;
  final bool removeSafeArea;

  static final _topPos = Tween<Offset>(
    begin: const Offset(0.0, -1.0),
    end: Offset.zero,
  );

  static const _topDecoration = LinearGradient(
    begin: Alignment.bottomCenter,
    end: Alignment.topCenter,
    colors: <Color>[
      Colors.transparent,
      Color(0xBF000000),
    ],
    tileMode: TileMode.mirror,
  );

  static final _bottomPos = Tween<Offset>(
    begin: const Offset(0, 1.2),
    end: Offset.zero,
  );

  static const _bottomDecoration = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[
      Colors.transparent,
      Color(0xBF000000),
    ],
    tileMode: TileMode.mirror,
  );

  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: controller.drive(isTop ? _topPos : _bottomPos),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: isTop ? _topDecoration : _bottomDecoration,
        ),
        child: removeSafeArea
            ? child
            : ViewSafeArea(
                left: isFullScreen,
                right: isFullScreen,
                child: child,
              ),
      ),
    );
  }
}
