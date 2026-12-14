// Separate Flutter entry point. Uses the actual runner, plugins and packaged DLL.
// Pass local SDR, PQ and HLG clip paths and optionally DV 8.4, DV 5, 8.4 audio and 5 audio.
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/plugin/pl_player/hdr/dv_probe.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/windows_selection.dart';
import 'package:PiliPlus/utils/device_utils.dart';

import 'package:win32/win32.dart' as kernel32;

import 'package:PiliPlus/plugin/pl_player/hdr/windows_output.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final log = File('hdr-smoke.log');
  void record(String text) =>
      log.writeAsStringSync('$text\n', mode: FileMode.append, flush: true);
  try {
    if (args.length < 3 ||
        args.length > 7 ||
        !args.every((p) => File(p).existsSync())) {
      throw ArgumentError('Expected SDR, PQ, HLG and optionally DV 8.4 clips');
    }
    final display = await queryDisplay();
    record('Display $display');
    if (display['hdrActive'] != true) throw StateError('HDR display required');
    for (final index in [
      0,
      1,
      0,
      2,
      0,
      if (args.length >= 4) ...[3, 0],
      if (args.length >= 5) ...[4, 0],
    ]) {
      DolbyPlayback? mode;
      if (index >= 3) {
        final meta = await readLocalDv(File(args[index]));
        mode = DolbyPlayback.fromMetadata(meta);
        if (mode != (index == 3 ? DolbyPlayback.hlg : DolbyPlayback.profile5)) {
          throw StateError('Unexpected DV sample at index $index');
        }
        record(DvProbe('local', metadata: meta).report);
      }
      final hwnd = index == 0 ? null : await WindowsOutput.createHost();
      final player = await Player.create(
        configuration: PlayerConfiguration(
          vo: hwnd == null ? 'null' : 'gpu-next',
          options: {
            'audio': 'no',
            if (hwnd != null) ...{
              'wid': '$hwnd',
              'gpu-api': 'd3d11',
              'hwdec': 'auto',
              'target-colorspace-hint': 'yes',
              'vid': 'auto',
              if (mode?.useBaseLayer == true) 'vf': 'format=dolbyvision=no',
            },
          },
        ),
      );
      final controller = hwnd == null
          ? await VideoController.create(player)
          : WindowsOutput(player, hwnd);
      runApp(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: 640,
              height: 360,
              child: controller is WindowsOutput
                  ? WindowsVideoArea(controller, key: ObjectKey(controller))
                  : SimpleVideo(controller: controller),
            ),
          ),
        ),
      );
      String edl(String path) => '%${utf8.encode(path).length}%$path';
      final media = index >= 3 && args.length > index + 2
          ? 'edl://!no_chapters;${edl(args[index])};!new_stream;!no_chapters;${edl(args[index + 2])}'
          : args[index];
      await player.open(Media(media), play: false);
      if (controller is WindowsOutput) {
        final failure = await controller.checkOutput(
          () => true,
          dolbyMode: mode,
        );
        if (failure != null) {
          record(
            'VO=${player.getProperty('current-vo')} gamma=${player.getProperty('video-params/gamma')} frame=${player.getProperty('video-frame-info/picture-type')}',
          );
          throw StateError(failure);
        }
      }
      String? interruption;
      if (controller is WindowsOutput && mode == DolbyPlayback.profile5) {
        if (!controller.reshapingVerified) {
          throw StateError('Missing reshaping');
        }
        controller.watchDisplay((reason) => interruption = reason);
      }
      await player.play();
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final vo = player.getProperty('current-vo');
      final gamma = player.getProperty(
        index == 3 ? 'video-out-params/gamma' : 'video-params/gamma',
      );
      record(
        '$index $vo ${player.getProperty('video-params/gamma')} / $gamma → ${player.getProperty('video-target-params/gamma')} ${player.getProperty('hwdec-current')} ${player.state.position.inMilliseconds}ms',
      );
      if (vo != (index == 0 ? 'libmpv' : 'gpu-next') ||
          gamma != ['bt.1886', 'pq', 'hlg', 'hlg', 'pq'][index] ||
          player.state.position.inMilliseconds < 50) {
        throw StateError('Invalid playback');
      }
      if (controller is WindowsOutput && mode == DolbyPlayback.profile5) {
        for (final second in [0, 35, 92, 160]) {
          if (second > 0) {
            if (player.state.duration.inSeconds <= second + 2) break;
            await player.seek(Duration(seconds: second));
            await Future<void>.delayed(const Duration(milliseconds: 1500));
          }
          final position = player.state.position.inMilliseconds;
          record(
            'Profile 5 ${position}ms matrix=${player.getProperty('video-out-params/colormatrix')} reshaping=${controller.reshapingVerified} target=${player.getProperty('video-target-params/gamma')}',
          );
          if (interruption != null ||
              !controller.ready.value ||
              !controller.reshapingVerified ||
              position < second * 1000 ||
              player.getProperty('video-out-params/colormatrix') !=
                  'dolbyvision' ||
              player.getProperty('video-target-params/gamma') != 'pq') {
            throw StateError(interruption ?? 'Profile 5 playback interrupted');
          }
        }
      }
      runApp(const SizedBox.shrink());
      await WidgetsBinding.instance.endOfFrame;
      if (controller is WindowsOutput) {
        await controller.close();
      } else {
        await player.dispose();
      }
    }
    // The pinned media_kit defers mpv_terminate_destroy for five seconds.
    await Future<void>.delayed(const Duration(seconds: 6));
    record('PASS');
    DeviceUtils.exitApp();
  } catch (error, stack) {
    record('FAIL $error $stack');
    kernel32.TerminateProcess(kernel32.GetCurrentProcess(), 1);
  }
}
