import 'dart:io';

/// iOS uses one engine in debug, profile and release. An old build flag or
/// persisted preference cannot switch an active item to another renderer.
enum IosPlayerStage { legacy, avplayer }

final class IosPlayerOptions {
  const IosPlayerOptions({required this.avPlayerOnly});

  static final current = IosPlayerOptions(avPlayerOnly: Platform.isIOS);

  final bool avPlayerOnly;
  IosPlayerStage get stage =>
      avPlayerOnly ? IosPlayerStage.avplayer : IosPlayerStage.legacy;

  bool get enabled => avPlayerOnly;
  bool get reuseFlutterControls => avPlayerOnly;
  bool get separatePlayerGain => avPlayerOnly;
  bool get allowSystemCapture => avPlayerOnly;
  bool get nativeGeometry => avPlayerOnly;
  bool get useOverlays => false;
  bool get useControls => false;
  bool get useNativeMpv => false;
  bool get includeSdr => avPlayerOnly;
  bool get includeLive => avPlayerOnly;
  bool get useSwiftDash => avPlayerOnly;
}
