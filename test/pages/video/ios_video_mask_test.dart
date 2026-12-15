import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/pages/video/widgets/ios_video_mask.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  void expectBufferingImage(WidgetTester tester) {
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.height, 25);
    expect(image.color, Colors.white);
    expect(image.semanticLabel, '加载中');
    final provider = (image.image as ResizeImage).imageProvider as AssetImage;
    expect(provider.assetName, Assets.buffering);
  }

  testWidgets('EDR 遮罩仅在边角留一个近黑合成区域', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: IosVideoMask(),
      ),
    );
    final rect = tester.getRect(find.byType(IosVideoMask));
    final black = find.byWidgetPredicate(
      (w) => w is ColoredBox && w.color == Colors.black,
    );
    expect(black, findsNWidgets(2));
    expect(
      tester.getRect(black.first),
      Rect.fromLTWH(0, 0, rect.width - 1, rect.height),
    );
    expect(
      tester.getRect(black.last),
      Rect.fromLTWH(rect.width - 1, 1, 1, rect.height - 1),
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is ColoredBox && w.color == const Color(0xFE000000),
      ),
      findsOneWidget,
    );
    expectBufferingImage(tester);
    expect(find.text('加载中...'), findsNothing);
  });

  testWidgets('探测模式仅在四周留一个物理像素的近黑边框', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(devicePixelRatio: 2),
          child: IosVideoMask(probe: true, buffered: 0),
        ),
      ),
    );
    final rect = tester.getRect(find.byType(IosVideoMask));
    final black = find.byWidgetPredicate(
      (w) => w is ColoredBox && w.color == Colors.black,
    );
    expect(black, findsOneWidget);
    expect(
      tester.getRect(black),
      Rect.fromLTWH(0.5, 0.5, rect.width - 1, rect.height - 1),
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is ColoredBox && w.color == const Color(0xFE000000),
      ),
      findsOneWidget,
    );
    expectBufferingImage(tester);
    expect(find.text('加载中...'), findsOneWidget);
  });

  testWidgets('探测模式在 1 倍像素密度时边框为一个逻辑像素', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: IosVideoMask(probe: true, buffered: 65),
      ),
    );
    final rect = tester.getRect(find.byType(IosVideoMask));
    final black = find.byWidgetPredicate(
      (w) => w is ColoredBox && w.color == Colors.black,
    );
    expect(black, findsOneWidget);
    expect(
      tester.getRect(black),
      Rect.fromLTWH(1, 1, rect.width - 2, rect.height - 2),
    );
    expectBufferingImage(tester);
    expect(find.text('01:05'), findsOneWidget);
  });
}
