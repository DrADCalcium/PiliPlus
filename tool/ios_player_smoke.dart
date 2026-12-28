// Simulator-only entry point. The fixture is a four-second 160x96 H.264
// color bar clip with silent mono AAC. No user media or network is needed.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' show AnimatedIcon, AnimatedIcons, Icons;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'package:PiliPlus/common/widgets/svg/play_icon.dart' show RenderPlay;
import 'package:PiliPlus/plugin/pl_player/ios_native/foreground_recovery.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/mpv_player.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/options.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/playback_route.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/presentation.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/sdr_output.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_system_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_player.dart';
import 'ios_player_flutter_controls.dart';

final _flutter = IosPlayerOptions.current.reuseFlutterControls;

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
    if (options.stage.name != const String.fromEnvironment('PILI_IOS_PLAYER')) {
      throw StateError('Unexpected iOS player stage: ${options.stage.name}');
    }
    if (_flutter) {
      if (options.useControls || options.useOverlays ||
          !options.useNativeMpv || !options.preferSystemSdr ||
          !options.preferCachedHdr || !options.preferSystemHdr) {
        throw StateError('Invalid Flutter UI or native routing');
      }
      record('Flutter controls selected, AVPlayer + Swift mpv, no native HUD');
    } else {
      // The first UIKit view and picture rasterizer are cold on a newly
      // booted simulator. Include the specific stage in any timeout report.
      await exercise(testPoster(record), 45);
      await exercise(testDanmakuLayout(record), 30);
      final hudClock = Stopwatch()..start();
      await exercise(testHUD((line) {
        record('HUD ${hudClock.elapsedMilliseconds} ms  $line');
      }), 120);
    }
    await exercise(testNative(clip.path, record), 80);
    await exercise(testListening(clip.path, record), 30);
    await exercise(testSystem(docs, record), 60);
    await exercise(testRouteReturn(docs, record), 60);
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
    if (errors.isNotEmpty) throw StateError(errors.join(', '));
    record('PASS');
  } catch (error, stack) {
    record('FAIL $error\n$stack');
  }
}

Future<void> testPoster(void Function(String) record) async {
  final elapsed = Stopwatch()..start();
  void stage(String name) => record('Poster $name at ${elapsed.elapsedMilliseconds} ms');
  final ready = Completer<int>();
  runApp(Directionality(
    key: const ValueKey('manual-start'),
    textDirection: TextDirection.ltr,
    child: Center(child: SizedBox(
      width: 320,
      height: 192,
      child: UiKitView(
        viewType: 'piliplus/player-hud',
        creationParams: const {'engine': 0, 'controls': true},
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: ready.complete,
      ),
    )),
  ));
  stage('waiting for UIKit');
  final id = await ready.future.timeout(const Duration(seconds: 25));
  final view = MethodChannel('piliplus/player-hud/$id');
  stage('view ready, rasterizing original artwork');
  final icon = await RenderPlay.posterArtwork.timeout(const Duration(seconds: 25));
  stage('artwork ready');
  if (icon == null) throw StateError('Missing poster icon');
  await view.invokeMethod('poster', {
    'back': {'id': 'posterBack', 'label': '返回'},
    'home': {'id': 'posterHome', 'label': '主页'},
    'menu': {'id': 'posterMore', 'label': '更多'},
  });
  await view.invokeMethod('posterIcon', {'data': icon});
  stage('icon attached');
  final cover = await rootBundle.load('assets/images/loading.png');
  await view.invokeMethod('posterCover', {
    'data': cover.buffer.asUint8List(cover.offsetInBytes, cover.lengthInBytes),
  });
  for (var i = 0; i < 60; i++) {
    if ((await view.invokeMapMethod('diagnostics'))?['poster'] == true &&
        (await view.invokeMapMethod('stats'))?['attached'] == true) {
      break;
    }
    if (i == 59) throw StateError('No artwork before manual playback');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  stage('cover attached, opening menu');
  final menu = view.invokeMapMethod('panel', {
    'popup': true,
    'anchor': 'posterMore',
    'rows': [{'label': '稍后再看', 'enabled': true}],
  });
  await Future<void>.delayed(const Duration(milliseconds: 90));
  final panel = await view.invokeMapMethod('panelLayout');
  if (panel == null || panel['padding'] != 8 || panel['height'] != 64 ||
      (panel['rows'] as List).single != 48 || panel['textLeft'] != 12) {
    throw StateError('Poster menu row or inset $panel');
  }
  await view.invokeMethod('closePanel');
  if ((await menu.timeout(const Duration(seconds: 5)))?['index'] != -1) {
    throw StateError('Unintended poster action');
  }
  stage('menu cancelled');
  record('Standalone poster, original artwork and menu cancellation OK');
}

/// Hold media time still so layout changes cannot be mistaken for normal motion.
Future<void> testDanmakuLayout(void Function(String) record) async {
  final ready = Completer<int>();
  final width = ValueNotifier<double>(224);
  runApp(
    Directionality(
      key: const ValueKey('danmaku-layout'),
      textDirection: TextDirection.ltr,
      child: Center(
        child: ValueListenableBuilder<double>(
          valueListenable: width,
          builder: (_, value, child) =>
              SizedBox(width: value, height: value * 0.6, child: child),
          child: UiKitView(
            viewType: 'piliplus/player-hud',
            creationParams: const {'engine': -9001},
            creationParamsCodec: const StandardMessageCodec(),
            onPlatformViewCreated: ready.complete,
          ),
        ),
      ),
    ),
  );
  final view = MethodChannel('piliplus/player-hud/${await ready.future}');
  Future<void> sync(double time) =>
      view.invokeMethod('sync', {'media': time, 'rate': 0.0});
  Future<void> style(double font, {bool fixed = false}) => view.invokeMethod(
    'style',
    {'font': font, 'fixed': fixed, 'duration': 8.0},
  );

  // Inspect real presentation layers after the compositor mounts new bounds.
  Future<Map<int, Map>> inspect(int first, {bool fixed = false}) async {
    Map? state;
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
      state = await view.invokeMapMethod('danmakuFrames');
      if (state == null || state['width'] != width.value) continue;
      final frames = <int, Map>{
        for (final item in (state['frames'] as List).cast<Map>())
          item['id'] as int: item,
      };
      if (frames.length != 3 || !frames.containsKey(first)) continue;
      if (state['layers'] != 3) throw StateError('Unexpected layers $state');
      final top = frames[first]!;
      final bottom = frames[first + 1]!;
      final scroll = frames[first + 2]!;
      final w = width.value;
      if ((state['animations'] as List).isNotEmpty ||
          frames.values.any(
            (f) =>
                f['natural'] != true ||
                f['identity'] != true ||
                (f['width'] - f['glyphWidth']).abs() > 0.5,
          ) ||
          [top, bottom].any(
            (f) =>
                (f['animations'] as List).isNotEmpty ||
                (f['x'] + f['width'] / 2 - w / 2).abs() > 0.5,
          ) ||
          (scroll['animations'] as List).join() != 'position.x') {
        throw StateError('Unexpected danmaku layout $state');
      }
      // Messages are already one second into their eight-second flight.
      final expected = w - (w + (fixed ? 0 : scroll['width'])) / 8;
      if ((scroll['x'] - expected).abs() <= 1) return frames;
    }
    throw StateError('Unsettled danmaku at width ${width.value}: $state');
  }

  try {
    await view.invokeMethod('running', {'running': true});
    await style(15);
    const short = '短句示例！';
    const long = '这是一条用来对照宽度的长弹幕';
    final sizes = <String, (num, num)>{};
    const times = [36, 42, 4, 38, 2, 80, 15, 60];
    for (var i = 0; i < times.length; i++) {
      final epoch = i + 1;
      final start = times[i];
      final id = epoch * 10;
      final a = i.isEven ? short : long;
      final b = i.isEven ? long : short;
      await view.invokeMethod('clear', {'epoch': epoch});
      final cleared = await view.invokeMapMethod('danmakuFrames');
      if (cleared == null ||
          cleared['layers'] != 0 ||
          (cleared['animations'] as List).isNotEmpty ||
          (cleared['frames'] as List).isNotEmpty) {
        throw StateError('Seek kept old layers or transitions $cleared');
      }
      await sync(start + 1.0);
      if (await view.invokeMethod('messages', {
            'epoch': epoch - 1,
            'batch': [
              {'id': 999, 'text': '旧弹幕', 'at': start * 1000, 'type': 'top'},
            ],
          }) !=
          false) {
        throw StateError('Accepted stale danmaku');
      }
      await view.invokeMethod('messages', {
        'epoch': epoch,
        'batch': [
          {'id': id, 'text': a, 'at': start * 1000, 'type': 'top'},
          {'id': id + 1, 'text': b, 'at': start * 1000, 'type': 'bottom'},
          {'id': id + 2, 'text': a, 'at': start * 1000, 'type': 'scroll'},
        ],
      });
      for (final w in [224.0, 320.0, 224.0]) {
        width.value = w;
        final frames = await inspect(id);
        for (final (key, text) in [(id, a), (id + 1, b), (id + 2, a)]) {
          final item = frames[key]!;
          final size = (item['width'] as num, item['height'] as num);
          if (sizes.putIfAbsent(text, () => size) != size) {
            throw StateError('Glyph dimensions changed after resize or seek');
          }
        }
      }
      if (sizes[short]!.$1 >= sizes[long]!.$1) {
        throw StateError('Swapped glyphs');
      }
      if (i == 0) {
        await style(18, fixed: true);
        final styled = await inspect(id, fixed: true);
        if (styled[id]!['height'] <= sizes[short]!.$2) {
          throw StateError('Fullscreen font size did not update');
        }
        await style(15);
        await inspect(id);
      }
      final hit = await view.invokeMapMethod('hit', {'x': 112.0, 'y': 16.0});
      if (hit?['id'] != id) throw StateError('Lost fixed danmaku hit target');
      // The next seek also clears a held comment.
    }
    record(
      'Swift danmaku geometry OK: 8 epochs, 16 resizes, fixed/scrolling and held comments',
    );

    // Expire one rotated message, then reuse its layer without changing epoch.
    await view.invokeMethod('clear', {'epoch': 9});
    await sync(70.5);
    await view.invokeMethod('messages', {
      'epoch': 9,
      'batch': [
        {
          'id': 91,
          'type': 'special',
          'text': long,
          'at': 70000,
          'motion': {
            'duration': 1000,
            'move': 900,
            'angle': 0.25,
            'x': 0.2,
            'endX': 0.6,
            'alpha': 0.7,
            'endAlpha': 0.9,
          },
        },
      ],
    });
    Future<Map> single(int id) async {
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final state = await view.invokeMapMethod('danmakuFrames');
        final items = state!['frames'] as List;
        if (items.length == 1 && items.single['id'] == id) {
          return items.single as Map;
        }
      }
      throw StateError('Missing presentation layer $id');
    }

    final special = await single(91);
    final keys = special['animations'] as List;
    if (special['identity'] != false ||
        !keys.contains('position') ||
        !keys.contains('opacity')) {
      throw StateError('Missing explicit advanced animation $special');
    }
    await sync(72);
    await view.invokeMethod('messages', {
      'epoch': 9,
      'batch': [
        {'id': 92, 'type': 'top', 'text': short, 'at': 72000},
      ],
    });
    final reused = await single(92);
    if (reused['identity'] != true ||
        (reused['animations'] as List).isNotEmpty ||
        reused['width'] != sizes[short]!.$1 ||
        reused['height'] != sizes[short]!.$2) {
      throw StateError('Reused layer kept old geometry $reused');
    }
    record('Swift explicit special effects and natural-size reuse OK');
  } finally {
    runApp(const SizedBox.shrink());
    await WidgetsBinding.instance.endOfFrame;
    width.dispose();
  }
}

// Rasterize all Material frames without loading a real player or waiting for
// a vsync between samples. The Swift contact sheet uses the same 4x scale.
Future<ByteData> referencePlayFrames() async {
  final boundary = GlobalKey();
  runApp(Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: RepaintBoundary(
        key: boundary,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 16; i++)
            AnimatedIcon(
              icon: AnimatedIcons.play_pause,
              progress: AlwaysStoppedAnimation(i / 15),
              size: 20,
              color: const Color(0xffffffff),
            ),
        ]),
      ),
    ),
  ));
  await WidgetsBinding.instance.endOfFrame;
  final layer = boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
  final image = await layer.toImage(pixelRatio: 4);
  try {
    if (image.width != 1280 || image.height != 80) {
      throw StateError('Unexpected Flutter keyframe size');
    }
    return (await image.toByteData())!;
  } finally {
    image.dispose();
  }
}

Future<void> testPlayerMotion(
  MethodChannel channel,
  ByteData reference,
  Map<String, Object?> menu,
  Map<String, Object?> play,
  void Function(String) record,
) async {
  final png = (await channel.invokeMethod<Uint8List>('playFrames'))!;
  final codec = await ui.instantiateImageCodec(png);
  final image = (await codec.getNextFrame()).image;
  try {
    if (image.width != 1280 || image.height != 80) {
      throw StateError('Unexpected native keyframe size');
    }
    final native = (await image.toByteData())!;
    var worst = 0.0;
    for (var i = 0; i < 16; i++) {
      var diff = 0;
      var coverage = 0;
      for (var y = 0; y < 80; y++) {
        for (var x = 80 * i; x < 80 * (i + 1); x++) {
          final offset = (y * 1280 + x) * 4 + 3;
          final alpha = reference.getUint8(offset);
          diff += (alpha - native.getUint8(offset)).abs();
          coverage += alpha;
        }
      }
      if (coverage < 100000 || diff > coverage * 0.065) {
        throw StateError('Icon frame $i alpha delta $diff, reference $coverage');
      }
      if (diff / coverage > worst) worst = diff / coverage;
    }
    record('Material play_pause 16 frames OK, max relative alpha delta $worst');
  } finally {
    image.dispose();
    codec.dispose();
  }

  Future<Map> state() async => (await channel.invokeMapMethod('motionState'))!;
  final initial = await state();
  final track = initial['track'] as List;
  if (initial['attached'] != true || track[0] != 20 || track[1] != 133 ||
      track[2] != 280 || (initial['thinY'] - 191.7).abs() > 0.01 ||
      initial['from'] != 0 || initial['to'] != 0) {
    throw StateError('Progress geometry or initial icon $initial');
  }
  Future<Map> tooltip(String id, {bool end = false}) async =>
      (await channel.invokeMapMethod('tooltipSample', {'id': id, 'end': end, 'hover': true}))!;
  final direct = await tooltip('playOrPause');
  final back = await tooltip('back');
  await tooltip('back', end: true);
  await tooltip('speed');
  await Future<void>.delayed(const Duration(milliseconds: 240));
  final speed = await tooltip('');
  if (direct['window'] == true || back['label'] != '返回' || back['height'] < 32 ||
      speed['label'] != '倍速' || speed['passThrough'] != true || speed['window'] != true) {
    throw StateError('Tooltip ownership or replacement $direct $back $speed');
  }
  final transport = menu['bottom'] as Map;
  await channel.invokeMethod('controls', {
    ...menu,
    'bottom': {
      ...transport,
      'left': [
        {...play, 'playing': true, 'label': '暂停'},
        (transport['left'] as List).last,
      ],
    },
  });
  final forward = await state();
  if (forward['button'] != initial['button'] || forward['to'] != 1 ||
      (forward['duration'] - 0.2).abs() > 0.0001) {
    throw StateError('Play animation restarted $forward');
  }
  await Future<void>.delayed(const Duration(milliseconds: 50));
  await channel.invokeMethod('controls', menu);
  final reverse = await state();
  if (reverse['button'] != initial['button'] || reverse['to'] != 0 || reverse['from'] <= 0 ||
      (reverse['duration'] - reverse['from'] * 0.2).abs() > 0.0001) {
    throw StateError('Interrupted play animation $reverse');
  }
  await channel.invokeMethod('controls', {...menu, 'visible': false});
  if ((await tooltip(''))['window'] != false) {
    throw StateError('Tooltip was retained by hidden controls');
  }
  record('Swift tooltip ownership, placement and cleanup OK');
  await Future<void>.delayed(const Duration(milliseconds: 25));
  await channel.invokeMethod('controls', menu);
  await Future<void>.delayed(const Duration(milliseconds: 180));
  final shown = await state();
  if (shown['barsHidden'] != false || shown['slide'] > 0.1 ||
      shown['button'] != initial['button']) {
    throw StateError('Stale slide completion $shown');
  }
  await channel.invokeMethod('status', {
    'speed': '2.0倍速中',
    'volume': {'family': Icons.volume_up.fontFamily, 'icon': Icons.volume_up.codePoint,
               'size': 20.0, 'text': '80%'},
  });
  final hints = await state();
  if (hints['hints'] != 2 || (hints['speedY'] - hints['speedHeight'] * 1.2).abs() > 0.01 ||
      hints['volumeHeight'] != 30) {
    throw StateError('Wrong aligned player hints $hints');
  }
  await channel.invokeMethod('status', {});
  await channel.invokeMethod('status', {
    'brightness': {'family': Icons.brightness_high.fontFamily,
                   'icon': Icons.brightness_high.codePoint, 'size': 18.0, 'text': '85%'},
  });
  await Future<void>.delayed(const Duration(milliseconds: 240));
  final level = await state();
  if (level['hints'] != 1 || level['brightnessHeight'] != 29) {
    throw StateError('Indicator fade collision $level');
  }
  await channel.invokeMethod('status', {});
  final popup = channel.invokeMapMethod('panel', {
    'popup': true, 'anchor': 'speed',
    'rows': [{'label': '1.5X'}, {'label': '1.0X', 'selected': true}],
  });
  await Future<void>.delayed(const Duration(milliseconds: 340));
  final speedMenu = await channel.invokeMapMethod('panelLayout');
  if (speedMenu == null || speedMenu['height'] != 86 || speedMenu['width'] != 112 ||
      speedMenu['textLeft'] != 30 || speedMenu['padding'] != 8 ||
      speedMenu['offset'] != 0 || (speedMenu['rows'] as List).any((value) => value != 35)) {
    throw StateError('Speed popup geometry $speedMenu');
  }
  await channel.invokeMethod('dismissPanel');
  if ((await popup)?['index'] != -1 || (await state())['panel'] != false) {
    throw StateError('Popup dismissal lost');
  }
  for (final (id, live, height, left) in [
    ('qa', false, 35, 15), ('qa', true, 35, 30), ('liveMore', true, 35, 37),
    ('subtitle', false, 35, 12), ('superChat', true, 38, 12),
  ]) {
    final result = channel.invokeMapMethod('panel', {
      'popup': true, 'anchor': id, 'theme': {'live': live, 'popupSize': 16.25},
      'rows': [
        {'label': id, if (id == 'liveMore') ...{'family': Icons.alt_route.fontFamily, 'icon': Icons.alt_route.codePoint}},
      ],
    });
    final layout = await channel.invokeMapMethod('panelLayout');
    await channel.invokeMethod('closePanel');
    if ((await result)?['index'] != -1 || layout == null || layout['height'] != height + 16 ||
        layout['fontSize'] != 16.25 || layout['textLeft'] != left) {
      throw StateError('Popup style $id live=$live $layout');
    }
  }
  record('Swift anchored menus, scaled type, insets and interrupted dismissal OK');
  final first = channel.invokeMapMethod('panel', {'title': '第一层', 'rows': []});
  await Future<void>.delayed(const Duration(milliseconds: 120));
  await channel.invokeMethod('dismissPanel');
  final second = channel.invokeMapMethod('panel', {'title': '第二层', 'rows': []});
  await Future<void>.delayed(const Duration(milliseconds: 420));
  if ((await first)?['index'] != -1 || (await state())['panel'] != true) {
    throw StateError('Old sheet callback removed a new sheet');
  }
  await channel.invokeMethod('dismissPanel');
  if ((await second)?['index'] != -1 || (await state())['panel'] != false) {
    throw StateError('Dismissal should resolve exactly once');
  }
  record('Swift bar reversal, split tracks, retained buttons, HUD fade and panel replacement OK');

  Future<Map> panelSample(String layout, List<Map> rows) async {
    final result = channel.invokeMapMethod('panel', {
      'title': '选项', 'layout': layout, 'rows': rows,
    });
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final sample = await channel.invokeMapMethod('panelLayout');
    await channel.invokeMethod('closePanel');
    if ((await result)?['index'] != -1 || sample == null) {
      throw StateError('Sheet not attached or cancelled $layout');
    }
    return sample;
  }
  final settings = await panelSample('settings', [
    {'label': '播放器设置', 'note': '详细说明'},
    {'label': '字幕设置', 'detail': true},
    for (final title in ['左右翻转', '上下翻转', '听视频', '后台播放'])
      {'label': title, 'toggle': true, 'chipGroup': '画面与播放'},
  ]);
  final choices = await panelSample('choices', [
    {'label': '说明', 'placement': 'titleInfo'},
    {'label': '1080P', 'selected': true},
    {'label': '720P', 'trailing': 'flv'},
  ]);
  final sliders = await panelSample('sliders', [
    {'label': '管理', 'placement': 'sliderAction'},
    {'label': '云屏蔽', 'slider': true, 'min': 0, 'max': 5, 'step': 1,
      'value': 3, 'digits': 0, 'unit': ' 级', 'indicatorUnit': ''},
    {'label': '透明度', 'slider': true, 'value': 0.5, 'reset': 0.8,
      'step': 0.01, 'factor': 100, 'unit': '%'},
    {'label': '弹幕行高', 'slider': true, 'min': 1, 'max': 3, 'value': 1.6, 'reset': 1.6,
      'step': 0.1, 'discrete': false},
    for (final label in ['顶部', '底部'])
      {'label': label, 'toggle': true, 'chipGroup': '按类型屏蔽'},
    {'label': '描边', 'toggle': true, 'chipGroup': '其他'},
  ]);
  bool matches(Map sample, int height, List<int> rows) {
    final sizes = sample['rows'] as List;
    return sample['header'] == height && sample['close'] == false &&
        sizes.length == rows.length &&
        // UITableView reports CGFloat(Float.ulpOfOne) for collapsed rows.
        rows.indexed.every((entry) => entry.$2 == 0
            ? (sizes[entry.$1] as num).abs() < 0.00001
            : sizes[entry.$1] == entry.$2);
  }
  if (settings['title'] != false || !matches(settings, 14, [64, 48, 32, 0, 0, 0]) ||
      (settings['chips'] as List).join(',') != '2,3,4,5' ||
      choices['info'] != true || !matches(choices, 45, [0, 48, 48]) ||
      sliders['groups'] != 2 || !matches(sliders, 55, [0, 64, 68, 68, 72, 0, 72])) {
    throw StateError('Unexpected sheet geometry $settings $choices $sliders');
  }
  final indicators = sliders['indicators'] as List;
  if (indicators.length != 3 ||
      !indicators.any((s) => s['text'] == '3' && s['ticks'] == 6 && s['hidden'] == false) ||
      !indicators.any((s) => s['text'] == '50.0%' && s['ticks'] == 0 && s['hidden'] == false) ||
      !indicators.any((s) => s['text'] == '1.6' && s['ticks'] == 0 && s['hidden'] == true) ||
      indicators.any((s) => s['diameter'] != 48 || s['track'] != 3 || s['fill'] != 5)) {
    throw StateError('Slider overlays diverged $indicators');
  }
  record('Swift settings, quality, slider indicators and grouped danmaku geometry OK');

  final timer = channel.invokeMapMethod('panel', {
    'request': 769, 'title': '定时关闭', 'layout': 'schedule',
    'rows': [
      {'label': '倒计时', 'placement': 'countdown', 'note': '03:32'},
      {'label': '额外等待视频播放完毕', 'toggle': true, 'value': false},
      {'label': '暂停视频', 'toggle': true, 'value': true, 'chipGroup': '倒计时结束:'},
      {'label': '退出APP', 'toggle': true, 'value': false, 'chipGroup': '倒计时结束:'},
    ],
  });
  await Future<void>.delayed(const Duration(milliseconds: 100));
  await channel.invokeMethod('panelNote', {'request': 769, 'index': 0, 'note': '03:31'});
  final header = (await channel.invokeMapMethod('panelLayout'))!;
  final option = (await channel.invokeMapMethod('scheduleSample'))!;
  await channel.invokeMethod('closePanel');
  if ((await timer)?['index'] != -1 || !matches(header, 45, [0, 48, 37, 0]) ||
      header['countdown'] != '03:31' || (option['selected'] as List).single != 3 ||
      option['on'] != true || option['restored'] != false || (option['width'] - 41.6).abs() > 0.01) {
    throw StateError('Schedule selection mismatch $header $option');
  }
  record('Swift schedule countdown, exclusive selection and switch reversal OK');

  final gain = await panelSample('gain', [
    {'label': '音量', 'slider': true, 'min': 100, 'max': 300, 'step': 5, 'value': 100, 'unit': '%'},
  ]);
  final report = await panelSample('diagnostics', [
    {'label': '播放诊断', 'note': 'HDR 10-bit\nAVPlayer', 'selectable': true},
    {'label': '复制', 'placement': 'footer', 'keepOpen': true},
    {'label': '保存', 'placement': 'footer', 'keepOpen': true},
    {'label': '确定', 'placement': 'footer'},
  ]);
  final tracks = await panelSample('tracks', [
    {'label': '音轨 1', 'note': '中文', 'selected': true},
    {'label': '音轨 2', 'note': '英文'},
  ]);
  final cdn = await panelSample('radio', [
    {'label': 'CDN 1', 'note': '待测速', 'selected': true},
  ]);
  if ([gain, report, tracks, cdn].any((s) => s['centered'] != true ||
          s['clipped'] != false || s['width'] > 420) ||
      gain['preview'] != '145%' || gain['actions'] != 2 ||
      report['items'] != 1 || report['actions'] != 3 || tracks['items'] != 2 ||
      cdn['note'] != '待测速' || cdn['width'] > 320) {
    throw StateError('Unexpected native dialog $gain $report $tracks $cdn');
  }
  record('Swift gain, system tracks, CDN and diagnostic dialog geometry OK');
}

Future<void> testCaptionMotion(MethodChannel overlay) async {
  Future<Map> sample() async =>
      (await overlay.invokeMapMethod('captionInset'))!;
  final initial = await sample();
  await overlay.invokeMethod('subtitle', {
    'visible': true,
    'drag': true,
    'font': 16.0,
    'bottom': 70.0,
  });
  final lift = await sample();
  // A slow host can finish the animation between the two method calls.
  if (initial['bottom'] != 0 || initial['offset'] != 0 ||
      lift['bottom'] != 70 || lift['offset'] != 70 ||
      (lift['duration'] != 0.1 && lift['shown'] != 70)) {
    throw StateError('Subtitle inset transition $initial -> $lift');
  }
  await Future<void>.delayed(const Duration(milliseconds: 140));
  final settled = await sample();
  final center = settled['center'] as List;
  if (settled['shown'] != 70 ||
      await overlay.invokeMethod<bool>('captionBegin', {
        'x': center[0], 'y': center[1],
      }) != true) {
    throw StateError('Subtitle hit test failed $settled');
  }
  await overlay.invokeMethod('captionMove', {'dy': 40.0});
  final move = await sample();
  await overlay.invokeMethod('captionEnd', {'cancel': true});
  final cancel = await sample();
  await Future<void>.delayed(const Duration(milliseconds: 140));
  final restored = await sample();
  if (move['bottom'] != 30 || move['offset'] != -40 ||
      cancel['bottom'] != 70 || restored['shown'] != 70 ||
      restored['visible'] != true) {
    throw StateError('Subtitle drag and cancel $move -> $cancel -> $restored');
  }
}

Future<void> testHUD(void Function(String) record) async {
  final reference = await referencePlayFrames();
  final ready = Completer<int>();
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: 320,
          height: 192,
          child: UiKitView(
            viewType: 'piliplus/player-hud',
            creationParams: const {'engine': -9000, 'controls': true},
            creationParamsCodec: const StandardMessageCodec(),
            onPlatformViewCreated: ready.complete,
          ),
        ),
      ),
    ),
  );
  final overlay = MethodChannel('piliplus/player-hud/${await ready.future}');
  // Subscribe before the first panel, just like IosPresentation. Otherwise
  // Flutter can deliver its buffered timer toggle as the first rank request.
  final firstTab = Completer<Map>();
  final sections = <int>[];
  final timerChanges = <Map>[];
  overlay.setMethodCallHandler((call) async {
    if (call.method != 'panelChange') return null;
    final event = call.arguments as Map;
    if (event['request'] == 769) timerChanges.add(event);
    if (event['library'] == 'section') {
      sections.add(event['index'] as int);
      if (!firstTab.isCompleted) firstTab.complete(event);
    }
    return null;
  });
  await WidgetsBinding.instance.endOfFrame;
  // Flutter creates a zero-size UIKit view before the compositor's first
  // layout. Wait for a real window and bounds, not a fixed startup delay.
  for (var i = 0; i < 120; i++) {
    final state = await overlay.invokeMapMethod('stats');
    if (state?['attached'] == true &&
        state?['width'] == 320 &&
        state?['height'] == 192) {
      break;
    }
    if (i == 119) throw StateError('Overlay failed to attach $state');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await WidgetsBinding.instance.endOfFrame;
  }
  await overlay.invokeMethod('sync', {'media': 1.0, 'rate': 0.0});
  await overlay.invokeMethod('running', {'running': true});
  await overlay.invokeMethod('clear', {'epoch': 1});
  await overlay.invokeMethod('style', {
    'font': 15.0,
    'weight': 4,
    'stroke': 1.0,
  });
  await overlay.invokeMethod('subtitle', {
    'visible': true,
    'drag': true,
    'font': 16.0,
  });
  await overlay.invokeMethod('cues', {
    'external': true,
    'cues': [
      [0, 2000000, '第一行\nsecond line'],
    ],
  });
  await overlay.invokeMethod('messages', {
    'epoch': 1,
    'batch': [
      {'id': 1, 'text': '原生弹幕', 'at': 1000, 'type': 'top'},
      {
        'id': 2,
        'text': '滚动',
        'at': 1000,
        'type': 'scroll',
        'own': true,
        'vip': true,
      },
      {'id': 1, 'text': '不可重复', 'at': 1000, 'type': 'bottom'},
    ],
  });
  await Future<void>.delayed(const Duration(milliseconds: 120));
  final status = await overlay.invokeMapMethod('stats');
  if (status?['visible'] != 2 ||
      status?['queued'] != 2 ||
      status?['caption'] != true) {
    throw StateError('Overlay mismatch $status');
  }
  final hit = await overlay.invokeMapMethod('hit', {'x': 160.0, 'y': 16.0});
  if (hit?['id'] != 1) throw StateError('No hit on centered fixed comment');
  await overlay.invokeMethod('resumeMessage');
  await testCaptionMotion(overlay);
  record('Swift subtitle lift, drag and cancel OK');
  await overlay.invokeMethod('sync', {'media': 2.0, 'rate': 0.0});
  await overlay.invokeMethod('clear', {'epoch': 2});
  final end = await overlay.invokeMapMethod('stats');
  final hidden = await overlay.invokeMapMethod('captionInset');
  if (end?['caption'] != false || end?['visible'] != 0 ||
      hidden?['offset'] != 0 || hidden?['duration'] != 0) {
    throw StateError('Overlay still visible $end $hidden');
  }
  record('Swift captions, deduplication, hit and seek OK');
  // Many unique strings in a single occupied lane must not cause one
  // main-thread image draw per rejected message.
  await overlay.invokeMethod('style', {'font': 60.0, 'safe': false});
  await overlay.invokeMethod('messages', {
    'epoch': 2,
    'batch': [
      for (var id = 0; id < 200; id++)
        {'id': 100 + id, 'text': '弹幕$id', 'at': 2000, 'type': 'top'},
    ],
  });
  final stress = (await overlay.invokeMapMethod('stats'))!;
  final lanes = stress['lanes'] as int;
  final drawn = (stress['mainRasters'] as int) - (end!['mainRasters'] as int);
  if (lanes < 1 || stress['visible'] != lanes || drawn != lanes ||
      stress['blocked'] != 200 - lanes) {
    throw StateError('Unexpected dense overlay cost $stress');
  }
  await overlay.invokeMethod('clear', {'epoch': 3});
  await overlay.invokeMethod('style', {'font': 15.0, 'weight': 4, 'stroke': 1.0});
  record('Swift dense overlay: 200 fixed messages, $drawn on-main rasters');
  await overlay.invokeMethod('status', {'buffering': true, 'buffered': 75});
  for (var i = 0; i < 60; i++) {
    final loading = await overlay.invokeMapMethod('diagnostics');
    if (loading?['loadingFrames'] == 88 &&
        loading?['loadingText'] == '01:15' &&
        loading?['loading'] == true) {
      break;
    }
    if (i == 59) throw StateError('Original loading animation missing $loading');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  await overlay.invokeMethod('status', {'buffering': false});
  if ((await overlay.invokeMapMethod('diagnostics'))?['loading'] != false) {
    throw StateError('Loading animation was not removed');
  }
  record('Swift 88-frame buffering animation and timer OK');
  final play = {
    'id': 'playOrPause',
    'playing': false,
    'family': Icons.play_arrow.fontFamily,
    'icon': Icons.play_arrow.codePoint,
    'label': '播放',
    'width': 42.0,
    'size': 20.0,
  };
  final menu = {
    'visible': true,
    'thin': 'alwaysShow',
    'quick': true,
    'full': true,
    'top': {
      'title': '视频标题',
      'left': [
        {
          ...play,
          'id': 'back',
          'icon': Icons.arrow_back.codePoint,
          'label': '返回',
        },
      ],
    },
    'bottom': {
      'left': [
        play,
        {'id': 'time', 'text': '00:00', 'width': 36.0},
      ],
      'right': [
        {'id': 'speed', 'text': '1.0X', 'label': '倍速'},
      ],
    },
  };
  await overlay.invokeMethod('controls', menu);
  await overlay.invokeMethod('markers', {
    'accent': 0xffcc3388,
    'trend': [0.1, 0.3, 0.2],
  });
  await overlay.invokeMethod('time', {
    'position': 13000,
    'total': 120000,
    'buffer': 23000,
  });
  final result = await overlay.invokeMapMethod('diagnostics');
  if (result?['icons'] != 2 ||
      result?['visible'] != true ||
      result?['progress'] != true ||
      (result?['controls'] as List?)?.length != 4) {
    throw StateError('Native controls unavailable $result');
  }
  await testPlayerMotion(overlay, reference, menu, play, record);
  if (timerChanges.map((e) => e['index']).join(',') != '3,1,1' ||
      timerChanges.map((e) => e['value']).join(',') != 'true,true,false' ||
      timerChanges.any((e) => e['ended'] != true)) {
    throw StateError('Unexpected schedule callbacks $timerChanges');
  }
  record('Swift schedule selection and switch callbacks OK');
  await overlay.invokeMethod('prompts', {
    'revision': 1,
    'choices': [
      {'index': 0, 'label': '分支一'},
      {'index': 1, 'label': '分支二'},
    ],
    'skips': [
      {'index': 2, 'label': '跳过片头', 'dismiss': true},
    ],
  });
  if ((await overlay.invokeMapMethod('diagnostics'))?['prompts'] != 3) {
    throw StateError('Missing interactive or skip prompt');
  }
  await overlay.invokeMethod('prompts', {'revision': 2});
  if ((await overlay.invokeMapMethod('diagnostics'))?['prompts'] != 0) {
    throw StateError('Stale interactive controls');
  }
  record('Swift interactive prompts and skip reset OK');
  final sheet = overlay.invokeMapMethod('panel', {
    'title': '测试',
    'rows': [
      {
        'label': '片段信息',
        'dot': 0xffff1122,
        'buttons': [
          {'label': '跳转', 'icon': Icons.my_location.codePoint},
        ],
      },
      {'label': '字号', 'slider': true, 'value': 0.4},
    ],
  });
  await Future<void>.delayed(const Duration(milliseconds: 500));
  await overlay.invokeMethod('closePanel');
  if ((await sheet)?['index'] != -1) {
    throw StateError('Native panel did not cancel');
  }
  for (final options in [
    {'title': '定时关闭', 'time': true, 'minutes': 75},
    {
      'title': '播放地址',
      'fields': [
        {'label': 'Video Url', 'value': 'test', 'url': true},
        {'label': 'Audio Url', 'value': '', 'url': true},
      ],
    },
  ]) {
    final prompt = overlay.invokeMapMethod('form', options);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await overlay.invokeMethod('closePanel');
    if (await prompt != null) throw StateError('Form cancellation failed');
  }
  record('Swift schedule picker and source editor cancel OK');
  for (final live in [false, true]) {
    final composer = overlay.invokeMapMethod('compose', {
      'live': live,
      'autofocus': false,
      'text': '中文测试👩‍💻',
      'mode': 5,
      'size': 18,
      'color': 0xfffe0302,
      'colors': [0xffffffff, 0xfffe0302, 0],
      if (live) 'reply': '@nickname ',
    });
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final layout = (await overlay.invokeMapMethod('composerLayout'))!;
    final width = (layout['safe'] as num).clamp(0, live ? 640 : 450);
    if (layout['width'] != width || layout['live'] != live || layout['button'] != 36) {
      throw StateError('Unexpected composer geometry $layout');
    }
    if (!live) {
      final preview = layout['picker'];
      if (preview?['hex'] != '3A252C' || preview?['partial'] != true ||
          (preview?['components'] as List).join(',') != '58,245,44') {
        throw StateError('RGB picker and hex preview disagree $layout');
      }
    }
    await overlay.invokeMethod('closePanel');
    final result = await composer;
    if (result == null ||
        result['action'] != 'cancel' ||
        result['text'] != '中文测试👩‍💻' ||
        (live && result['reply'] != true) ||
        (!live && (result['mode'] != 5 || result['size'] != 18 ||
            result['color'] != 0xfffe0302))) {
      throw StateError('Composer did not preserve draft');
    }
  }
  record('Swift VOD and live composer drafts OK');
  record('Swift composer geometry, RGB preview and cancellation OK');
  final coins = overlay.invokeMapMethod('coins', {
    'two': true,
    'oneEnabled': true,
    'twoEnabled': false,
    'text': '已投1枚硬币',
    'images': {
      'one': 'assets/images/paycoins/ic_coins_one.png',
      'two': 'assets/images/paycoins/ic_coins_two.png',
      'single': 'assets/images/paycoins/ic_22_mario.png',
      'close': 'assets/images/paycoins/ic_panel_close.png',
      'box': 'assets/images/paycoins/ic_pay_coins_box.png',
      'invalid': '../invalid.png',
    },
  });
  await Future<void>.delayed(const Duration(milliseconds: 250));
  final artwork = (await overlay.invokeMapMethod('diagnostics'))?['coinAssets'];
  final carousel = (await overlay.invokeMapMethod('coinPages'))!;
  if (carousel['count'] != 2 || carousel['enabled'] != false ||
      carousel['before'][0] != 100 || carousel['before'][1] != 70 ||
      carousel['after'][0] != 70 || carousel['after'][1] != 100) {
    throw StateError('Coin sizing and disabled selection failed $carousel');
  }
  record('Swift coin carousel and disabled selection OK');
  await overlay.invokeMethod('closePanel');
  if ((await coins) != null || artwork != 5) {
    throw StateError('Coin panel cancellation or artwork lookup failed ($artwork)');
  }
  final fav = overlay.invokeMapMethod('panel', {
    'request': 8, 'title': '添加到收藏夹',
    'rows': [
      {'label':'新建收藏夹', 'placement':'header'},
      {'label':'默认收藏夹', 'toggle':true,'value':true,'check':play,'empty':play},
      {'label':'取消', 'placement':'footer'},
      {'label':'完成', 'selected':true, 'placement':'footer'},
    ],
  });
  await Future<void>.delayed(const Duration(milliseconds: 150));
  await overlay.invokeMethod('closePanel');
  if ((await fav)?['index'] != -1) throw StateError('Favorite cancellation');
  record('Swift coin artwork and favorite cancellation OK');
  final library = overlay.invokeMapMethod('panel', {
    'request': 10,
    'library': true,
    'title': '合集',
    'current': 1,
    'sortable': true,
    'tabs': [
      {'title': '分区 1', 'items': <Map>[]},
      {
        'title': '分区 2',
        'items': [
          {
            'title': '正在播放',
            'current': true,
            'parts': [
              {'title': 'P1'}, {'title': 'P2', 'current': true},
            ],
          },
          for (var i = 0; i < 14; i++)
            {'title': '下一集 $i', 'duration': '2:00', 'enabled': true},
        ],
      },
    ],
  });
  await Future<void>.delayed(const Duration(milliseconds: 150));
  Future<Map> tabAt(int page) async {
    for (var attempt = 0; attempt < 30; attempt++) {
      final sample = await overlay.invokeMapMethod('tabSample');
      if (sample?['page'] == page) return sample!;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    throw StateError('Page did not settle on tab $page');
  }
  final initialTab = await tabAt(1);
  await overlay.invokeMethod('tabSample', {'offset': 104.0, 'page': 0});
  final emptyTab = await tabAt(0);
  await overlay.invokeMethod('tabSample', {'page': 1});
  final restoredTab = await tabAt(1);
  if (initialTab['height'] != 48 || emptyTab['items'] != 0 ||
      restoredTab['items'] != 15 || (restoredTab['offset'] - 104).abs() > 0.5) {
    throw StateError('Episode tab did not restore position $initialTab $emptyTab $restoredTab');
  }
  record('Swift elastic tab paging and independent episode offsets OK');
  await overlay.invokeMethod('closePanel');
  if ((await library)?['index'] != -1) {
    throw StateError('Stale library selection after dismissal');
  }
  record('Swift tabbed episode library and part rail OK');
  final downloads = {
    'quality': ['1080P', '4K'],
    'qualityIndex': 1,
    'audio': ['高'],
    'audioIndex': 0,
    'captions': true,
    'captionIcon': play,
    'network': play,
  };
  final cache = overlay.invokeMapMethod('panel', {
    'request': 11, 'title': '离线缓存', 'library': true, 'downloads': downloads,
    'tabs': [
      {
        'items': [{'title': '测试缓存', 'current': true, 'enabled': true}],
      },
    ],
    'tools': [{'label':'缓存全部'}, {'label':'查看缓存'}],
  });
  await Future<void>.delayed(const Duration(milliseconds: 120));
  await overlay.invokeMethod('libraryUpdate', {
    'request':11, 'index':0, 'entry':{'title':'测试缓存','downloaded':true},
  });
  await overlay.invokeMethod('libraryUpdate', {
    'request':11, 'downloads':{...downloads,'wifi':true,'qualityIndex':0},
  });
  await overlay.invokeMethod('closePanel');
  if ((await cache)?['index'] != -1) throw StateError('Cache cancellation');
  record('Swift cache panel, quality and queued row updates OK');
  const author = {
    'title': '作者', 'note': '段落一\n带有中文和 emoji 的笔记 👩‍💻', 'badge': 'Lv6',
    'duration': '12:34', 'enabled': true, 'hold': true,
  };
  final notes = overlay.invokeMapMethod('panel', {
    'request': 12, 'title': '笔记', 'library': true, 'kind': 'notes',
    'tools': [{'label': '刷新'}, {'label': '开始记笔记'}],
    'tabs': [{'items': [author]}],
  });
  await Future<void>.delayed(const Duration(milliseconds: 120));
  await overlay.invokeMethod('closePanel');
  if ((await notes)?['index'] != -1) throw StateError('Notes cancellation');
  final rank = overlay.invokeMapMethod('panel', {
    'request': 13, 'title': '贡献榜', 'library': true, 'kind': 'rank', 'lazy': true,
    'tabs': [{'title': '在线', 'items': []}, {'title': '日榜', 'items': []}],
  });
  final request = await firstTab.future.timeout(const Duration(seconds: 5));
  if (request['library'] != 'section' || request['request'] != 13 ||
      request['index'] != 0 || request['sectionVersion'] != 0) {
    throw StateError('Invalid rank request $request');
  }
  await overlay.invokeMethod('libraryUpdate', {
    'request': 13, 'section': 0, 'sectionVersion': 1,
    'tab': {'title': '在线', 'items': [author]},
  });
  await Future<void>.delayed(const Duration(milliseconds: 120));
  await overlay.invokeMethod('tabSample', {'page': 1});
  final daily = await tabAt(1);
  await overlay.invokeMethod('tabSample', {'page': 0});
  final viewers = await tabAt(0);
  if (daily['height'] != 45 || viewers['items'] != 1 || sections.join(',') != '0,1') {
    throw StateError('Live rank tab failed to preserve section state $daily $viewers $sections');
  }
  await overlay.invokeMethod('closePanel');
  if ((await rank)?['index'] != -1) throw StateError('Rank cancellation');
  overlay.setMethodCallHandler(null);
  record('Swift notes and live contribution rank response OK');
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final chat = {
    'id': 77, 'message': '直播留言 👩‍💻', 'end': now + 60, 'width': 235.0,
    'name': '观众', 'medal': '粉丝 12', 'price': '￥50', 'date': '12:34',
    'bottom': 0xff32749b, 'top': 0xfffefefe,
  };
  await overlay.invokeMethod('superChat', chat);
  await WidgetsBinding.instance.endOfFrame;
  final card = await overlay.invokeMethod<Uint8List>('superChatImage', {'id': 77});
  if (card == null || card.length < 1024 || card[0] != 137 || card[1] != 80) {
    throw StateError('Missing PNG for live card');
  }
  final codec = await ui.instantiateImageCodec(card);
  final decoded = (await codec.getNextFrame()).image;
  if (decoded.width != 1200 || decoded.height <= 183) {
    throw StateError('Incorrect live card size');
  }
  decoded.dispose();
  codec.dispose();
  await overlay.invokeMethod('superChat', {...chat, 'id': 78});
  await overlay.invokeMethod('superChatResume', {'id': 77});
  if (await overlay.invokeMethod('superChatImage', {'id': 77}) != null ||
      (await overlay.invokeMapMethod('diagnostics'))?['superChat'] != 78) {
    throw StateError('Stale super chat request');
  }
  await overlay.invokeMethod('superChat', {});
  record('Swift live card PNG and stale callback rejection OK');
  final liveHeader = {
    'title': '直播间很长很长很长很长很长很长的标题，用来检查按钮的位置',
    'live': true,
    'liveDetails': ['主播', '12人', '高能观众(5)', '刚刚开播'],
    'subtitleIndex': 2,
    'subtitleAction': 'audience',
    'right': [{...play, 'id': 'liveMore', 'width': 30.0}],
  };
  final liveMenu = {
    'visible': true, 'live': true, 'removeSafeArea': true, 'thin': 'alwaysShow',
    'top': liveHeader,
    'bottom': {
      'liveBottom': true,
      'left': [play],
      'right': [
        {...play, 'id': 'block', 'width': 34.0},
        {...play, 'id': 'dmToggle', 'width': 34.0},
      ],
    },
  };
  await overlay.invokeMethod('controls', liveMenu);
  Future<Map> heading() async => (await overlay.invokeMapMethod('titleSample'))!;
  final heading1 = await heading();
  await overlay.invokeMethod('controls', {
    ...liveMenu,
    'top': {...liveHeader, 'liveDetails': ['主播', '123人', '高能观众(50)', '刚刚开播']},
  });
  final heading2 = await heading();
  await overlay.invokeMethod('controls', {...liveMenu, 'visible': false});
  final muted = await heading();
  await overlay.invokeMethod('controls', liveMenu);
  final resumed = await heading();
  for (final header in [heading1, heading2, resumed]) {
    final gaps = header['gaps'] as List;
    if (header['height'] != 37 || gaps.length != 3 || gaps.any((g) => g != 10) ||
        header['target'] != 2 || header['scrolling'] != true || header['epoch'] <= 0 ||
        header['epoch'] != heading1['epoch'] || muted['scrolling'] != false) {
      throw StateError('Live title or audience hit area mismatch $header $muted');
    }
  }
  record('Swift live metadata spacing, rank hit area and marquee continuity OK');
  final live = await overlay.invokeMapMethod('diagnostics');
  final frames = live?['frames'] as Map?;
  bool frame(String key, double x, double width, double height) {
    final rect = frames?[key] as List?;
    return rect != null && (rect[0] - x).abs() < 0.01 &&
        (rect[2] - width).abs() < 0.01 && (rect[3] - height).abs() < 0.01;
  }
  if (live?['progress'] != false || live?['thin'] != false ||
      !frame('liveMore', 276, 30, 30) || !frame('playOrPause', 14, 42, 34) ||
      !frame('block', 235, 34, 30) || !frame('dmToggle', 272, 34, 30)) {
    throw StateError('Live controls misplaced $live');
  }
  record('Swift live navigation, bottom inset and danmaku spacing OK');
  await overlay.invokeMethod('controls', {...menu, 'visible': false});
  if ((await overlay.invokeMapMethod('diagnostics'))?['thin'] != true) {
    throw StateError('Missing thin bar');
  }
  record('Swift player bars, icon fonts, progress visibility and panel teardown OK');
}

/// Use the production session, event filter, frame host and Swift transport.
/// PQ and HLG validate the actual media stream over HTTP; simulated hardware
/// is not used to certify a physical HDR display.
Future<void> testSystem(String docs, void Function(String) record) async {
  final host = Object();
  Future<DashSystemPrepareResult> paired(String file) =>
      prepareCachedDashSystemInput(
        video: File('$docs/$file.mp4'), audio: File('$docs/aac.mp4'),
        frameRate: 25, isCancelled: () => false, isLocalVerification: false,
      );
  for (final range in ['pq', 'hlg']) {
    final prepared = await paired(range);
    if (prepared.input.sdrCaptureRate != null) {
      throw StateError('HDR must not install an SDR video output');
    }
    final local = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final url = Uri.parse(prepared.input.channelArguments['manifestUrl'] as String);
      final master = await (await local.getUrl(url)).close();
      final text = await master.transform(utf8.decoder).join();
      if (!text.contains('VIDEO-RANGE=${range.toUpperCase()}')) {
        throw StateError('Incorrect range declaration');
      }
      for (final track in ['video', 'audio']) {
        final entry = track == 'video' ? prepared.videoTrack : prepared.audioTrack;
        for (var i = 0; i < entry.segments.length; i++) {
          final res = await (await local.getUrl(url.resolve('$track-$i.m4s'))).close();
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
    record('Swift $range HLS manifest and both tracks OK');
  }
  for (final file in [true, false]) {
    final input = file ? LocalSystemInput.tryCreate('$docs/sdr.mp4')! :
        (await paired('avc')).input;
    var session = SystemPlayerSession.create(input, host);
    var state = session.state;
    final name = file ? 'file' : 'dual-track HLS';
    void mount(int generation) {
      runApp(Directionality(
        key: ValueKey((session.id, generation)),
        textDirection: TextDirection.ltr,
        child: Center(child: SizedBox(
          width: generation == 1 ? 320 : 350,
          height: 192, child: session.buildView(),
        )),
      ));
    }
    Future<int> ready(int previous) async {
      for (var i = 0; i < 60; i++) {
        final value = await session.evidence();
        final revision = value['attachment'] as int? ?? 0;
        if (value['boundLayers'] == 1 && value['activeViews'] == 1 &&
            revision > previous && value['layerReady'] == true &&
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
      if (image == null) throw StateError('No AVPlayer screenshot at ${state.position}');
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
        if (expected < 20) throw StateError('Incorrect AVPlayer frame ($red, $expected)');
      } finally {
        image.dispose();
      }
    }
    try {
      record('Opening AVPlayer $name');
      final viewport = session.viewport!;
      const geometry = MethodChannel('piliplus/viewport');
      Future<bool?> masked() =>
          geometry.invokeMethod<bool>('isMasked', {'viewport': viewport.id});
      viewport.startup(visible: true);
      mount(1);
      await session.open(start: const Duration(milliseconds: 160));
      final revision = await ready(0);
      if (await masked() != true) throw StateError('Missing initial native mask');
      viewport.startup(visible: false);
      if (await masked() != false) throw StateError('Initial mask still visible');
      if (!state.itemReady || !state.layerReady || state.duration.inMilliseconds < 1500) {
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
      await session.setRate(1.25);
      await session.play();
      if (state.position.inMilliseconds < 460) {
        await session.changes.firstWhere((_) => state.position.inMilliseconds >= 460)
            .timeout(const Duration(seconds: 5));
      }
      await session.pause();
      if (!await session.seek(const Duration(milliseconds: 800))) {
        throw StateError('Could not seek on $name');
      }
      final stats = await session.performance();
      if (stats?['seekCount'] != 1 || (stats?['seekMs'] as List?)?.length != 1 ||
          stats?['stallNotifications'] is! int) {
        throw StateError('Missing AVPlayer seek timing');
      }
      if (!file) {
        await checkFrame(red: true);
        record('AVPlayer SDR repeated paused capture and post-seek pixel check OK');
      }
      mount(2);
      await ready(revision);
      if (await masked() != false) throw StateError('Old mask reappeared on remount');
      if (state.error != null || state.playing ||
          (state.position.inMilliseconds - 800).abs() > 220) {
        throw StateError('AVPlayer $name state lost on remount');
      }
      record('AVPlayer $name open, 1.25x, pause, seek and single-layer remount OK');

      if (!file) {
        // Inject a terminal failure at the same boundary as the Dart error
        // listener. Both the old and the replacement HLS leases are real.
        final old = session;
        final trip = IosForegroundRecovery(
          session: old.id,
          position: state.position,
          wantsPlay: false,
        )..leave(hidden: true)..fail();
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
        if (!old.released || session.id == old.id || !health.ready ||
            health.playing || health.failed ||
            (health.position - trip.position).inMilliseconds.abs() > 220) {
          throw StateError('Failed to restore paused HLS item: $health');
        }
        await checkFrame(red: true);
        record('AVPlayer injected failure, fresh dual-track HLS lease and paused frame OK');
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
        if (decision != IosReturnAction.healthy || health.failed || !health.ready ||
            starts != (intent ? 1 : 0) || health.playing != intent ||
            (intent && health.position.inMilliseconds <= 950)) {
          throw StateError('Unexpected $name return $intent: $decision $starts $health');
        }
      }
      await session.pause();
      record('AVPlayer $name foreground bridge, paused intent and advancing clock OK');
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
  runApp(Directionality(
    textDirection: TextDirection.ltr,
    child: Navigator(key: nav, onGenerateRoute: (_) => page),
  ));
  await WidgetsBinding.instance.endOfFrame;
  Future<_RoutePlayer> reopen(Duration position) async {
    final tracks = await prepareCachedDashSystemInput(
      video: File('$docs/avc.mp4'), audio: File('$docs/aac.mp4'),
      frameRate: 25, isCancelled: () => false, isLocalVerification: false,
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
      if (wasPlaying != playing) throw StateError('Unexpected initial play state');
      final next = _RoutePlayer(LocalSystemInput.tryCreate('$docs/sdr.mp4')!, Object());
      final other = PageRouteBuilder<void>(pageBuilder: (_, _, _) => next.view());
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
      record('AVPlayer route return ${playing ? "playing" : "paused"} at '
          '${saved.inMilliseconds}ms, frame, ${_flutter ? "Flutter controls" : "HUD"} and playback OK');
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
  late final hud = IosPresentation(
    engine: session.id,
    viewport: session.viewport!.id,
    live: false,
    interactive: true,
    onAction: (_, _) => null,
  )..set('controls', {
    'visible': true,
    'bottom': {
      'left': [{'id': 'play', 'text': '播放', 'width': 44.0}],
    },
  });

  Widget view() => Center(child: SizedBox(
    width: 320,
    height: 192,
    child: Stack(fit: StackFit.expand, children: [
      session.buildView(),
      if (_flutter)
        SmokeControls(
          key: controls,
          playing: () => session.state.playing,
          changes: session.changes.map((_) => session.state.playing),
          play: session.play,
          pause: session.pause,
        )
      else
        hud.buildView(size: const Size(320, 192)),
    ]),
  ));

  Future<void> open(Duration position) async {
    await session.open(start: position);
    await session.setVolume(0);
    final state = session.state;
    for (var i = 0; i < 80; ++i) {
      final layer = await session.evidence();
      if (layer['boundLayers'] == 1 && layer['activeViews'] == 1 &&
          state.itemReady && state.layerReady && !state.playing &&
          (state.position - position).abs().inMilliseconds < 220) {
        if (_flutter) {
          await controls.currentState!.checkMotion();
          return;
        }
        final buttons = await hud.request<Map>('diagnostics');
        final canvas = await hud.request<Map>('stats');
        if (canvas?['attached'] == true && buttons?['visible'] == true &&
            (buttons?['controls'] as List?)?.contains('play') == true &&
            buttons?['restore'] == false) {
          return;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    throw StateError('Route layer, controls or position missing at $position '
        '(actual ${state.position}, ${await session.evidence()}, '
        '${_flutter ? controls.currentState : await hud.request<Map>("diagnostics")})');
  }

  Future<void> playAndCheck() async {
    final target = session.state.position + const Duration(milliseconds: 200);
    if (_flutter) {
      await controls.currentState!.onDoubleTapCenter();
      await controls.currentState!.checkPlaying(true);
    } else {
      await session.play();
    }
    bool advanced() => session.state.playing && session.state.position >= target;
    if (!advanced()) {
      await session.changes.firstWhere((_) => advanced())
          .timeout(const Duration(seconds: 6));
    }
  }

  Future<void> close() {
    if (!_flutter) hud.dispose();
    return session.release();
  }
}

Future<void> testListening(String clip, void Function(String) record) async {
  final audio = await IosMpvPlayer.audio(owner: Object(), options: {'ao': 'null'});
  try {
    final output = IosSdrOutput(audio);
    if (output.buildView() is! SizedBox) throw StateError('Unexpected video host');
    await audio.applyGain(1.25, 'alimiter=level_in=1.953:limit=1:level=0');
    if (audio.hasAudioLimiter) {
      if (!audio.getProperty('af').contains('alimiter') || audio.state.volume != 100) {
        throw StateError('Native limiter unavailable');
      }
    } else {
      if (audio.state.volume != 125) throw StateError('Missing native software gain');
      await audio.applyGain(3, null);
      if (audio.state.volume != 300) throw StateError('Clamped 300% gain');
      await audio.applyGain(1.25, null);
    }
    record('Swift audio gain acknowledged, limiter=${audio.hasAudioLimiter}');
    for (var i = 0; i < 2; i++) {
      if (i == 1) {
        await audio.applyGain(1, null);
        if (audio.state.volume != 100) throw StateError('Gain reset failed');
      }
      await audio.open(Media(clip, start: const Duration(milliseconds: 200)), play: false);
      await audio.setRate(1.25);
      await audio.play();
      if (audio.state.position.inMilliseconds < 650) {
        await audio.stream.position.firstWhere((p) => p.inMilliseconds >= 650)
            .timeout(const Duration(seconds: 10));
      }
      await audio.pause();
      await audio.refresh();
      if (audio.state.width != 0 || audio.state.height != 0 ||
          audio.getProperty('vid') != 'no' ||
          audio.getProperty('vo-configured') == 'yes' ||
          audio.state.audioParams.sampleRate != 48000 ||
          output.id.value != null) {
        throw StateError('Unexpected listening output on pass $i');
      }
    }
    record('Swift listening mode: 2 loads, 48kHz, no video host or decoder OK');
  } finally {
    await audio.dispose();
  }
}

Future<void> testNative(String clip, void Function(String) record) async {
  record('Opening Swift mpv');
  final player = await IosMpvPlayer.create(
    owner: Object(),
    configuration: const PlayerConfiguration(
      vo: 'libmpv',
      options: {
        'ao': 'null',
        'vid': 'no',
        'hwdec': 'no',
        'scale': 'bilinear',
        'dscale': 'bilinear',
        'dither': 'no',
        'hdr-compute-peak': 'no',
        'correct-downscaling': 'no',
        'linear-downscaling': 'no',
        'sigmoid-upscaling': 'no',
      },
    ),
  );
  try {
    final output = IosSdrOutput(player);
    final controls = GlobalKey<SmokeControlsState>();
    final captions = GlobalKey<SubtitleViewState>();
    final hud = Completer<int>();
    void mount(int order) => runApp(
      Directionality(
        key: ValueKey(order),
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 320, height: 192,
            child: Stack(fit: StackFit.expand, children: [
              output.buildView(),
              if (order == 2 && _flutter)
                SubtitleView(
                  key: captions,
                  controller: output,
                  configuration: const SubtitleViewConfiguration(),
                ),
              if (order == 2 && _flutter)
                SmokeControls(
                  key: controls,
                  playing: () => player.state.playing,
                  changes: player.stream.playing,
                  play: () => player.play(),
                  pause: () => player.pause(),
                )
              else if (order == 2)
                UiKitView(
                  viewType: 'piliplus/player-hud',
                  creationParams: {'engine': player.handle, 'controls': true},
                  creationParamsCodec: const StandardMessageCodec(),
                  onPlatformViewCreated: hud.complete,
                ),
            ]),
          ),
        ),
      ),
    );
    output.viewport.configure(
      fit: 'contain',
      angle: 0,
      flipX: false,
      flipY: false,
      shrink: false,
    );
    mount(1);
    await WidgetsBinding.instance.endOfFrame;
    record('Swift host attached');
    player.stream.error.listen((e) => record('Native engine error $e'));
    await player.open(Media(clip), play: false);
    await output.waitUntilFirstFrameRendered.timeout(
      const Duration(seconds: 20),
    );
    await player.refresh();
    record('Swift first frame');
    if (player.state.width != 160 ||
        player.state.height != 96 ||
        player.state.audioParams.sampleRate != 48000 ||
        output.id.value != null ||
        player.getProperty('current-vo') != 'libmpv') {
      throw StateError(
        'Invalid Swift output ${player.state.width}x${player.state.height} '
        'audio=${player.state.audioParams.sampleRate} '
        'texture=${output.id.value} vo=${player.getProperty("current-vo")}',
      );
    }
    await player.setRate(1.5);
    await player.play();
    await player.stream.position
        .firstWhere((v) => v.inMilliseconds > 300)
        .timeout(const Duration(seconds: 10));
    await player.pause();
    await player.seek(const Duration(milliseconds: 1300));
    // Mount only after the final paused snapshot. No subsequent playing or
    // subtitle delta should be needed to reconstruct a paused overlay clock.
    for (var i = 0; i < 100; i++) {
      if ((await player.performance())?['seekCount'] == 1 &&
          !player.state.playing &&
          (player.state.position.inMilliseconds - 1300).abs() <= 100) {
        break;
      }
      if (i == 99) throw StateError('Paused seek did not settle');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    mount(2);
    await WidgetsBinding.instance.endOfFrame;
    MethodChannel? overlay;
    if (_flutter) {
      await controls.currentState!.checkMotion();
      if ((player.state.position.inMilliseconds - 1300).abs() > 100) {
        throw StateError('Flutter controls lost the paused seek position');
      }
      await player.setSubtitleTrack(SubtitleTrack(
        'memory://WEBVTT\n\n00:00:00.000 --> 00:00:03.900\nFlutter subtitle\n',
        'test', 'en', uri: true,
      ));
      await controls.currentState!.onDoubleTapCenter();
    } else {
      overlay = MethodChannel('piliplus/player-hud/${await hud.future}');
      await overlay.invokeMethod('sync', {'media': 0.0, 'rate': 1.0});
      final restored = await overlay.invokeMapMethod('stats');
      if (restored?['rate'] != 0 ||
          ((restored?['media'] as num? ?? 0) - 1.3).abs() > 0.1) {
        throw StateError('Paused HUD did not recover the native clock');
      }
      record('Reattached overlay retained paused seek despite stale Flutter time');
      await player.play();
    }
    await player.stream.position
        .firstWhere((v) => v.inMilliseconds > 1600)
        .timeout(const Duration(seconds: 10));
    if (_flutter) {
      await controls.currentState!.checkPlaying(true);
      await controls.currentState!.onDoubleTapCenter();
      await controls.currentState!.checkPlaying(false);
      if (!captions.currentState!.subtitle.toString().contains('Flutter subtitle')) {
        throw StateError('Missing Flutter subtitle after Swift mpv reattachment');
      }
      record('Flutter controls over Swift mpv: slide, paused seek, play/pause and subtitles OK');
    } else {
      await player.pause();
    }
    final stats = await player.performance();
    if (stats?['seekCount'] != 1 || (stats?['seekMs'] as List?)?.length != 1) {
      throw StateError('Missing Swift mpv restart timing');
    }
    if (overlay != null) {
      final preview = overlay.invokeMethod<Uint8List>('screenshot', {'border': 0xff000000});
      for (var i = 0; i < 50; i++) {
        if ((await overlay.invokeMapMethod('diagnostics'))?['screenshot'] == true) break;
        if (i == 49) throw StateError('Missing native screenshot preview');
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
      await overlay.invokeMethod('closePanel');
      if ((await preview)?.isEmpty != true) throw StateError('Preview not cancelled');
      record('Swift screenshot preview and cancellation without saving OK');
    }
    final image = await player.screenshot();
    if (image == null || image.width != 160 || image.height != 96) {
      throw StateError('No native screenshot');
    }
    try {
      final pixels = await image.toByteData();
      if (pixels == null) throw StateError('Unreadable SDR frame');
      var red = 0, blue = 0, green = 0;
      for (var i = 0; i < pixels.lengthInBytes; i += 4) {
        final r = pixels.getUint8(i);
        final g = pixels.getUint8(i + 1);
        final b = pixels.getUint8(i + 2);
        if (r > g + 64 && r > b + 64) red++;
        if (g > r + 64 && g > b + 64) green++;
        if (b > r + 64 && b > g + 64) blue++;
      }
      if (red < 50 || green < 50 || blue < 50) {
        throw StateError('Missing SDR color bars ($red/$green/$blue)');
      }
      record('Swift capture contains red, green and blue bars');
    } finally {
      image.dispose();
    }
    record(
      'Swift SDR 160x96, 48kHz, texture=null, seek, reattach and screenshot OK',
    );
  } finally {
    runApp(const SizedBox.shrink());
    await WidgetsBinding.instance.endOfFrame;
    await player.dispose();
    await player.dispose();
  }
}
