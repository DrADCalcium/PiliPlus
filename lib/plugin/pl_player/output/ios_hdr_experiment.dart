import 'package:flutter/foundation.dart';

import 'package:PiliPlus/plugin/pl_player/output/ios_edr_experiment.dart';

/// Immutable controls captured when an iOS HDR playback session is opened.
@immutable
final class IosHdrExperimentSnapshot {
  const IosHdrExperimentSnapshot({
    required this.diagnostics,
    required this.adaptiveInspection,
    required this.renderExperiment,
    required this.drawableScale,
  });

  final bool diagnostics;
  final bool adaptiveInspection;
  final String renderExperiment;
  final double drawableScale;

  bool get hasActiveExperiment =>
      diagnostics ||
      adaptiveInspection ||
      renderExperiment.isNotEmpty ||
      drawableScale != 1;

  List<List<String>> get renderOptions =>
      iosEdrExperimentOptions(renderExperiment);
}

/// Runtime controls for the internal HDR performance package.
final class IosHdrExperimentSettings {
  IosHdrExperimentSettings._();

  static const packageEnabled = bool.fromEnvironment(
    'PILIPLUS_IOS_HDR_EXPERIMENT_PACKAGE_A',
  );

  static final diagnostics = ValueNotifier<bool>(
    const bool.fromEnvironment('PILIPLUS_PLAYER_DIAGNOSTICS'),
  );
  static final adaptiveInspection = ValueNotifier<bool>(
    const bool.fromEnvironment('PILIPLUS_IOS_ADAPTIVE_HDR_INSPECTION'),
  );
  static final renderExperiment = ValueNotifier<String>(
    const String.fromEnvironment('PILIPLUS_IOS_EDR_EXPERIMENT'),
  );
  static final drawableScale = ValueNotifier<double>(
    double.tryParse(
          const String.fromEnvironment('PILIPLUS_IOS_HDR_DRAWABLE_SCALE'),
        ) ??
        1,
  );

  static bool get effectiveDiagnostics => diagnostics.value;
  static bool get effectiveAdaptiveInspection => adaptiveInspection.value;
  static String get effectiveRenderExperiment =>
      iosEdrExperimentOptions(renderExperiment.value.trim()).isNotEmpty
      ? renderExperiment.value.trim()
      : '';
  static double get effectiveDrawableScale {
    final value = drawableScale.value;
    return value.isFinite && value >= .5 && value <= 1 ? value : 1;
  }

  static bool get hasActiveExperiment => snapshot().hasActiveExperiment;

  static IosHdrExperimentSnapshot snapshot() => IosHdrExperimentSnapshot(
    diagnostics: effectiveDiagnostics,
    adaptiveInspection: effectiveAdaptiveInspection,
    renderExperiment: effectiveRenderExperiment,
    drawableScale: effectiveDrawableScale,
  );

  static void reset() {
    diagnostics.value = const bool.fromEnvironment(
      'PILIPLUS_PLAYER_DIAGNOSTICS',
    );
    adaptiveInspection.value = const bool.fromEnvironment(
      'PILIPLUS_IOS_ADAPTIVE_HDR_INSPECTION',
    );
    renderExperiment.value = const String.fromEnvironment(
      'PILIPLUS_IOS_EDR_EXPERIMENT',
    );
    drawableScale.value =
        double.tryParse(
          const String.fromEnvironment('PILIPLUS_IOS_HDR_DRAWABLE_SCALE'),
        ) ??
        1;
  }
}
