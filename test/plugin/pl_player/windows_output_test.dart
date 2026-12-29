import 'dart:ui' as ui;

import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/windows_output.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

class _Player extends Fake implements NativePlayer {
  final fields = <String, String>{
    'track-list/count': '1',
    'video-params/gamma': 'pq',
    'video-target-params/gamma': 'pq',
    'video-target-params/primaries': 'bt.2020',
    'vo-configured': 'yes',
    'current-vo': 'gpu-next',
    'video-frame-info/picture-type': 'I',
  };

  @override
  Future<void> stop({bool open = false, bool synchronized = true}) async =>
      fields.remove('current-vo');
  @override
  Future<void> dispose() async {}
  @override
  void setProperty(String key, String value) {
    fields[key] = value;
    if (key == 'target-colorspace-hint') {
      fields['video-target-params/gamma'] = value == 'yes' ? 'pq' : 'srgb';
      fields['video-target-params/primaries'] = value == 'yes'
          ? 'bt.2020'
          : 'bt.709';
    }
  }

  final commands = <List<String>>[];
  @override
  Future<void> command(List<String> args) async {
    commands.add(args);
    fields['video-out-params/gamma'] = 'hlg';
    fields['video-out-params/colormatrix'] = 'bt.2020-ncl';
  }

  @override
  String getProperty(String property) => fields[property] ?? '';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('piliplus/windows_hdr');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  bool? active;
  setUp(() {
    active = true;
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'display') return {'hdrActive': active};
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('display query tolerates a missing host channel', () async {
    expect(await queryDisplay(), {'hdrActive': true});
    expect(calls.single.method, 'display');
    messenger.setMockMethodCallHandler(channel, null);
    expect(await queryDisplay(), isEmpty);
  });

  _Player profile5() {
    final player = _Player();
    player.fields.addAll({
      'video-params/colormatrix': 'dolbyvision',
      'video-out-params/colormatrix': 'dolbyvision',
      'video-out-params/primaries': 'bt.2020',
      'video-out-params/gamma': 'pq',
      'vo-passes': '{"fresh":[{"desc":"color decoding, reshaping","count":0}]}',
    });
    return player;
  }

  test(
    'tone maps PQ and DV without changing tracks on SDR or unknown displays',
    () async {
      for (final state in [false, null]) {
        active = state;
        for (final mode in [
          null,
          DolbyPlayback.profile5,
          DolbyPlayback.profile84,
        ]) {
          final player = profile5();
          player.fields.addAll({
            'video-target-params/gamma': 'gamma2.2',
            'video-target-params/primaries': 'bt.709',
          });
          final output = WindowsOutput(player, 105);
          expect(await output.checkOutput(() => true, dolbyMode: mode), isNull);
          expect(output.target, 'SDR');
          expect(output.reshapingVerified, mode != null);
          expect(player.commands, isEmpty);
        }
      }
    },
  );

  test(
    'stale PQ on SDR forces same-track sRGB until HDR is available',
    () async {
      active = false;
      final player = profile5();
      final output = WindowsOutput(player, 108);
      expect(
        await output.checkOutput(() => true, dolbyMode: DolbyPlayback.profile5),
        isNull,
      );
      expect(output.target, 'SDR');
      expect(player.fields['target-colorspace-hint'], 'no');
      expect(output.reshapingVerified, isTrue);
      output.watchDisplay(fail);
      active = true;
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('displayChanged')),
        (_) {},
      );
      await Future<void>.delayed(const Duration(milliseconds: 650));
      expect(output.target, 'HDR');
      expect(player.fields['target-colorspace-hint'], 'yes');
      expect(player.commands, isEmpty);
      await output.close();
    },
  );

  test('a monitor change preserves the player and Dolby metadata', () async {
    final player = profile5();
    final output = WindowsOutput(player, 106);
    expect(
      await output.checkOutput(() => true, dolbyMode: DolbyPlayback.profile84),
      isNull,
    );
    output.watchDisplay(fail);
    for (final hdr in [false, true]) {
      active = hdr;
      player.fields.addAll({
        'video-target-params/gamma': hdr ? 'pq' : 'gamma2.2',
        'video-target-params/primaries': hdr ? 'bt.2020' : 'bt.709',
      });
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('displayChanged')),
        (_) {},
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(output.display['hdrActive'], hdr);
      expect(output.target, hdr ? 'HDR' : 'SDR');
      expect(output.ready.value, isTrue);
      expect(output.reshapingVerified, isTrue);
    }
    expect(player.commands, isEmpty);
    await output.close();
  });

  test(
    'Profile 8.4 recovers in place on missing or interrupted reshaping',
    () async {
      for (final startup in [true, false]) {
        final player = profile5();
        if (startup) player.fields['vo-passes'] = '{}';
        final output = WindowsOutput(player, 107);
        expect(
          await output.checkOutput(
            () => true,
            dolbyMode: DolbyPlayback.profile84,
          ),
          isNull,
        );
        if (!startup) {
          output.watchDisplay(fail);
          player.fields['vo-passes'] = '{}';
          await Future<void>.delayed(const Duration(milliseconds: 850));
        }
        expect(output.ready.value, isTrue);
        expect(output.mode, DolbyPlayback.hlg);
        expect(output.reshapingVerified, isFalse);
        expect(player.commands, [
          ['vf', 'add', '@piliplus-bl:format=dolbyvision=no'],
        ]);
        await output.close();
      }
    },
  );

  test('Profile 5 requires a fresh reshaping pass and DV frame metadata', () async {
    for (final (key, value) in [
      ('vo-passes', 'not json'),
      (
        'vo-passes',
        '{"fresh":[{"desc":"color decoding"}],"redraw":[{"desc":"reshaping"}]}',
      ),
      ('vo-passes', '{"fresh":[{"desc":"no reshaping"}]}'),
      ('video-out-params/colormatrix', 'bt.2020-ncl'),
      ('video-params/colormatrix', 'bt.709'),
      ('video-out-params/gamma', 'hlg'),
      ('video-target-params/gamma', 'bt.1886'),
    ]) {
      final player = profile5()..fields[key] = value;
      final output = WindowsOutput(player, 100);
      var current = true;
      final check = output.checkOutput(
        () => current,
        dolbyMode: DolbyPlayback.profile5,
      );
      current = false;
      expect(await check, '已取消');
      expect(output.ready.value, isFalse);
      expect(output.reshapingVerified, isFalse);
    }
    expect(calls, isEmpty);
  });

  test(
    'loss of Profile 5 metadata hides video and reports failure once',
    () async {
      final player = profile5();
      final output = WindowsOutput(player, 101);
      expect(
        await output.checkOutput(() => true, dolbyMode: DolbyPlayback.profile5),
        isNull,
      );
      expect(output.reshapingVerified, isTrue);
      expect(output.ready.value, isTrue);
      final reasons = <String>[];
      output.watchDisplay(reasons.add);
      player.fields['vo-passes'] = '{"fresh":[]}';
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(output.ready.value, isFalse);
      expect(output.reshapingVerified, isFalse);
      expect(reasons, hasLength(1));
      expect(calls.last.arguments, [101, 0, 0, 0, 0]);
    },
  );

  test('8.4 verifies post-filter HLG despite pre-filter PQ', () async {
    final player = _Player();
    player.fields.addAll({
      'video-out-params/gamma': 'hlg',
      'video-out-params/primaries': 'bt.2020',
      'video-out-params/colormatrix': 'bt.2020-ncl',
    });
    final output = WindowsOutput(player, 94);
    expect(
      await output.checkOutput(() => true, dolbyMode: DolbyPlayback.hlg),
      isNull,
    );
    expect(output.ready.value, isTrue);
    final rejected = WindowsOutput(player, 95);
    var current = true;
    final pending = rejected.checkOutput(
      () => current,
      dolbyMode: DolbyPlayback.hdr10,
    );
    current = false;
    expect(await pending, '已取消');
    expect(rejected.ready.value, isFalse);
  });

  test('stale result never reveals the video', () async {
    final output = WindowsOutput(_Player(), 91);
    var current = true;
    final result = output.checkOutput(() => current);
    current = false;
    expect(await result, '已取消');
    expect(output.ready.value, isFalse);
  });

  test('missing frame is not a successful output', () async {
    final player = _Player()..fields.remove('video-frame-info/picture-type');
    final output = WindowsOutput(player, 92);
    var current = true;
    final result = output.checkOutput(() => current);
    current = false;
    expect(await result, '已取消');
    expect(output.ready.value, isFalse);
    expect(calls, isEmpty);
  });

  testWidgets('clipping a scrolled video keeps the full native viewport', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final output = WindowsOutput(_Player(), 110)..ready.value = true;
    Widget build(double offset) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 100,
          height: 80,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: 160,
              maxWidth: 160,
              minHeight: 90,
              maxHeight: 90,
              child: Transform.translate(
                offset: Offset(0, offset),
                child: WindowsVideoArea(output),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(build(-20));
    expect(calls.last.arguments, [110, 0, -20, 160, 70, 0, 0, 100, 70]);
    await tester.pumpWidget(build(-100));
    expect(calls.last.arguments, [110, 0, 0, 0, 0]);
  });

  testWidgets('only the video rectangle clears and overlay remains opaque', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    final output = WindowsOutput(_Player(), 93);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: Stack(
          textDirection: TextDirection.ltr,
          children: [
            const Positioned.fill(child: ColoredBox(color: Color(0xff000000))),
            Positioned(
              left: 5,
              top: 10,
              width: 50,
              height: 30,
              child: WindowsVideoArea(output),
            ),
            const Positioned(
              left: 10,
              top: 15,
              width: 5,
              height: 5,
              child: ColoredBox(color: Color(0xffffffff)),
            ),
          ],
        ),
      ),
    );
    expect(calls.last.arguments, [93, 0, 0, 0, 0]);
    output.ready.value = true;
    await tester.pump();
    expect(calls.last.arguments, [93, 10, 20, 110, 80]);
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      int pixel(int x, int y) => bytes.getUint32((y * image.width + x) * 4);
      expect(pixel(2, 2), 0x000000ff);
      expect(pixel(20, 20), 0);
      expect(pixel(11, 16), 0xffffffff);
      image.dispose();
    });
    await tester.pumpWidget(const SizedBox.shrink());
    expect(calls.last.arguments, [93, 0, 0, 0, 0]);
  });
}
