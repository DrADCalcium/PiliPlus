import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/ios_native/menu.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/presentation.dart';
import 'package:PiliPlus/plugin/pl_player/models/bottom_control_type.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('piliplus/player-hud/23');
  final calls = <MethodCall>[];
  final replies = <Completer<Map>>[];
  late IosPresentation view;
  late IosMenu menu;
  Future<bool> open(List<IosMenuItem> items) => menu.show(
    '选项',
    items,
    accent: Colors.pink,
    background: Colors.white,
    foreground: Colors.black,
  );
  setUp(() {
    calls.clear();
    replies.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'panel') {
        final reply = Completer<Map>();
        replies.add(reply);
        return reply.future;
      }
      return true;
    });
    view = IosPresentation(
      engine: 10,
      viewport: 12,
      live: false,
      interactive: true,
      onAction: (_, _) => null,
    )..attach(23);
    menu = IosMenu(view);
  });
  tearDown(() {
    menu.dispose();
    view.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('bottom bar order uses all 14 actions at the 500 point breakpoint', () {
    for (final width in [499.0, 500.0, 501.0]) {
      for (final full in [false, true]) {
        final expanded = width >= 500 || full;
        final order = bottomControlOrder(
          file: false,
          season: true,
          chart: true,
          anime: true,
          chapters: true,
          fullScreen: full,
          desktopPip: false,
          width: width,
        );
        expect(order.left.map((e) => e.name), [
          'playOrPause',
          'time',
          'pre',
          'next',
        ]);
        expect(order.right.map((e) => e.name), [
          'dmChart',
          'superResolution',
          'viewPoints',
          'episode',
          if (expanded) 'fit',
          'aiTranslate',
          'subtitle',
          'speed',
          if (expanded) 'qa',
          'fullscreen',
        ]);
        if (expanded) {
          expect({
            ...order.left,
            ...order.right,
          }, BottomControlType.values.toSet());
        }
      }
    }
  });
  test('local playback and desktop PiP keep the original exclusions', () {
    final order = bottomControlOrder(
      file: true,
      season: false,
      chart: true,
      anime: false,
      chapters: false,
      fullScreen: false,
      desktopPip: true,
      width: 320,
    );
    expect(order.left.map((e) => e.name), [
      'playOrPause',
      'time',
      'pre',
      'next',
    ]);
    expect(order.right.map((e) => e.name), ['fit', 'subtitle', 'speed']);
  });
  test('central drags are immediate and an edge is reserved on all sides', () {
    var size = const Size(320, 192);
    final arena = IosPlayerGestureArena(() => size);
    bool accepts(int x, int y) => arena.isPointerAllowed(
      PointerDownEvent(position: Offset(x.toDouble(), y.toDouble())),
    );
    expect(accepts(25, 25), isTrue);
    expect(accepts(294, 167), isTrue);
    expect(accepts(24, 81), isFalse);
    expect(accepts(150, 19), isFalse);
    expect(accepts(296, 100), isFalse);
    expect(accepts(140, 168), isFalse);
    size = const Size(180, 300);
    expect(accepts(225, 98), isFalse);
    arena.dispose();
  });
  test('equivalent descriptors do not resend state on a rebuild', () {
    for (var i = 0; i < 5; i++) {
      view.set('controls', {
        'top': {
          'right': [iosButton('playOrPause', '播放', icon: Icons.play_arrow)],
        },
      });
    }
    expect(calls, hasLength(1));
    view.set('controls', {
      'top': {
        'right': [iosButton('playOrPause', '暂停', icon: Icons.pause)],
      },
    });
    expect(calls, hasLength(2));
  });
  test(
    'live notes detach on dismiss and ignore updates for a replaced panel',
    () async {
      final speed = ValueNotifier<String?>(null);
      final pending = open([IosMenuItem('CDN', liveNote: speed)]);
      speed.value = '2 MB/s';
      expect(calls.last.method, 'panelNote');
      expect(calls.last.arguments, {
        'request': 1,
        'index': 0,
        'note': '2 MB/s',
      });
      menu.close();
      speed.value = '4 MB/s';
      expect(calls.last.method, 'closePanel');
      replies.single.complete({'index': 0});
      expect(await pending, isFalse);
      speed.dispose();
    },
  );

  test('a stale sheet or a disabled row cannot dispatch an action', () async {
    var tapped = 0;
    final first = open([IosMenuItem('选集', tap: () => tapped++)]);
    final second = open([
      IosMenuItem('不可用', enabled: false, tap: () => tapped++),
    ]);
    replies[0].complete({'index': 0});
    expect(await first, isFalse);
    expect(menu.shown, isTrue);
    replies[1].complete({'index': 0});
    expect(await second, isFalse);
    expect(tapped, 0);
    expect(menu.shown, isFalse);
  });
  test(
    'the correct slider commits once and a long press only calls hold',
    () async {
      final values = <double>[];
      final rows = [
        IosMenuItem.slider(
          '音量',
          50,
          min: 0,
          max: 100,
          step: 1,
          continuous: false,
          changed: values.add,
        ),
        IosMenuItem('收藏', tap: () => values.add(1), hold: () => values.add(2)),
      ];
      final result = open(rows);
      final change = {'index': 0, 'request': 1, 'value': 75.0};
      menu
        ..change(change)
        ..change({...change, 'ended': true, 'request': 0})
        ..change({...change, 'ended': true});
      replies.single.complete({'index': 1, 'phase': 'hold', 'offset': 100.0});
      expect(await result, isTrue);
      menu.change({...change, 'ended': true});
      expect(values, [75.0, 2.0]);
      final cancelled = open(rows);
      expect(calls.last.arguments['offset'], 100.0);
      menu.dispose();
      replies.last.complete({'index': 1});
      expect(await cancelled, isFalse);
      expect(values, [75.0, 2.0]);
    },
  );
}
