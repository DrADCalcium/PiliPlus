import 'package:PiliPlus/plugin/pl_player/ios_native/options.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/app_bar_ani.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/common_btn.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/play_pause_btn.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Engine implements PlayPauseController {
  _Engine(this.enginePlaying);

  @override
  bool enginePlaying;

  final listeners = <ValueChanged<PlayerStatus>>{};
  int taps = 0;

  @override
  void addEngineStatusListener(ValueChanged<PlayerStatus> listener) {
    listeners.add(listener);
  }

  @override
  void removeEngineStatusListener(ValueChanged<PlayerStatus> listener) {
    listeners.remove(listener);
  }

  void report(PlayerStatus status) {
    enginePlaying = status.isPlaying;
    for (final notify in listeners) {
      notify(status);
    }
  }

  @override
  Future<void> onDoubleTapCenter() async {
    taps++;
    report(enginePlaying ? PlayerStatus.paused : PlayerStatus.playing);
  }
}

void main() {
  test('Flutter UI is opt-in on iOS and never installs the UIKit HUD', () {
    expect(IosPlayerOptions.resolve('flutter', false), IosPlayerStage.legacy);
    expect(IosPlayerOptions.resolve('', true), IosPlayerStage.legacy);
    final ui = IosPlayerOptions(IosPlayerOptions.resolve('flutter', true));
    expect(ui.reuseFlutterControls, isTrue);
    expect(ui.useControls, isFalse);
    expect(ui.useOverlays, isFalse);
    expect(ui.separatePlayerGain && ui.allowSystemCapture, isTrue);
    expect(
      ui.preferSystemHdr && ui.preferSystemSdr && ui.preferCachedHdr,
      isTrue,
    );
    expect(ui.useNativeMpv && ui.includeLive && ui.nativeGeometry, isTrue);
    for (final stage in IosPlayerStage.values.where(
      (s) => s != IosPlayerStage.flutter,
    )) {
      final previous = IosPlayerOptions(stage);
      expect(previous.reuseFlutterControls, isFalse);
      expect(previous.useControls, stage == IosPlayerStage.native);
      expect(
        previous.useOverlays,
        stage == IosPlayerStage.native || stage == IosPlayerStage.overlays,
      );
      expect(previous.allowSystemCapture, previous.useControls);
      expect(previous.separatePlayerGain, previous.useControls);
    }
  });

  test('changing controls preserves native routing and all media opt-outs', () {
    for (var mask = 0; mask < 256; ++mask) {
      bool enabled(int bit) => (mask & (1 << bit)) != 0;
      List<bool> routes(IosPlayerStage stage) {
        final p = IosPlayerOptions(
          stage,
          system: enabled(0),
          swiftTransport: enabled(1),
          mpv: enabled(2),
          sdr: enabled(3),
          live: enabled(4),
          systemSdr: enabled(5),
          cache: enabled(6),
          strict: enabled(7),
        );
        return [
          p.preferSystemHdr,
          p.useSwiftDash,
          p.useNativeMpv,
          p.nativeGeometry,
          p.preferSystemSdr,
          p.preferCachedHdr,
          p.includeSdr,
          p.includeLive,
          p.keepHdrTrack,
          p.separatePlayerGain,
          p.allowSystemCapture,
        ];
      }

      expect(
        routes(IosPlayerStage.flutter),
        routes(IosPlayerStage.native),
        reason: 'media options mask $mask',
      );
    }
  });

  testWidgets(
    'bar motion, hit testing, safe area and reversal stay in Flutter',
    (tester) async {
      final motion = AnimationController(
        vsync: tester,
        duration: PlayerControlBars.duration,
      );
      addTearDown(motion.dispose);
      var taps = 0;
      const top = Key('header');
      const bottom = Key('bottom');
      Future<void> show(bool full) => tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(
              viewPadding: EdgeInsets.only(left: 21, right: 17),
            ),
            child: Center(
              child: SizedBox(
                width: 320,
                height: 192,
                child: Stack(
                  children: [
                    PlayerControlBars(
                      controller: motion,
                      isFullScreen: full,
                      removeSafeArea: false,
                      header: const SizedBox(
                        key: top,
                        width: double.infinity,
                        height: 40,
                      ),
                      bottom: Row(
                        children: [
                          ComBtn(
                            key: bottom,
                            icon: const Icon(Icons.fullscreen),
                            onTap: () => taps++,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      double y(Key key) => tester.getTopLeft(find.byKey(key)).dy;
      await show(false);
      final startTop = y(top);
      final startBottom = y(bottom);
      expect(find.byKey(bottom).hitTestable(), findsNothing);
      motion.forward();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(y(top) - startTop, closeTo(20, .01));
      expect(y(bottom) - startBottom, closeTo(-20.4, .01));
      motion.reverse();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(y(top), closeTo(startTop, .01));
      expect(y(bottom), closeTo(startBottom, .01));
      motion.forward();
      await tester.pumpAndSettle();
      expect(y(top) - startTop, closeTo(40, .01));
      expect(y(bottom) - startBottom, closeTo(-40.8, .01));
      expect(tester.getSize(find.byKey(top)).width, 320);
      final left = tester.getTopLeft(find.byKey(bottom)).dx;
      await show(true);
      expect(tester.getSize(find.byKey(top)).width, 282);
      expect(tester.getTopLeft(find.byKey(bottom)).dx, left + 21);
      await tester.tap(find.byKey(bottom));
      expect(taps, 1);
    },
  );

  testWidgets(
    'original play button follows engine events and detaches on replacement',
    (tester) async {
      final a = _Engine(false);
      final b = _Engine(true);
      Future<void> show(_Engine engine) => tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: PlayOrPauseButton(plPlayerController: engine)),
        ),
      );
      double progress() =>
          tester.widget<AnimatedIcon>(find.byType(AnimatedIcon)).progress.value;
      await show(a);
      expect(progress(), 0);
      await tester.tap(find.byType(PlayOrPauseButton));
      expect(a.taps, 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(progress(), closeTo(.5, .01));
      a.report(PlayerStatus.paused);
      await tester.pumpAndSettle();
      expect(progress(), 0);
      await show(b);
      expect(a.listeners, isEmpty);
      expect(b.listeners, hasLength(1));
      await tester.pumpAndSettle();
      expect(progress(), 1);
      a.report(PlayerStatus.paused);
      await tester.pumpAndSettle();
      expect(progress(), 1);
      b.report(PlayerStatus.completed);
      await tester.pumpAndSettle();
      expect(progress(), 0);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(b.listeners, isEmpty);
    },
  );
}
