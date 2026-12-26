import 'dart:async';

import 'package:PiliPlus/common/widgets/route_aware_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/playback_route.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoRouteTransitionMixin;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

class _Video extends StatefulWidget {
  const _Video(this.label, this.log);

  final String label;
  final List<String> log;

  @override
  State<_Video> createState() => _VideoState();
}

class _VideoState extends State<_Video> with RouteAware, RouteAwareMixin {
  final route = IosPlaybackRoute(Get.routing.route!);

  @override
  void didPushNext() {
    if (route.cover()) widget.log.add('save ${widget.label}');
  }

  @override
  void didPopNext() {
    unawaited(
      route.resume(
        routeObserver.exitingTransition,
        () => widget.log.add('resume ${widget.label}'),
      ),
    );
  }

  @override
  void didPop() => route.dispose();

  @override
  void dispose() {
    route.dispose();
    widget.log.add('dispose ${widget.label}');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

// Force the same interactive transition GetPageRoute selects on iOS on all hosts.
class _IosDetailRoute extends GetPageRoute<void> {
  _IosDetailRoute(String label, List<String> log)
    : super(
        settings: RouteSettings(name: '/videoV', arguments: label),
        page: () => _Video(label, log),
      );
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => CupertinoRouteTransitionMixin.buildPageTransitions<void>(
    this,
    context,
    animation,
    secondaryAnimation,
    child,
  );
}

void main() {
  test('an outgoing AVPlayer cannot cancel the next owner during teardown', () {
    final a = Object();
    final b = Object();
    bool canCancel(Object owner, Object? opening, Object? system) =>
        IosPlaybackRoute.canCancel(
          owner: owner,
          openingOwner: opening,
          systemOwner: system,
        );
    expect(canCancel(b, a, b), isFalse);
    expect(canCancel(a, a, b), isTrue);
    expect(canCancel(b, null, b), isTrue);
    expect(canCancel(b, null, a), isFalse);
    expect(canCancel(a, null, null), isFalse);
  });

  Future<List<String>> mount(WidgetTester tester) async {
    final log = <String>[];
    Get.testMode = true;
    await tester.pumpWidget(
      GetMaterialApp(
        navigatorObservers: [routeObserver],
        initialRoute: '/',
        getPages: [
          GetPage(name: '/', page: () => const SizedBox.expand()),
          GetPage(
            name: '/videoV',
            page: () => _Video(Get.arguments as String, log),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    return log;
  }

  Future<void> push(WidgetTester tester, String label) async {
    Get.toNamed('/videoV', arguments: label, preventDuplicates: false);
    await tester.pumpAndSettle();
  }

  tearDown(Get.reset);

  testWidgets(
    'a redirected recommendation must finish exiting before restore',
    (tester) async {
      final log = await mount(tester);
      await push(tester, 'A');
      await push(tester, 'B');
      Get.offNamed('/videoV', arguments: 'C', preventDuplicates: false);
      await tester.pumpAndSettle();
      expect(log, ['save A', 'dispose B']);
      Get.back();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(log, ['save A', 'dispose B']);
      await tester.pumpAndSettle();
      expect(log, ['save A', 'dispose B', 'dispose C', 'resume A']);
    },
  );

  testWidgets('return from non-player detail page', (tester) async {
    final log = await mount(tester);
    await push(tester, 'A');
    Get.toNamed('/', preventDuplicates: false);
    await tester.pumpAndSettle();
    expect(log, ['save A']);
    Get.back();
    await tester.pumpAndSettle();
    expect(log, ['save A', 'resume A']);
  });

  testWidgets(
    'native interactive swipe cancellation, finish and repeated return',
    (tester) async {
      final log = await mount(tester);
      Future<void> open(String label) async {
        unawaited(Get.key.currentState!.push(_IosDetailRoute(label, log)));
        await tester.pumpAndSettle();
      }

      await open('A');
      for (final label in ['B', 'C', 'D']) {
        await open(label);
        final snapshot = List<String>.of(log);
        final nav = Get.key.currentState!;
        final touch = await tester.startGesture(const Offset(3, 215));
        await tester.pump();
        await touch.moveBy(const Offset(55, 0));
        await tester.pump(const Duration(milliseconds: 100));
        expect(nav.userGestureInProgress, isTrue);
        await touch.moveBy(const Offset(32, 0));
        await tester.pump(const Duration(milliseconds: 400));
        await touch.up();
        await tester.pumpAndSettle();
        expect(log, snapshot);
        expect(nav.userGestureInProgress, isFalse);
        final done = await tester.startGesture(const Offset(2, 211));
        await tester.pump();
        await done.moveBy(const Offset(65, 0));
        await tester.pump(const Duration(milliseconds: 110));
        await done.moveBy(const Offset(525, 0));
        await tester.pump(const Duration(milliseconds: 120));
        expect(nav.userGestureInProgress, isTrue);
        expect(log, snapshot);
        await done.up();
        await tester.pumpAndSettle();
        expect(log, [...snapshot, 'dispose $label', 'resume A']);
        expect(nav.userGestureInProgress, isFalse);
      }
    },
  );

  testWidgets('return waits for the previous native view to dispose', (
    tester,
  ) async {
    final log = await mount(tester);
    await push(tester, 'A');
    await push(tester, 'B');
    Get.back();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(log, ['save A']);
    await tester.pumpAndSettle();
    expect(log, ['save A', 'dispose B', 'resume A']);
  });

  testWidgets('a popup above the returning page does not strand its player', (
    tester,
  ) async {
    final log = await mount(tester);
    await push(tester, 'A');
    await push(tester, 'B');
    Get.back();
    await tester.pump();
    unawaited(
      Get.key.currentState!.push(
        RawDialogRoute<void>(pageBuilder: (_, _, _) => const SizedBox()),
      ),
    );
    await tester.pumpAndSettle();
    Get.back();
    await tester.pumpAndSettle();
    expect(log, ['save A', 'dispose B', 'resume A']);
  });

  testWidgets('a second push during return keeps the original snapshot', (
    tester,
  ) async {
    final log = await mount(tester);
    await push(tester, 'A');
    await push(tester, 'B');
    Get.back();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await push(tester, 'C');
    expect(log, ['save A', 'dispose B']);
    Get.back();
    await tester.pumpAndSettle();
    expect(log, ['save A', 'dispose B', 'dispose C', 'resume A']);
  });

  testWidgets('popping two levels never restarts the intermediate video', (
    tester,
  ) async {
    final log = await mount(tester);
    for (final name in ['A', 'B', 'C']) {
      await push(tester, name);
    }
    Get.back();
    await tester.pump();
    Get.back();
    await tester.pumpAndSettle();
    expect(log.where((e) => e.startsWith('resume')), ['resume A']);
    expect(log.last, 'resume A');
    expect(log, contains('dispose B'));
    expect(log, contains('dispose C'));
  });
}
