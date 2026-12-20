import 'dart:async';

import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/pages/video/post_panel/preview.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/menu.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Segment edits enforce timestamps and the category action matrix', () {
    expect(PostSegmentModel.parseTime('1:02:03.25', 4000), 3723.25);
    for (final value in [
      '',
      'NaN',
      '-1',
      '01::60',
      '0:1:2:3',
      '1:03',
      'Infinity',
    ]) {
      expect(PostSegmentModel.parseTime(value, 62), isNull);
    }
    final item = PostSegmentModel.at(30);
    expect(item.accepts(30), isTrue);
    item.setTime(true, 31);
    expect(item.accepts(60), isFalse);
    item.setCategory(SegmentType.poi_highlight);
    expect(item.actionType, ActionType.poi);
    expect(item.segment.second, 31);
    expect(item.accepts(60), isTrue);
    item
      ..setCategory(SegmentType.exclusive_access)
      ..setTime(false, 5)
      ..setAction(ActionType.skip);
    expect(item.actionType, ActionType.full);
    expect(item.segment.first, 0);
    expect(item.segment.second, 0);
    expect(item.accepts(60), isTrue);
    for (final type in SegmentType.values) {
      item.setCategory(type);
      for (final mode in ActionType.values) {
        item.setAction(mode);
        expect(type.toActionType, contains(item.actionType));
      }
    }
  });

  test('A preview on either engine skips once then detaches', () async {
    final listeners = <ValueChanged<Duration>>{};
    final seeks = <int>[];
    var playing = 0;
    var valid = true;
    final preview = SegmentPreview(
      listen: listeners.add,
      unlisten: listeners.remove,
      seek: (value) async {
        seeks.add(value.inMilliseconds);
      },
      resume: () async {
        playing++;
      },
      valid: () => valid,
    );
    addTearDown(preview.cancel);
    await preview.start(4.25, 9.0);
    final tick = listeners.single;
    tick(const Duration(seconds: 4));
    expect(seeks, [2250]);
    tick(const Duration(milliseconds: 4300));
    tick(const Duration(milliseconds: 4500));
    expect(seeks, [2250, 9000]);
    expect(listeners, isEmpty);
    await preview.start(0, 4.25);
    expect(seeks.last, 4250);
    expect(listeners, isEmpty);
    await preview.start(5, 10);
    valid = false;
    listeners.single(const Duration(seconds: 6));
    expect(listeners, isEmpty);
    expect(seeks.last, 3000);
    expect(playing, 3);
  });

  test(
    'Replacing a preview while seeking suppresses late resume and skip',
    () async {
      final barrier = Completer<void>();
      final preview = SegmentPreview(
        listen: (_) => fail('old listener registered'),
        unlisten: (_) => fail('no listener expected'),
        seek: (_) => barrier.future,
        resume: () async => fail('old source played'),
        valid: () => true,
      );
      final future = preview.start(3, 5);
      preview.cancel();
      barrier.complete();
      await future;
    },
  );

  test('Chips reject duplicate taps, stale indices and invalid dismissal', () {
    final prompt = IosInlineActions();
    final old = prompt.begin();
    final events = <int>[];
    prompt.add('branch', () => events.add(1));
    final a = {'revision': old, 'index': 0};
    prompt
      ..handle({...a, 'dismiss': true})
      ..handle(a)
      ..handle(a);
    final current = prompt.begin();
    prompt
      ..add('skip', () => events.add(2), dismiss: () => events.add(3))
      ..handle(a)
      ..handle({'revision': current, 'index': 0, 'dismiss': true})
      ..handle({'revision': current, 'index': 0});
    expect(events, [1, 3]);
  });
}
