import 'dart:ui' as ui;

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
  String getProperty(String property) => fields[property] ?? '';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('piliplus/windows_hdr');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'display') return {'hdrActive': true};
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('8.4 verifies post-filter HLG despite pre-filter PQ', () async {
    final player = _Player();
    player.fields.addAll({
      'video-out-params/gamma': 'hlg',
      'video-out-params/primaries': 'bt.2020',
      'video-out-params/colormatrix': 'bt.2020-ncl',
    });
    final output = WindowsOutput(player, 94);
    expect(
      await output.checkOutput(() => true, expectedTransfer: 'hlg'),
      isNull,
    );
    expect(output.ready.value, isTrue);
    final rejected = WindowsOutput(player, 95);
    var current = true;
    final pending = rejected.checkOutput(() => current, expectedTransfer: 'pq');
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
