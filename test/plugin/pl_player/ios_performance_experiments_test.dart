import 'package:PiliPlus/plugin/pl_player/output/ios_edr_experiment.dart';
import 'package:PiliPlus/plugin/pl_player/output/ios_output_cadence.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'EDR experiments change one option and leave colour protections intact',
    () {
      expect(iosEdrExperimentOptions(''), isEmpty);
      expect(iosEdrExperimentOptions('unknown'), isEmpty);
      for (final name in [
        'scale-bilinear',
        'dscale-bilinear',
        'correct-downscaling-no',
        'sigmoid-upscaling-no',
        'video-sync-audio',
      ]) {
        final options = iosEdrExperimentOptions(name);
        expect(options, hasLength(1));
        expect(
          options.single.first,
          isNot(
            anyOf(
              'hwdec',
              'hwdec-image-format',
              'target-colorspace-hint',
              'vf',
            ),
          ),
        );
      }
    },
  );

  test('inspection cadence retains fast checks and recurring DV evidence', () {
    Duration delay({
      bool adaptive = true,
      bool healthy = true,
      bool warming = false,
      bool dv = false,
    }) => iosOutputInspectionInterval(
      adaptive: adaptive,
      healthy: healthy,
      warmingUp: warming,
      dynamicDolby: dv,
    );
    expect(delay(adaptive: false), const Duration(milliseconds: 500));
    expect(delay(warming: true), const Duration(milliseconds: 500));
    expect(delay(healthy: false), const Duration(milliseconds: 250));
    expect(delay(), const Duration(seconds: 2));
    expect(delay(dv: true), const Duration(seconds: 1));
  });
}
