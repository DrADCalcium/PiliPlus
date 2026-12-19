// Simulator-only entry point. The fixture is a four-second 160x96 H.264
// color bar clip with silent mono AAC. No user media or network is needed.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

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
    MediaKit.ensureInitialized();
    const surface = MethodChannel('media_kit_hdr/surface');
    final info = await surface.invokeMapMethod<String, Object?>('eligibility');
    if (info?['eligible'] is! bool) throw StateError('Missing HDR plugin');
    record('Surface registration: $info');
    final clip = File('$docs/sdr.mp4');
    if (!clip.existsSync()) throw StateError('Missing test media');
    for (final mode in ['sdr', 'audio', 'live-photo-video', 'sdr']) {
      record('Opening $mode');
      final player = await Player.create(
        configuration: const PlayerConfiguration(options: {'ao': 'null'}),
      );
      try {
        final video = mode == 'audio'
            ? null
            : await VideoController.create(player);
        if (video != null) {
          runApp(
            Directionality(
              textDirection: TextDirection.ltr,
              child: Center(child: SimpleVideo(controller: video)),
            ),
          );
        }
        await player.open(Media(clip.path));
        if (video != null) {
          record('Waiting for frame');
          await video.waitUntilFirstFrameRendered.timeout(
            const Duration(seconds: 30),
          );
        }
        if (player.state.position.inMilliseconds < 400) {
          await player.stream.position
              .firstWhere(
                (p) => p.inMilliseconds >= 400,
              )
              .timeout(const Duration(seconds: 30));
        }
        final state = player.state;
        final vo = player.getProperty('current-vo');
        record(
          '$mode: ${state.position}, ${state.width}x${state.height}, '
          'vo=$vo, texture=${video?.id.value}, audio=${state.audioParams.sampleRate}',
        );
        if (video == null) {
          if (state.audioParams.sampleRate != 48000 || state.width != 0) {
            throw StateError('Audio-only decode failed');
          }
        } else if (video.id.value == null ||
            vo != 'libmpv' ||
            state.width != 160 ||
            state.height != 96) {
          throw StateError('Texture output failed');
        }
      } finally {
        runApp(const SizedBox.shrink());
        await WidgetsBinding.instance.endOfFrame;
        await player.dispose();
      }
    }
    // The pinned fork defers mpv_terminate_destroy by five seconds.
    await Future<void>.delayed(const Duration(seconds: 6));
    record('PASS');
  } catch (error, stack) {
    record('FAIL $error\n$stack');
  }
}
