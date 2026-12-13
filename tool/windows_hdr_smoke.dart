// Separate Flutter entry point. Uses the actual runner, plugins and packaged DLL.
// Pass local SDR, PQ and HLG clip paths as the three entry point arguments.
import 'dart:io';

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
    if (args.length != 3 || !args.every((p) => File(p).existsSync())) {
      throw ArgumentError('Expected three local clips');
    }
    final display = await queryDisplay();
    record('Display $display');
    if (display['hdrActive'] != true) throw StateError('HDR display required');
    for (final index in [0, 1, 0, 2, 0]) {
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
      await player.open(Media(args[index]), play: false);
      if (controller is WindowsOutput) {
        final failure = await controller.checkOutput(() => true);
        if (failure != null) {
          record(
            'VO=${player.getProperty('current-vo')} gamma=${player.getProperty('video-params/gamma')} frame=${player.getProperty('video-frame-info/picture-type')}',
          );
          throw StateError(failure);
        }
      }
      await player.play();
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final vo = player.getProperty('current-vo');
      final gamma = player.getProperty('video-params/gamma');
      record(
        '$index $vo $gamma → ${player.getProperty('video-target-params/gamma')} ${player.getProperty('hwdec-current')} ${player.state.position.inMilliseconds}ms',
      );
      if (vo != (index == 0 ? 'libmpv' : 'gpu-next') ||
          gamma != ['bt.1886', 'pq', 'hlg'][index] ||
          player.state.position.inMilliseconds < 50) {
        throw StateError('Invalid playback');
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
