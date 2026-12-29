import 'package:PiliPlus/plugin/pl_player/models/dash_source.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_system_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';

/// A transport is restricted to the initial origins of each track. A refresh
/// can move either track to a new CDN. In that case prepare one new transport
/// for the verified pair instead of authorizing redirects on the old one.
Future<DashSystemPrepareResult> prepareSelectedDashInput(
  DashSource source, {
  required DashCancelCheck isCancelled,
  bool useSwift = false,
  bool audioOnly = false,
}) async {
  bool cancelled() => isCancelled() || !source.isValid;

  Future<DashSystemPrepareResult> open(DashTrackPair tracks) =>
      prepareDashSystemInput(
        videoUris: tracks.video.uris,
        audioUris: tracks.audio.uris,
        videoInitialization: tracks.video.initialization,
        videoIndexRange: tracks.video.indexRange,
        audioInitialization: tracks.audio.initialization,
        audioIndexRange: tracks.audio.indexRange,
        videoBandwidth: tracks.video.bandwidth,
        audioBandwidth: tracks.audio.bandwidth,
        frameRate: tracks.video.frameRate,
        headersFor: source.headersFor,
        renewTrack: source.renewTrack,
        isCancelled: cancelled,
        isLocalVerification: false,
        useSwift: useSwift,
        audioOnly: audioOnly,
      );

  final initial = source.activeTracks;
  try {
    final prepared = await open(initial);
    if (source.activeTracks == initial) return prepared;
    // Just one track might have encountered a 403 during parallel probing.
    // Do not hand the other track's stale URL to the new native session.
    await prepared.input.dispose();
  } on DashTransportException catch (error) {
    if (error.kind != DashFailureKind.renewalFailed ||
        source.activeTracks == initial ||
        cancelled()) {
      rethrow;
    }
  }
  return open(source.activeTracks);
}
