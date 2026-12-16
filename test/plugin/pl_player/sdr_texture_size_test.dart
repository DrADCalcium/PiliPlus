import 'package:PiliPlus/plugin/pl_player/output/sdr_texture_size.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('display dimensions include pixel aspect ratio and rotation', () {
    expect(sourceDisplaySize(1920, 1080, 90), const Size(1080, 1920));
    expect(sourceDisplaySize(1920, 1080, 270), const Size(1080, 1920));
    expect(sourceDisplaySize(1920, 1080, 180), const Size(1920, 1080));
    // dw/dh already express display dimensions, including non-square pixels.
    expect(sourceDisplaySize(1024, 576, 0), const Size(1024, 576));
    expect(sourceDisplaySize(null, 1080, 0), isNull);
    expect(sourceDisplaySize(0, 1080, 0), isNull);
  });

  test('fixed limits preserve aspect ratio and never upscale', () {
    expect(
      fixedSdrTextureSize(const Size(3840, 2160), 1920),
      const Size(1920, 1080),
    );
    expect(
      fixedSdrTextureSize(const Size(2160, 3840), 2560),
      const Size(1440, 2560),
    );
    expect(
      fixedSdrTextureSize(const Size(1280, 720), 1920),
      const Size(1280, 720),
    );
    expect(fixedSdrTextureSize(const Size(3, 1), 1), const Size(1, 1));
    expect(fixedSdrTextureSize(Size.zero, 1920), isNull);
    expect(fixedSdrTextureSize(const Size(double.nan, 1), 1920), isNull);
    expect(fixedSdrTextureSize(const Size(1920, 1080), 0), isNull);
  });

  test('viewport calculation accounts for cropping, DPR and zoom', () {
    Size? target(
      BoxFit fit, {
      double dpr = 1,
      double zoom = 1,
      double margin = 1,
    }) => viewportSdrTextureSize(
      source: const Size(3840, 2160),
      viewport: const Size(1000, 1000),
      dpr: dpr,
      fit: fit,
      zoom: zoom,
      margin: margin,
    );
    expect(target(BoxFit.contain), const Size(1000, 563));
    expect(target(BoxFit.cover), const Size(1778, 1000));
    expect(target(BoxFit.contain, dpr: 2), const Size(2000, 1125));
    expect(
      target(BoxFit.contain, zoom: 2, margin: 1.15),
      const Size(2300, 1294),
    );
    expect(target(BoxFit.cover, dpr: 4), const Size(3840, 2160));
    expect(target(BoxFit.fill), const Size(1778, 1000));
    expect(target(BoxFit.none), const Size(3840, 2160));
    expect(target(BoxFit.scaleDown), const Size(3840, 2160));
    expect(target(BoxFit.contain, dpr: double.infinity), isNull);
    expect(target(BoxFit.contain, zoom: 0), isNull);
  });
}
