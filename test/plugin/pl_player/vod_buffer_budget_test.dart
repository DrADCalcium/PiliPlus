import 'package:PiliPlus/plugin/pl_player/output/vod_buffer_budget.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  VodBufferBudget? budget(
    int? video, {
    int? audio = 192000,
    double speed = 1,
  }) => VodBufferBudget.calculate(
    videoBitrate: video,
    audioBitrate: audio,
    playbackSpeed: speed,
  );

  test('bounds forward cache separately from back cache and hysteresis', () {
    final low = budget(500000)!;
    final high = budget(100000000)!;
    expect(low.forwardBytes, 4 * 1024 * 1024);
    expect(high.forwardBytes, 32 * 1024 * 1024);
    expect(high.backBytes, 4 * 1024 * 1024);
    expect(high.seconds, lessThan(10));
    expect(
      double.parse(high.options['demuxer-hysteresis-secs']!),
      lessThan(high.seconds),
    );
  });

  test('stable speed and changed bitrate produce fresh per-open budgets', () {
    final normal = budget(8000000)!;
    final fast = budget(8000000, speed: 2)!;
    expect(fast.forwardBytes, greaterThan(normal.forwardBytes));
    expect(fast.seconds, 20);
    expect(budget(16000000)!.forwardBytes, greaterThan(normal.forwardBytes));
  });

  test('invalid or unknown rates retain the baseline', () {
    for (final rate in [null, 0, -1]) {
      expect(budget(rate), isNull);
    }
    expect(budget(8000000, audio: null), isNull);
    expect(budget(8000000, speed: double.nan), isNull);
    expect(budget(8000000, speed: 0), isNull);
  });

  testWidgets('only the latest stable speed writes to the current file', (
    tester,
  ) async {
    final update = VodBufferSpeedUpdate();
    final writes = <String, String>{};
    var current = true;
    void request(double speed, {bool temporary = false}) => update.schedule(
      current: () => current,
      temporary: temporary,
      options: () => budget(8000000, speed: speed)!.options,
      write: (key, value) => writes[key] = value,
    );
    request(1.25);
    await tester.pump(const Duration(milliseconds: 500));
    request(2);
    await tester.pump(const Duration(milliseconds: 500));
    expect(writes, isEmpty);
    await tester.pump(const Duration(milliseconds: 250));
    expect(writes['file-local-options/cache-secs'], '20.000');
    expect(writes, hasLength(4));
    expect(writes.keys, everyElement(startsWith('file-local-options/')));
    writes.clear();
    request(2.5, temporary: true);
    await tester.pump(const Duration(seconds: 1));
    request(1);
    current = false;
    await tester.pump(const Duration(seconds: 1));
    current = true;
    request(1);
    update.cancel();
    await tester.pump(const Duration(seconds: 1));
    expect(writes, isEmpty);
  });

  test('disabled experiment and explicit preferences are preserved', () {
    const baseline = {'cache-secs': '16', 'demuxer-max-bytes': '4194304'};
    for (final (enabled, manual) in [(false, false), (true, true)]) {
      expect(
        vodBufferOptions(
          baseline: baseline,
          enabled: enabled,
          hasManualSettings: manual,
          videoBitrate: 8000000,
          audioBitrate: 192000,
          playbackSpeed: 2,
        ),
        same(baseline),
      );
    }
  });
}
