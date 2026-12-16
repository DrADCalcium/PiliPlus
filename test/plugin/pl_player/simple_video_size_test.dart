import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class _Streams extends Fake implements PlayerStream {
  @override
  Stream<(int, int)> get size => const Stream.empty();
}

class _Player extends Fake implements Player {
  @override
  PlayerState get state => PlayerState(width: 3840, height: 2160);
  @override
  PlayerStream get stream => _Streams();
}

class _VideoController extends PlatformVideoController {
  _VideoController() : super(_Player(), const VideoControllerConfiguration());
  @override
  Future<void>? setSize({int? width, int? height}) => null;
}

void main() {
  testWidgets(
    'source dimensions preserve layout after native texture resizing',
    (tester) async {
      final controller = _VideoController();
      controller.id.value = 1;
      controller.rect.value = const Rect.fromLTWH(0, 0, 3840, 2160);
      final source = ValueNotifier<Size?>(const Size(3840, 2160));
      await tester.pumpWidget(
        MaterialApp(
          home: OverflowBox(
            minWidth: 0,
            minHeight: 0,
            maxWidth: double.infinity,
            maxHeight: double.infinity,
            child: SimpleVideo(controller: controller, intrinsicSize: source),
          ),
        ),
      );
      final before = tester.getSize(find.byType(SimpleVideo));
      controller.rect.value = const Rect.fromLTWH(0, 0, 1920, 1080);
      await tester.pump();
      expect(tester.getSize(find.byType(SimpleVideo)), before);
      source.value = const Size(1080, 1920);
      await tester.pump();
      expect(
        tester.getSize(find.byType(SimpleVideo)).aspectRatio,
        closeTo(1080 / 1920, .001),
      );
      await tester.pumpWidget(const SizedBox());
      source.dispose();
      controller.id.dispose();
      controller.rect.dispose();
    },
  );
}
