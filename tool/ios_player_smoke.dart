// Simulator-only entry point. All fixtures are synthetic and local.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:PiliPlus/plugin/pl_player/ios_native/foreground_recovery.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/options.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/playback_route.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_system_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_player.dart';

import 'ios_player_flutter_controls.dart';

Future<void> main() async {
  stdout.writeln('Starting Dart player test');
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox.expand());
  final docs =
      [
        '${Platform.environment['HOME']}/Documents',
        '${Directory.systemTemp.parent.path}/Documents',
      ].firstWhere(
        (dir) => File('$dir/sdr.mp4').existsSync(),
        orElse: () => throw StateError('Missing test fixture in Documents'),
      );
  final log = File('$docs/playback.log');
  void record(String line) {
    stdout.writeln(line);
    log.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
  }

  try {
    record('Starting player smoke test');
    await WidgetsBinding.instance.endOfFrame.timeout(
      const Duration(seconds: 25),
    );
    record('Flutter frame ready');
    const surface = MethodChannel('media_kit_hdr/surface');
    final info = await surface.invokeMapMethod<String, Object?>('eligibility');
    if (info?['eligible'] is! bool) throw StateError('Missing HDR plugin');
    record('Surface registration: $info');
    final clip = File('$docs/sdr.mp4');
    if (!clip.existsSync()) throw StateError('Missing test media');
    final errors = <Object>[];
    Future<void> exercise(Future<void> test, int seconds) async {
      try {
        await test.timeout(Duration(seconds: seconds));
      } on TimeoutException {
        // A timed-out Future cannot cancel its platform view callbacks.
        // Don't replace the app under a test that is still running.
        rethrow;
      } catch (error, stack) {
        record('Test error $error\n$stack');
        errors.add(error);
      }
    }

    final options = IosPlayerOptions.current;
    if (!options.avPlayerOnly ||
        !options.reuseFlutterControls ||
        options.useNativeMpv ||
        options.useControls ||
        options.useOverlays) {
      throw StateError('Unexpected iOS player or UI');
    }
    record('Flutter controls and AVPlayer selected');
    await exercise(testSdr60(docs, record), 35);
    await exercise(testPortrait60(docs, record), 55);
    await exercise(testSystem(docs, record), 75);
    await exercise(testListening(docs, record), 45);
    await exercise(testRouteReturn(docs, record), 60);
    if (errors.isNotEmpty) throw StateError(errors.join(', '));
    record('PASS');
  } catch (error, stack) {
    record('FAIL $error\n$stack');
  }
}

Future<void> testSdr60(String docs, void Function(String) record) async {
  final prepared = await prepareCachedDashSystemInput(
    video: File('$docs/avc60.mp4'),
    audio: File('$docs/silence.mp4'),
    frameRate: 60,
    isCancelled: () => false,
    isLocalVerification: false,
  );
  final session = SystemPlayerSession.create(prepared.input, Object());
  try {
    runApp(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(width: 320, height: 180, child: session.buildView()),
        ),
      ),
    );
    await session.open(start: const Duration(milliseconds: 120));
    final state = session.state;
    if (!state.itemReady ||
        !state.layerReady ||
        state.duration.inMilliseconds < 1800 ||
        prepared.videoTrack.width != 1920 ||
        prepared.videoTrack.height != 1080 ||
        prepared.videoTrack.editMediaTime == null) {
      throw StateError('1080p60 HLS did not present the first frame');
    }
    await session.setVolume(0);
    if (!await session.setRate(2)) throw StateError('1080p60 rejected 2x');
    await session.play();
    if (state.position.inMilliseconds < 500) {
      await session.changes
          .firstWhere((_) => state.position.inMilliseconds >= 500)
          .timeout(const Duration(seconds: 8));
    }
    if ((await session.evidence())['rate'] != 2) {
      throw StateError('1080p60 playback did not reach 2x');
    }
    await session.pause();
    if (!await session.seek(const Duration(milliseconds: 1420))) {
      throw StateError('1080p60 seek into second fragment failed');
    }
    final health = await session.playbackHealth();
    if (health.failed ||
        !health.ready ||
        health.playing ||
        (health.position.inMilliseconds - 1420).abs() > 120) {
      throw StateError('Unexpected 1080p60 paused position $health');
    }
    await session.play();
    if (!state.completed) {
      await session.changes
          .firstWhere((_) => state.completed || state.error != null)
          .timeout(const Duration(seconds: 8));
    }
    if (!state.completed || state.error != null) {
      throw StateError('1080p60 could not finish playback');
    }
    record(
      'AVPlayer 1080p60 SDR B-frames, stereo AAC, 2x, paused seek and end OK',
    );
  } finally {
    await session.release();
    runApp(const SizedBox.expand());
    await WidgetsBinding.instance.endOfFrame;
  }
}

Future<void> testPortrait60(String docs, void Function(String) record) async {
  final prepared = await prepareCachedDashSystemInput(
    video: File('$docs/portrait60.mp4'),
    audio: File('$docs/silence24.mp4'),
    frameRate: 60,
    isCancelled: () => false,
    isLocalVerification: false,
  );
  final session = SystemPlayerSession.create(prepared.input, Object());
  final state = session.state;
  Future<void> until(bool Function() condition) async {
    if (!condition() && state.error == null && !state.completed) {
      await session.changes.firstWhere(
        (_) => condition() || state.error != null || state.completed,
      );
    }
    if (state.error != null || !condition()) {
      throw StateError(
        'Portrait stopped at ${state.position} (${state.error})',
      );
    }
  }

  try {
    runApp(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(width: 180, height: 320, child: session.buildView()),
        ),
      ),
    );
    await session.open();
    if (!session.ready ||
        prepared.videoTrack.segments.length != 5 ||
        prepared.audioTrack.segments.length != 5 ||
        prepared.videoTrack.width != 1080 ||
        prepared.videoTrack.height != 1920) {
      throw StateError('Missing portrait layer or five-segment HLS tracks');
    }
    await session.setVolume(0);
    await session.play();
    await until(() => state.position.inMilliseconds >= 4000);
    await session.pause();
    final at = (await session.playbackHealth()).position;
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    final paused = await session.playbackHealth();
    if (paused.failed ||
        !paused.ready ||
        paused.playing ||
        (paused.position - at).abs().inMilliseconds > 150 ||
        at.inMilliseconds >= 5000 ||
        state.error != null) {
      throw StateError('Portrait pause did not hold before segment 2 at $at');
    }
    await session.play();
    await until(() => state.position.inMilliseconds >= 5500);
    if (!await session.setRate(2)) throw StateError('Portrait 2x rejected');
    await until(() => state.position.inMilliseconds >= 20500);
    if ((await session.evidence())['rate'] != 2 || !session.ready) {
      throw StateError('Portrait final segment did not play at 2x');
    }
    await until(() => state.completed);
    record(
      'AVPlayer portrait 1080x1920 60fps, paused at ${at.inMilliseconds} ms, '
      'resumed through 5s, 2x through all 5 segments and EOF OK',
    );
  } finally {
    await session.release();
    runApp(const SizedBox.expand());
    await WidgetsBinding.instance.endOfFrame;
  }
}

Future<void> testSystem(String docs, void Function(String) record) async {
  final host = Object();
  Future<DashSystemPrepareResult> paired(String file) =>
      prepareCachedDashSystemInput(
        video: File('$docs/$file.mp4'),
        audio: File('$docs/aac.mp4'),
        frameRate: 25,
        isCancelled: () => false,
        isLocalVerification: false,
      );
  for (final (video, audio, range) in [
    ('pq', 'aac', 'PQ'),
    ('hlg', 'aac', 'HLG'),
    ('hevc', 'flac', 'SDR'),
    ('av1', 'eac3', 'SDR'),
    ('av110', 'eac36', 'SDR'),
  ]) {
    final prepared = await prepareCachedDashSystemInput(
      video: File('$docs/$video.mp4'),
      audio: File('$docs/$audio.mp4'),
      frameRate: 25,
      isCancelled: () => false,
      isLocalVerification: false,
    );
    if (prepared.input.sdrCaptureRate != null) {
      throw StateError('Unexpected AVC capture output for $video');
    }
    final local = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final url = Uri.parse(
        prepared.input.channelArguments['manifestUrl'] as String,
      );
      final master = await (await local.getUrl(url)).close();
      final text = await master.transform(utf8.decoder).join();
      if (!text.contains('VIDEO-RANGE=$range')) {
        throw StateError('Incorrect range declaration');
      }
      for (final track in ['video', 'audio']) {
        final entry = track == 'video'
            ? prepared.videoTrack
            : prepared.audioTrack;
        for (var i = 0; i < entry.segments.length; i++) {
          final res = await (await local.getUrl(url.resolve('$track-$i.m4s')))
              .close();
          final bytes = await res.fold<int>(0, (n, data) => n + data.length);
          if (res.statusCode != 200 || bytes != entry.segments[i].length) {
            throw StateError('Incomplete Swift $track fragment $i');
          }
        }
        await prepared.input.beforeSeek();
      }
    } finally {
      local.close(force: true);
      await prepared.input.dispose();
    }
    record('Swift $range $video + $audio HLS manifest and both tracks OK');
  }
  for (final file in [true, false]) {
    final input = file
        ? DirectSystemInput(source: '$docs/sdr.mp4', local: true)
        : (await paired('avc')).input;
    var session = SystemPlayerSession.create(input, host);
    var state = session.state;
    final name = file ? 'file' : 'dual-track HLS';
    void mount(int generation) {
      runApp(
        Directionality(
          key: ValueKey((session.id, generation)),
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: generation == 1 ? 320 : 350,
              height: 192,
              child: session.buildView(),
            ),
          ),
        ),
      );
    }

    Future<int> ready(int previous) async {
      for (var i = 0; i < 60; i++) {
        final value = await session.evidence();
        final revision = value['attachment'] as int? ?? 0;
        if (value['boundLayers'] == 1 &&
            value['activeViews'] == 1 &&
            revision > previous &&
            value['layerReady'] == true &&
            value['actualDynamicRange'] == 'unknown') {
          return revision;
        }
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
      throw StateError('No sole ready AVPlayerLayer after $name remount');
    }

    // FFmpeg reference for the moving testsrc2 block, centered at (150,84).
    // At 25 fps frame 4 is cyan and frame 20 red (also true at +/-2 frames).
    Future<void> checkFrame({required bool red}) async {
      final image = await session.screenshotImage();
      if (image == null) {
        throw StateError('No AVPlayer screenshot at ${state.position}');
      }
      try {
        final data = await image.toByteData();
        if (data == null || image.width != 160 || image.height != 96) {
          throw StateError('Invalid AVPlayer screenshot dimensions');
        }
        var expected = 0;
        for (var y = 82; y <= 86; y++) {
          for (var x = 148; x <= 152; x++) {
            final pos = (160 * y + x) * 4;
            final r = data.getUint8(pos);
            final g = data.getUint8(pos + 1);
            final b = data.getUint8(pos + 2);
            if (red ? r > g + 100 && r > b + 100 : g > r + 100 && b > r + 100) {
              expected++;
            }
          }
        }
        if (expected < 20) {
          throw StateError('Incorrect AVPlayer frame ($red, $expected)');
        }
      } finally {
        image.dispose();
      }
    }

    try {
      record('Opening AVPlayer $name');
      mount(1);
      await session.open(start: const Duration(milliseconds: 160));
      final revision = await ready(0);
      if (!state.itemReady ||
          !state.layerReady ||
          state.duration.inMilliseconds < 1500) {
        throw StateError('Missing item, frame or duration for $name');
      }
      final capture = (await session.evidence())['sdrCapture'];
      if (capture != !file || session.supportsSdrCapture != !file) {
        throw StateError('Unexpected auxiliary output on $name: $capture');
      }
      if (!file) {
        await checkFrame(red: false);
        await checkFrame(red: false);
      }
      await session.setVolume(0);
      final speed = file ? 1.5 : 2.0;
      if (!await session.setRate(speed)) {
        throw StateError('Speed rejected on $name');
      }
      await session.play();
      if (state.position.inMilliseconds < 460) {
        await session.changes
            .firstWhere((_) => state.position.inMilliseconds >= 460)
            .timeout(const Duration(seconds: 5));
      }
      final actualRate = (await session.evidence())['rate'];
      if (actualRate != speed) {
        throw StateError('Unexpected AVPlayer rate $actualRate on $name');
      }
      await session.pause();
      if (!await session.seek(const Duration(milliseconds: 800))) {
        throw StateError('Could not seek on $name');
      }
      final stats = await session.performance();
      if (stats?['seekCount'] != 1 ||
          (stats?['seekMs'] as List?)?.length != 1 ||
          stats?['stallNotifications'] is! int) {
        throw StateError('Missing AVPlayer seek timing');
      }
      if (!file) {
        await checkFrame(red: true);
        record(
          'AVPlayer SDR repeated paused capture and post-seek pixel check OK',
        );
      }
      mount(2);
      await ready(revision);
      if (state.error != null ||
          state.playing ||
          (state.position.inMilliseconds - 800).abs() > 220) {
        throw StateError('AVPlayer $name state lost on remount');
      }
      record(
        'AVPlayer $name open, ${speed}x, pause, seek and single-layer remount OK',
      );

      if (!file) {
        // Inject a terminal failure at the same boundary as the Dart error
        // listener. Both the old and the replacement HLS leases are real.
        final old = session;
        final trip =
            IosForegroundRecovery(
                session: old.id,
                position: state.position,
                wantsPlay: false,
              )
              ..leave(hidden: true)
              ..fail();
        final decision = await trip.resume(
          current: () => !old.released,
          read: old.playbackHealth,
          activate: () async => throw StateError('Unexpected audio activation'),
          play: () async => throw StateError('Unexpected old-item playback'),
        );
        if (decision != IosReturnAction.reopen || trip.wantsPlay) {
          throw StateError('Failed HLS item was not retired in paused state');
        }
        await old.release();
        session = SystemPlayerSession.create((await paired('avc')).input, host);
        state = session.state;
        mount(3);
        await session.open(start: trip.position);
        await ready(0);
        await session.setVolume(0);
        final health = await session.playbackHealth();
        if (!old.released ||
            session.id == old.id ||
            !health.ready ||
            health.playing ||
            health.failed ||
            (health.position - trip.position).inMilliseconds.abs() > 220) {
          throw StateError('Failed to restore paused HLS item: $health');
        }
        await checkFrame(red: true);
        record(
          'AVPlayer injected failure, fresh dual-track HLS lease and paused frame OK',
        );
      }

      // Exercise the production bridge and watchdog without synthesizing
      // system notifications or claiming hardware lock-screen coverage.
      // The HLS fixture lasts two seconds, with the clock now at 800 ms.
      await session.setRate(0.25);
      for (final intent in [false, true]) {
        final trip = IosForegroundRecovery(
          session: session.id,
          position: state.position,
          wantsPlay: intent,
        )..leave(hidden: true);
        var starts = 0;
        final decision = await trip.resume(
          current: () => !session.released,
          read: session.playbackHealth,
          activate: () async => true,
          play: () async {
            starts++;
            await session.play();
          },
        );
        final health = await session.playbackHealth();
        if (decision != IosReturnAction.healthy ||
            health.failed ||
            !health.ready ||
            starts != (intent ? 1 : 0) ||
            health.playing != intent ||
            (intent && health.position.inMilliseconds <= 950)) {
          throw StateError(
            'Unexpected $name return $intent: $decision $starts $health',
          );
        }
      }
      await session.pause();
      record(
        'AVPlayer $name foreground bridge, paused intent and advancing clock OK',
      );
    } finally {
      await session.release();
      await session.release();
      runApp(const SizedBox.expand());
      await WidgetsBinding.instance.endOfFrame;
    }
  }
}

// Replace the real AVPlayer and its controls while the first route stays mounted.
// The returning page reuses its logical owner but must get a fresh engine,
// frame, viewport and controls, with the previous position and play intent.
Future<void> testRouteReturn(String docs, void Function(String) record) async {
  final nav = GlobalKey<NavigatorState>();
  final owner = Object();
  final original = ValueNotifier<_RoutePlayer?>(null);
  final page = PageRouteBuilder<void>(
    pageBuilder: (_, _, _) => ValueListenableBuilder(
      valueListenable: original,
      builder: (_, video, _) => video?.view() ?? const SizedBox.expand(),
    ),
  );
  final route = IosPlaybackRoute(page);
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Navigator(key: nav, onGenerateRoute: (_) => page),
    ),
  );
  await WidgetsBinding.instance.endOfFrame;
  Future<_RoutePlayer> reopen(Duration position) async {
    final tracks = await prepareCachedDashSystemInput(
      video: File('$docs/avc.mp4'),
      audio: File('$docs/aac.mp4'),
      frameRate: 25,
      isCancelled: () => false,
      isLocalVerification: false,
    );
    final video = _RoutePlayer(tracks.input, owner);
    original.value = video;
    await video.open(position);
    return video;
  }

  try {
    var video = await reopen(const Duration(milliseconds: 400));
    for (final playing in [true, false]) {
      if (playing) {
        await video.playAndCheck();
      } else {
        await video.session.pause();
        if (!await video.session.seek(const Duration(milliseconds: 800))) {
          throw StateError('Could not pause and seek the original video');
        }
      }
      final saved = video.session.state.position;
      final wasPlaying = video.session.state.playing;
      if (wasPlaying != playing) {
        throw StateError('Unexpected initial play state');
      }
      final next = _RoutePlayer(
        LocalSystemInput.tryCreate('$docs/sdr.mp4')!,
        Object(),
      );
      final other = PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => next.view(),
      );
      try {
        route.cover();
        original.value = null;
        unawaited(nav.currentState!.push(other));
        await video.close();
        await next.open(Duration.zero);
        await next.playAndCheck();
        nav.currentState!.pop();
        final release = next.close();
        var restored = false;
        await route.resume(other.completed, () => restored = true);
        if (!restored || other.isActive || !page.isCurrent) {
          throw StateError('Did not restore the original route after disposal');
        }
        await release;
      } finally {
        await next.close();
      }
      video = await reopen(saved);
      if (wasPlaying) {
        await video.playAndCheck();
      } else {
        final frame = await video.session.screenshot();
        if (frame == null || frame.isEmpty || video.session.state.playing) {
          throw StateError('Paused frame missing or resumed unexpectedly');
        }
        await video.playAndCheck();
      }
      record(
        'AVPlayer route return ${playing ? "playing" : "paused"} at '
        '${saved.inMilliseconds}ms, frame, Flutter controls and playback OK',
      );
    }
  } finally {
    route.dispose();
    await original.value?.close();
    runApp(const SizedBox.expand());
    await WidgetsBinding.instance.endOfFrame;
    original.dispose();
  }
}

class _RoutePlayer {
  _RoutePlayer(SystemPlaybackInput input, Object owner)
    : session = SystemPlayerSession.create(input, owner);

  final SystemPlayerSession session;
  final controls = GlobalKey<SmokeControlsState>();

  Widget view() => Center(
    child: SizedBox(
      width: 320,
      height: 192,
      child: Stack(
        fit: StackFit.expand,
        children: [
          session.buildView(),
          SmokeControls(
            key: controls,
            playing: () => session.state.playing,
            changes: session.changes.map((_) => session.state.playing),
            play: session.play,
            pause: session.pause,
          ),
        ],
      ),
    ),
  );

  Future<void> open(Duration position) async {
    await session.open(start: position);
    await session.setVolume(0);
    final state = session.state;
    for (var i = 0; i < 80; ++i) {
      final layer = await session.evidence();
      if (layer['boundLayers'] == 1 &&
          layer['activeViews'] == 1 &&
          state.itemReady &&
          state.layerReady &&
          !state.playing &&
          (state.position - position).abs().inMilliseconds < 220) {
        await controls.currentState!.checkMotion();
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    throw StateError(
      'Route layer, controls or position missing at $position '
      '(actual ${state.position}, ${await session.evidence()}, '
      '${controls.currentState})',
    );
  }

  Future<void> playAndCheck() async {
    final target = session.state.position + const Duration(milliseconds: 200);
    await controls.currentState!.onDoubleTapCenter();
    await controls.currentState!.checkPlaying(true);
    bool advanced() =>
        session.state.playing && session.state.position >= target;
    if (!advanced()) {
      await session.changes
          .firstWhere((_) => advanced())
          .timeout(const Duration(seconds: 6));
    }
  }

  Future<void> close() => session.release();
}

Future<void> testListening(String docs, void Function(String) record) async {
  for (final direct in [true, false]) {
    final input = direct
        ? DirectSystemInput(
            source: '$docs/aac.mp4',
            local: true,
            audioOnly: true,
          )
        : (await prepareCachedDashSystemInput(
            video: File('$docs/avc.mp4'),
            audio: File('$docs/aac.mp4'),
            frameRate: 25,
            audioOnly: true,
            isLocalVerification: false,
            isCancelled: () => false,
          )).input;
    final session = SystemPlayerSession.create(input, Object());
    try {
      await session.open();
      await session.setVolume(0);
      final evidence = await session.evidence();
      if (!session.ready ||
          session.viewport != null ||
          evidence['boundLayers'] != 0 ||
          evidence['audioOnly'] != true ||
          evidence['sdrCapture'] != false ||
          await session.startPip()) {
        throw StateError(
          'Audio-only session unexpectedly requires a video view',
        );
      }
      if (!await session.setRate(1.5)) throw StateError('Audio speed rejected');
      await session.play();
      if (session.state.position.inMilliseconds < 240) {
        await session.changes
            .firstWhere((_) => session.state.position.inMilliseconds >= 240)
            .timeout(const Duration(seconds: 6));
      }
      await session.pause();
      if (!await session.seek(const Duration(milliseconds: 500))) {
        throw StateError('Audio seek failed');
      }
      final health = await session.playbackHealth();
      if (!health.ready ||
          health.failed ||
          health.playing ||
          (health.position.inMilliseconds - 500).abs() > 220) {
        throw StateError('Audio-only playback health failed');
      }
      record(
        'AVPlayer ${direct ? "file" : "HLS"} audio, 1.5x, pause, seek and no layer OK',
      );
    } finally {
      await session.release();
    }
  }
}
