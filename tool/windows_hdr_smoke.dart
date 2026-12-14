// Separate Flutter entry point. Uses the actual runner, plugins and packaged DLL.
// Pass local SDR, PQ and HLG clip paths and optionally DV 8.4, DV 5, 8.4 audio and 5 audio.
import 'dart:convert';
import 'dart:ffi' show Pointer;
import 'dart:io';

import 'package:PiliPlus/plugin/pl_player/hdr/dv_probe.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/windows_geometry.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/windows_selection.dart';
import 'package:PiliPlus/utils/device_utils.dart';

import 'package:window_manager/window_manager.dart';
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
    const sdrX = int.fromEnvironment('PILIPLUS_TEST_SDR_X');
    final window = WindowManager.instance.getCurrent()!;
    if (sdrX != 0) {
      window
        ..bounds = const Rect.fromLTWH(100, 100, 800, 480).toNative()
        ..showInactive();
    }
    final display = await queryDisplay();
    record('Display $display');
    if (sdrX != 0 && display['hdrActive'] != true) {
      throw StateError('Start on HDR for the cross-screen test');
    }
    const rounds = int.fromEnvironment('PILIPLUS_TEST_ROUNDS', defaultValue: 1);
    if (rounds < 1) throw ArgumentError('Expected at least one round');
    final sequence = [
      0,
      1,
      0,
      2,
      0,
      if (args.length >= 4) ...[3, 0],
      if (args.length >= 5) ...[4, 0],
    ];
    var released = 0;
    for (final index in Iterable.generate(
      rounds,
      (_) => sequence,
    ).expand((e) => e)) {
      DolbyPlayback? mode;
      if (index >= 3) {
        final meta = await readLocalDv(File(args[index]));
        mode = DolbyPlayback.fromMetadata(meta);
        if (mode !=
            (index == 3 ? DolbyPlayback.profile84 : DolbyPlayback.profile5)) {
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
      if (controller is WindowsOutput) {
        if (mode != null && !controller.reshapingVerified) {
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
          gamma != ['bt.1886', 'pq', 'hlg', 'pq', 'pq'][index] ||
          player.state.position.inMilliseconds < 50) {
        throw StateError('Invalid playback');
      }
      if (controller is WindowsOutput && mode != null) {
        final geometry = WindowsGeometryStore()
          ..bind(player, ready: () => controller.ready.value)
          ..updateViewport(const Size(640, 360))
          ..refreshVideoInfo();
        if (geometry.videoInfo == null) {
          throw StateError('Missing video dimensions');
        }
        for (final second in [0, 35, 92, 160]) {
          if (second == 35) {
            geometry
              ..setMirrorX(true)
              ..setCrop(WindowsCropMode.ratio1x1)
              ..setAspect(WindowsAspectMode.ratio4x3)
              ..setZoom(2)
              ..panBy(const Offset(40, 20));
          } else if (second == 92) {
            geometry.reset();
          }
          if (second > 0) {
            if (player.state.duration.inSeconds <= second + 2) break;
            await player.seek(Duration(seconds: second));
            await Future<void>.delayed(const Duration(milliseconds: 1500));
          }
          if (sdrX != 0 && (second == 35 || second == 92)) {
            window.position = Offset(
              second == 35 ? sdrX.toDouble() : 100,
              100,
            ).toNative();
            await Future<void>.delayed(const Duration(milliseconds: 1600));
          }
          final expectHdr = sdrX == 0
              ? display['hdrActive'] == true
              : second != 35;
          final mirror = player.getProperty('libplacebo-opts');
          if ((second == 35 &&
                  (!mirror.contains('distort_scale_x=-1') ||
                      player.getProperty('video-crop').isEmpty ||
                      double.tryParse(player.getProperty('video-zoom')) !=
                          1)) ||
              (second == 92 &&
                  (!mirror.contains('distort=off') ||
                      player.getProperty('video-crop').isNotEmpty))) {
            throw StateError('Geometry not applied or reset');
          }
          final position = player.state.position.inMilliseconds;
          final shot = await controller.capture();
          if (shot == null) throw StateError('Screenshot unavailable');
          record(
            'Snapshot ${shot.width}x${shot.height} display=${controller.display}',
          );
          shot.dispose();
          record(
            '${mode.name} ${position}ms matrix=${player.getProperty('video-out-params/colormatrix')} reshaping=${controller.reshapingVerified} target=${player.getProperty('video-target-params/gamma')}',
          );
          if (interruption != null ||
              !controller.ready.value ||
              !controller.reshapingVerified ||
              position < second * 1000 ||
              player.getProperty('video-out-params/colormatrix') !=
                  'dolbyvision' ||
              controller.target != (expectHdr ? 'HDR' : 'SDR')) {
            throw StateError(interruption ?? 'Dolby playback interrupted');
          }
        }
        geometry
          ..detach()
          ..dispose();
        if (index == 3 &&
            const bool.fromEnvironment('PILIPLUS_TEST_RECOVERY')) {
          // Mimic lost RPU metadata. Recovery must use this HLG base layer
          // and leave the position and URL intact.
          final path = player.getProperty('path');
          final before = player.state.position;
          await player.command([
            'vf',
            'add',
            '@test-loss:format=dolbyvision=no',
          ]);
          await Future<void>.delayed(const Duration(seconds: 2));
          if (interruption != null ||
              !controller.ready.value ||
              controller.mode != DolbyPlayback.hlg ||
              controller.reshapingVerified ||
              player.getProperty('video-out-params/gamma') != 'hlg' ||
              player.getProperty('path') != path ||
              player.state.position <= before) {
            throw StateError(interruption ?? 'HLG recovery failed');
          }
          record('PASS same-track HLG recovery');
        }
      }
      if (interruption != null) throw StateError(interruption!);
      if (sdrX != 0 && (index == 1 || index == 2)) {
        // Open HLG cold on SDR, then switch back for Dolby Vision.
        window.position = Offset(
          index == 1 ? sdrX.toDouble() : 100,
          100,
        ).toNative();
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }
      runApp(const SizedBox.shrink());
      await WidgetsBinding.instance.endOfFrame;
      if (controller is WindowsOutput) {
        await controller.close();
        if (kernel32.IsWindow(
          kernel32.HWND(Pointer.fromAddress(controller.hwnd)),
        )) {
          throw StateError('Video host still exists after close');
        }
        released++;
      } else {
        await player.dispose();
      }
    }
    // The pinned media_kit defers mpv_terminate_destroy for five seconds.
    await Future<void>.delayed(const Duration(seconds: 6));
    record('Released $released video hosts');
    record('PASS');
    DeviceUtils.exitApp();
  } catch (error, stack) {
    record('FAIL $error $stack');
    kernel32.TerminateProcess(kernel32.GetCurrentProcess(), 1);
  }
}
