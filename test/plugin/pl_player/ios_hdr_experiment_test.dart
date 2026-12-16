import 'package:PiliPlus/plugin/pl_player/output/ios_hdr_experiment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('defaults keep the production path unchanged', () {
    IosHdrExperimentSettings.reset();
    expect(IosHdrExperimentSettings.effectiveDrawableScale, 1);
    expect(IosHdrExperimentSettings.effectiveRenderExperiment, isEmpty);
    expect(IosHdrExperimentSettings.hasActiveExperiment, isFalse);
  });

  test('invalid drawable scales are clamped to the native output', () {
    IosHdrExperimentSettings.drawableScale.value = double.nan;
    expect(IosHdrExperimentSettings.effectiveDrawableScale, 1);
    IosHdrExperimentSettings.drawableScale.value = 1.2;
    expect(IosHdrExperimentSettings.effectiveDrawableScale, 1);
    IosHdrExperimentSettings.drawableScale.value = .75;
    expect(IosHdrExperimentSettings.effectiveDrawableScale, .75);
    IosHdrExperimentSettings.reset();
  });

  test('unknown render values do not activate an experiment', () {
    IosHdrExperimentSettings.reset();
    IosHdrExperimentSettings.renderExperiment.value = 'unknown-option';
    expect(IosHdrExperimentSettings.effectiveRenderExperiment, isEmpty);
    expect(IosHdrExperimentSettings.hasActiveExperiment, isFalse);
    IosHdrExperimentSettings.reset();
  });

  test('session snapshot keeps the values captured at open time', () {
    IosHdrExperimentSettings.reset();
    IosHdrExperimentSettings.renderExperiment.value = 'scale-bilinear';
    final snapshot = IosHdrExperimentSettings.snapshot();
    IosHdrExperimentSettings.renderExperiment.value = 'video-sync-audio';
    expect(snapshot.renderExperiment, 'scale-bilinear');
    expect(snapshot.renderOptions, [
      ['scale', 'bilinear'],
    ]);
    IosHdrExperimentSettings.reset();
  });
}
