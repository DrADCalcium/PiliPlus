import 'package:PiliPlus/pages/danmaku/playback_activity.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('hidden layers clear once and playback transitions preserve items', () {
    final events = <String>[];
    final activity = DanmakuPlaybackActivity(
      pause: () => events.add('pause'),
      resume: () => events.add('resume'),
      clear: () => events.add('clear'),
      suspendCursor: () {},
    );
    void update({
      bool visible = true,
      bool playing = true,
      bool buffering = false,
      bool seeking = false,
    }) => activity.update(
      visible: visible,
      playing: playing,
      buffering: buffering,
      seeking: seeking,
    );
    update();
    update(playing: false);
    update(buffering: true);
    expect(events, ['resume', 'pause']);
    update();
    update(visible: false);
    update(visible: false);
    expect(events, ['resume', 'pause', 'resume', 'pause', 'clear']);
    update();
    update(seeking: true);
    expect(activity.running, isFalse);
    update();
    expect(activity.running, isTrue);
  });

  testWidgets('pausing a populated canvas stops its ticker', (tester) async {
    late DanmakuController<Object?> controller;
    await tester.pumpWidget(
      MaterialApp(
        home: DanmakuScreen<Object?>(
          createdController: (value) => controller = value,
          option: const DanmakuOption(),
          size: const Size(800, 600),
        ),
      ),
    );
    final activity =
        DanmakuPlaybackActivity(
          pause: controller.pause,
          resume: controller.resume,
          clear: controller.clear,
          suspendCursor: () {},
        )..update(
          visible: true,
          playing: true,
          buffering: false,
          seeking: false,
        );
    controller.addDanmaku(DanmakuContentItem<Object?>('visible item'));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    activity.update(
      visible: false,
      playing: true,
      buffering: false,
      seeking: false,
    );
    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.running, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });
}
