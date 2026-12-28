import 'dart:io';

/// Each stage is opt-in. An unknown value, a normal release or a different
/// platform always uses the original player. Never store comparisons in Hive.
enum IosPlayerStage {
  legacy,
  hdr,
  transport,
  engines,
  overlays,
  native,
  flutter,
}

final class IosPlayerOptions {
  const IosPlayerOptions(
    this.stage, {
    this.system = true,
    this.swiftTransport = true,
    this.mpv = true,
    this.danmaku = true,
    this.controls = true,
    this.sdr = true,
    this.live = true,
    this.cache = true,
    this.systemSdr = true,
    this.strict = false,
  });

  static final current = IosPlayerOptions(
    resolve(const String.fromEnvironment('PILI_IOS_PLAYER'), Platform.isIOS),
    system: const bool.fromEnvironment(
      'PILI_IOS_SYSTEM_HDR',
      defaultValue: true,
    ),
    swiftTransport: const bool.fromEnvironment(
      'PILI_IOS_DASH',
      defaultValue: true,
    ),
    mpv: const bool.fromEnvironment('PILI_IOS_MPV', defaultValue: true),
    danmaku: const bool.fromEnvironment(
      'PILI_IOS_OVERLAYS',
      defaultValue: true,
    ),
    controls: const bool.fromEnvironment(
      'PILI_IOS_CONTROLS',
      defaultValue: true,
    ),
    sdr: const bool.fromEnvironment('PILI_IOS_SDR', defaultValue: true),
    live: const bool.fromEnvironment('PILI_IOS_LIVE', defaultValue: true),
    cache: const bool.fromEnvironment('PILI_IOS_CACHE', defaultValue: true),
    systemSdr: const bool.fromEnvironment(
      'PILI_IOS_SYSTEM_SDR',
      defaultValue: true,
    ),
    strict: const bool.fromEnvironment('PILI_IOS_STRICT_HDR'),
  );

  static IosPlayerStage resolve(String name, bool ios) => ios
      ? IosPlayerStage.values
                .where((stage) => stage.name == name)
                .firstOrNull ??
            IosPlayerStage.legacy
      : IosPlayerStage.legacy;

  final IosPlayerStage stage;
  final bool system, swiftTransport, mpv, danmaku, controls, sdr, live, strict;

  final bool cache, systemSdr;

  /// Compare Flutter and UIKit on the same playback routes. The earlier
  /// incremental stages retain their existing rollback behaviour.
  bool get reuseFlutterControls => stage == IosPlayerStage.flutter;
  bool get separatePlayerGain => reuseFlutterControls || useControls;
  bool get allowSystemCapture => reuseFlutterControls || useControls;
  bool get preferSystemSdr =>
      systemSdr &&
      includeSdr &&
      useSwiftDash &&
      (reuseFlutterControls || useControls);
  bool get preferCachedHdr =>
      (reuseFlutterControls || stage == IosPlayerStage.native) &&
      useSwiftDash &&
      includeSdr &&
      cache;

  bool get enabled => stage != IosPlayerStage.legacy;
  bool get preferSystemHdr => enabled && system;
  bool get useSwiftDash =>
      preferSystemHdr &&
      stage.index >= IosPlayerStage.transport.index &&
      swiftTransport;
  bool get useNativeMpv => stage.index >= IosPlayerStage.engines.index && mpv;
  bool get useOverlays =>
      (stage == IosPlayerStage.overlays || stage == IosPlayerStage.native) &&
      danmaku;
  bool get useControls =>
      stage == IosPlayerStage.native && controls && useOverlays;
  bool get nativeGeometry => stage.index >= IosPlayerStage.engines.index;
  bool get includeSdr => useNativeMpv && sdr;
  bool get includeLive => includeSdr && live;
  bool get keepHdrTrack =>
      enabled &&
      (strict ||
          stage == IosPlayerStage.hdr ||
          stage == IosPlayerStage.transport);
}
