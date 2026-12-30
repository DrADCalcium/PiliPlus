import 'package:PiliPlus/common/widgets/progress_bar/audio_video_progress_bar.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/pages/video/widgets/split_video_player.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/app_bar_ani.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'split video fills the iOS fullscreen body and only controls avoid the inset',
    (tester) async {
      final motion = AnimationController(
        vsync: tester,
        duration: PlayerControlBars.duration,
      );
      addTearDown(motion.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const surface = Key('video');
      const button = Key('button');
      var taps = 0;
      final ios = defaultTargetPlatform == TargetPlatform.iOS;

      Future<void> show(
        Size size, {
        bool full = true,
        bool removeSafeArea = false,
        EdgeInsets insets = const EdgeInsets.only(bottom: 21),
      }) async {
        await tester.binding.setSurfaceSize(size);
        final padding = removeSafeArea ? EdgeInsets.zero : insets;
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: MediaQueryData(size: size, viewPadding: insets),
              child: SimpleScaffold(
                appBar: SizedBox(height: padding.top),
                body: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    buildSplitVideoPlayer(
                      width: full ? size.width : 320,
                      screenHeight: size.height,
                      padding: padding,
                      isFullScreen: full,
                      builder: ({required width, required height}) => Stack(
                        children: [
                          SizedBox(key: surface, width: width, height: height),
                          PlayerControlBars(
                            controller: motion,
                            isFullScreen: full,
                            removeSafeArea: removeSafeArea,
                            useBottomSafeArea: ios,
                            header: const SizedBox(height: 40),
                            bottom: GestureDetector(
                              key: button,
                              behavior: HitTestBehavior.opaque,
                              onTap: () => taps++,
                              child: const SizedBox(width: 44, height: 44),
                            ),
                          ),
                          const Positioned(
                            left: 0,
                            right: 0,
                            bottom: -2.2,
                            child: ProgressBar(
                              progress: 2,
                              total: 10,
                              barHeight: 3.5,
                              thumbRadius: 2.5,
                              baseBarColor: Colors.grey,
                              progressBarColor: Colors.white,
                              bufferedBarColor: Colors.grey,
                              thumbColor: Colors.white,
                              thumbGlowColor: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      const landscape = Size(1000, 695);
      await show(landscape);
      final edge = ios ? 695.0 : 674.0;
      expect(tester.getRect(find.byKey(surface)).bottom, edge);
      expect(
        tester.getRect(find.byType(ProgressBar)).contains(Offset(500, edge)),
        isTrue,
      );
      expect(find.byKey(button).hitTestable(), findsNothing);
      motion.forward();
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(button)).bottom, ios ? 674 : 675);
      await tester.tap(find.byKey(button));
      expect(taps, 1);

      await show(
        const Size(900, 840),
        insets: const EdgeInsets.only(top: 24, bottom: 20),
      );
      expect(
        tester.getRect(find.byKey(surface)),
        Rect.fromLTRB(0, 24, 900, ios ? 840 : 820),
      );
      expect(tester.getRect(find.byKey(button)).bottom, ios ? 820 : 821);
      // Exercise the bars with portrait metrics, then rotate back while open.
      await show(
        const Size(695, 1000),
        insets: const EdgeInsets.only(top: 24, bottom: 20),
      );
      expect(tester.getRect(find.byKey(button)).bottom, ios ? 980 : 981);
      await show(landscape);
      expect(tester.getRect(find.byKey(surface)).bottom, edge);
      expect(tester.getRect(find.byKey(button)).bottom, ios ? 674 : 675);
      motion.reverse();
      await tester.pumpAndSettle();
      expect(find.byKey(button).hitTestable(), findsNothing);
      motion.forward();
      await tester.pumpAndSettle();

      await show(landscape, full: false);
      expect(tester.getSize(find.byKey(surface)), const Size(320, 674));
      expect(tester.getRect(find.byKey(button)).bottom, 675);
      await show(landscape, removeSafeArea: true);
      expect(tester.getSize(find.byKey(surface)), landscape);
      expect(tester.getRect(find.byKey(button)).bottom, 696);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
}
