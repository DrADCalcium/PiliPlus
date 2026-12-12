import 'dart:ui' show ViewFocusEvent, ViewFocusState;

import 'package:PiliPlus/common/widgets/flutter/text_field/controller.dart';
import 'package:PiliPlus/common/widgets/flutter/text_field/text_field.dart';
import 'package:PiliPlus/pages/common/publish/publish_route.dart';
import 'package:PiliPlus/utils/desktop/player_ime.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const channel = MethodChannel('piliplus/player_ime');
  final calls = <String>[];
  late GlobalKey<NavigatorState> navigator;
  late bool enabled;

  Future<void> openPlayer(
    WidgetTester tester,
    String name, {
    bool resumed = true,
  }) async {
    if (resumed) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    } else {
      tester.binding.resetInternalState();
    }
    navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        navigatorObservers: [PlayerImeObserver(() => enabled)],
        home: const SizedBox(),
        routes: {name: (_) => const Scaffold(body: TextField())},
      ),
    );
    navigator.currentState!.pushNamed(name);
    await tester.pumpAndSettle();
  }

  Future<void> openInput(WidgetTester tester, {bool danmaku = true}) async {
    navigator.currentState!.push(
      PublishRoute<void>(
        settings: danmaku ? const DanmakuRouteSettings() : null,
        pageBuilder: (context, animation, secondaryAnimation) => Material(
          child: TextField(onSubmitted: (_) => Navigator.pop(context)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pop(WidgetTester tester) async {
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
  }

  setUp(() {
    enabled = true;
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return true;
        });
  });

  for (final name in ['/videoV', '/liveRoom']) {
    testWidgets('$name switches on focus, submission, dismissal and exit', (
      tester,
    ) async {
      await openPlayer(tester, name);
      await openInput(tester);
      expect(calls, ['english']);
      await tester.enterText(find.byType(TextField).last, '弹幕');
      expect(calls, ['english', 'chinese']);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(calls.last, 'english');
      await openInput(tester);
      await tester.showKeyboard(find.byType(TextField).last);
      await pop(tester);
      await pop(tester);
      expect(calls, [
        'english',
        'chinese',
        'english',
        'chinese',
        'english',
        'restore',
      ]);
    });
  }

  testWidgets('ordinary text fields and comments keep the original mode', (
    tester,
  ) async {
    await openPlayer(tester, '/videoV');
    await tester.showKeyboard(find.byType(TextField));
    expect(calls, ['english', 'restore']);
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pumpAndSettle();
    await openInput(tester, danmaku: false);
    await tester.showKeyboard(find.byType(TextField).last);
    expect(calls, ['english', 'restore', 'english', 'restore']);
    enabled = false;
    await pop(tester);
    await pop(tester);
    expect(calls.last, 'restore');
  });

  testWidgets('background navigation waits for the window to resume', (
    tester,
  ) async {
    await openPlayer(tester, '/liveRoom');
    final controller = RichTextEditingController();
    addTearDown(controller.dispose);
    navigator.currentState!.push(
      PublishRoute<void>(
        settings: const DanmakuRouteSettings(),
        pageBuilder: (context, animation, secondaryAnimation) => Material(
          child: RichTextField(controller: controller, autofocus: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await pop(tester);
    expect(calls, ['english', 'chinese']);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(calls.last, 'english');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await pop(tester);
    expect(calls.last, 'english');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(calls, ['english', 'chinese', 'english', 'restore']);
  });

  testWidgets('Windows can switch before the first lifecycle message', (
    tester,
  ) async {
    void setFocus(ViewFocusState state) {
      tester.binding.platformDispatcher.onViewFocusChange!(
        ViewFocusEvent(
          viewId: tester.view.viewId,
          state: state,
          direction: .undefined,
        ),
      );
    }

    await openPlayer(tester, '/videoV', resumed: false);
    expect(tester.binding.lifecycleState, isNull);
    await openInput(tester);
    await tester.showKeyboard(find.byType(TextField).last);
    expect(calls, ['english', 'chinese']);
    setFocus(.unfocused);
    await pop(tester);
    expect(calls, ['english', 'chinese']);
    setFocus(.focused);
    await pop(tester);
    expect(calls, ['english', 'chinese', 'english', 'restore']);
  });

  testWidgets('rejected requests do not suppress the next player switch', (
    tester,
  ) async {
    var ready = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return ready;
        });
    await openPlayer(tester, '/liveRoom');
    expect(calls, contains('english'));
    calls.clear();
    ready = true;
    navigator.currentState!.pushNamed('/liveRoom');
    await tester.pumpAndSettle();
    expect(calls, ['english']);
    await pop(tester);
    await pop(tester);
    expect(calls, ['english', 'restore']);
  });

  testWidgets('disabled setting never calls the platform', (tester) async {
    enabled = false;
    await openPlayer(tester, '/liveRoom');
    await openInput(tester);
    await tester.showKeyboard(find.byType(TextField).last);
    await pop(tester);
    await pop(tester);
    expect(calls, isEmpty);
  });
}
