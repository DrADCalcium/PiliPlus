import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/output/fixed_sdr_texture.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

void main() {
  testWidgets('channel reply needs native rectangle confirmation', (
    tester,
  ) async {
    final rect = ValueNotifier<Rect?>(null);
    final calls = <(int?, int?)>[];
    final experiment = FixedSdrTextureExperiment(
      maxEdge: 1920,
      setSize: ({width, height}) async {
        calls.add((width, height));
      },
      rect: rect,
      isCurrent: () => true,
    )..update(const VideoParams(dw: 3840, dh: 2160));
    await tester.pump();
    expect(experiment.status, contains('等待原生'));
    expect(experiment.sourceSize.value, const Size(3840, 2160));
    rect.value = const Rect.fromLTWH(0, 0, 1920, 1080);
    expect(experiment.status, contains('已确认'));
    await tester.pump(const Duration(seconds: 3));
    expect(calls, [(1920, 1080)]);
    experiment.dispose();
    rect.dispose();
  });

  testWidgets(
    'restoration waits for the original rectangle and keeps tracking layout',
    (tester) async {
      final rect = ValueNotifier<Rect?>(null);
      final calls = <(int?, int?)>[];
      final experiment = FixedSdrTextureExperiment(
        maxEdge: 1920,
        setSize: ({width, height}) async {
          calls.add((width, height));
        },
        rect: rect,
        isCurrent: () => true,
      )..update(const VideoParams(dw: 3840, dh: 2160));
      await tester.pump();
      rect.value = const Rect.fromLTWH(0, 0, 1920, 1080);
      var complete = false;
      final restore = experiment.restore();
      expect(experiment.restore(), same(restore));
      unawaited(
        restore.then((_) {
          complete = true;
        }),
      );
      await tester.pump();
      expect(complete, isFalse);
      rect.value = const Rect.fromLTWH(0, 0, 3840, 2160);
      await tester.pump();
      expect(complete, isTrue);
      expect(experiment.status, contains('已确认恢复'));
      experiment.update(const VideoParams(dw: 720, dh: 1280));
      expect(experiment.sourceSize.value, const Size(720, 1280));
      expect(calls, [(1920, 1080), (null, null)]);
      experiment.dispose();
      rect.dispose();
    },
  );

  testWidgets('lost channel reply cannot block restore or PiP forever', (
    tester,
  ) async {
    final rect = ValueNotifier<Rect?>(null);
    final calls = <(int?, int?)>[];
    final never = Completer<void>();
    final experiment = FixedSdrTextureExperiment(
      maxEdge: 1920,
      setSize: ({width, height}) {
        calls.add((width, height));
        return never.future;
      },
      rect: rect,
      isCurrent: () => true,
    )..update(const VideoParams(dw: 3840, dh: 2160));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(calls, [(1920, 1080), (null, null)]);
    var restored = false;
    unawaited(
      experiment.restore().then((_) {
        restored = true;
      }),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(restored, isTrue);
    expect(experiment.status, contains('未确认'));
    experiment.update(const VideoParams(dw: 1280, dh: 720));
    await tester.pump();
    expect(calls.length, 2);
    experiment.dispose();
    rect.dispose();
  });

  testWidgets(
    'coalesces requests and discards stale sessions and disposed writes',
    (tester) async {
      final rect = ValueNotifier<Rect?>(null);
      final calls = <(int?, int?)>[];
      var current = true;
      final experiment =
          FixedSdrTextureExperiment(
              maxEdge: 1920,
              setSize: ({width, height}) async {
                calls.add((width, height));
              },
              rect: rect,
              isCurrent: () => current,
            )
            ..update(const VideoParams(dw: 3840, dh: 2160))
            ..update(const VideoParams(dw: 2160, dh: 3840));
      await tester.pump();
      expect(calls, [(1080, 1920)]);
      current = false;
      await tester.pump(const Duration(seconds: 3));
      expect(calls.length, 1);
      experiment.dispose();
      rect.dispose();
    },
  );

  testWidgets('allocation timeout and errors restore once', (tester) async {
    final rect = ValueNotifier<Rect?>(null);
    final calls = <(int?, int?)>[];
    final experiment = FixedSdrTextureExperiment(
      maxEdge: 1920,
      setSize: ({width, height}) async {
        calls.add((width, height));
        if (width != null) throw StateError('allocation failed');
      },
      rect: rect,
      isCurrent: () => true,
    )..update(const VideoParams(dw: 3840, dh: 2160));
    await tester.pump();
    await experiment.restore();
    expect(calls, [(1920, 1080), (null, null)]);
    experiment.dispose();
    await tester.pump(const Duration(seconds: 3));
    expect(calls.length, 2);
    rect.dispose();
  });
}
