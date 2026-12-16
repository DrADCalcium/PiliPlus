import 'package:PiliPlus/plugin/pl_player/diagnostics/playback_performance.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('decoder classifications use actual state', () {
    expect(decoderKind(null), DecoderKind.unknown);
    expect(decoderKind(''), DecoderKind.unknown);
    expect(decoderKind('auto-safe'), DecoderKind.unknown);
    expect(decoderKind('no'), DecoderKind.software);
    expect(decoderKind('videotoolbox'), DecoderKind.hardware);
    expect(decoderKind('videotoolbox-copy'), DecoderKind.hardwareCopy);
  });

  testWidgets('disabled diagnostics have no property reads or timer', (
    tester,
  ) async {
    final diagnostics =
        PlaybackPerformanceDiagnostics(
            readProperty: (_) => throw StateError('must not read'),
            isCurrent: () => true,
            isActive: () => true,
            requestedDecoder: 'auto',
            enabled: false,
          )
          ..start()
          ..sample()
          ..recordFrame(buildMicros: 10, rasterMicros: 20);
    await tester.pump(const Duration(seconds: 10));
    expect(diagnostics.samples, 0);
    expect(diagnostics.retainedFrames, 0);
    diagnostics.dispose();
  });

  testWidgets(
    'bounded frames, missing values, numeric zero and decoder transitions',
    (tester) async {
      final fields = <String, String>{'hwdec-current': 'no'};
      var current = true;
      var active = true;
      final diagnostics = PlaybackPerformanceDiagnostics(
        readProperty: (key) => fields[key] ?? '',
        isCurrent: () => current,
        isActive: () => active,
        requestedDecoder: 'auto',
        enabled: true,
      )..start();
      addTearDown(diagnostics.dispose);
      diagnostics.sample();
      fields.addAll({
        'hwdec-current': 'videotoolbox',
        'video-params/w': '1920',
      });
      diagnostics.sample();
      fields['hwdec-current'] = '';
      diagnostics.sample();
      fields['hwdec-current'] = 'no';
      fields['frame-drop-count'] = '0';
      fields['avsync'] = 'nan';
      diagnostics.sample();
      expect(diagnostics.hardwareToSoftware, 1);
      expect(diagnostics.number('frame-drop-count'), 0);
      expect(diagnostics.number('decoder-frame-drop-count'), isNull);
      expect(diagnostics.number('avsync'), isNull);
      for (var i = 0; i < 1000; i++) {
        diagnostics.recordFrame(buildMicros: 1000, rasterMicros: 2000);
      }
      expect(diagnostics.retainedFrames, 240);
      expect(diagnostics.flutterFrames, 1000);
      expect(diagnostics.report, contains('1.00/2.00 ms'));
      final samples = diagnostics.samples;
      active = false;
      diagnostics.sample();
      expect(diagnostics.samples, samples);
      active = true;
      diagnostics
        ..didChangeAppLifecycleState(AppLifecycleState.paused)
        ..sample();
      expect(diagnostics.samples, samples);
      diagnostics.didChangeAppLifecycleState(AppLifecycleState.resumed);
      current = false;
      await tester.pump(const Duration(seconds: 4));
      expect(diagnostics.samples, samples);
      diagnostics.dispose();
      current = true;
      diagnostics.sample();
      expect(diagnostics.samples, samples);
    },
  );

  testWidgets('property failures stay unknown and report text is sanitized', (
    tester,
  ) async {
    final diagnostics = PlaybackPerformanceDiagnostics(
      readProperty: (key) {
        if (key == 'scale') return 'https://example.com/v?token=secret';
        throw StateError('token=private-exception');
      },
      isCurrent: () => true,
      isActive: () => true,
      requestedDecoder: 'auto',
      enabled: true,
    )..start();
    addTearDown(diagnostics.dispose);
    diagnostics.sample();
    expect(diagnostics.propertyErrors, greaterThan(0));
    expect(diagnostics.values['hwdec-current'], isNull);
    expect(diagnostics.report, isNot(contains('secret')));
    expect(diagnostics.report, isNot(contains('private-exception')));
    diagnostics.dispose();
  });
}
