import 'dart:ui' as ui;

import 'package:PiliPlus/common/widgets/svg/play_icon.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('manual playback reuses a transparent 60 pt play icon at 3x', () async {
    final bytes = await RenderPlay.posterArtwork;
    expect(bytes, isNotNull);
    expect(identical(bytes, await RenderPlay.posterArtwork), isTrue);
    final codec = await ui.instantiateImageCodec(bytes!);
    addTearDown(codec.dispose);
    final image = (await codec.getNextFrame()).image;
    addTearDown(image.dispose);
    expect((image.width, image.height), (180, 180));
    final pixels = (await image.toByteData())!;
    final alphas = [
      for (var i = 3; i < pixels.lengthInBytes; i += 4) pixels.getUint8(i),
    ];
    expect(alphas.where((a) => a > 128).length, greaterThan(1000));
    expect(alphas.where((a) => a == 0).length, greaterThan(1000));
  });
}
