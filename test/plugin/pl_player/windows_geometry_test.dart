import 'dart:ui' show Offset, Size;

import 'package:PiliPlus/plugin/pl_player/hdr/windows_geometry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' show NativePlayer;

class _FakePlayer extends Fake implements NativePlayer {
  _FakePlayer(this.fields);

  final Map<String, String> fields;
  final Map<String, String> applied = {};

  @override
  String getProperty(String property) => fields[property] ?? '';

  @override
  void setProperty(String property, String value) {
    applied[property] = value;
  }
}

WindowsVideoInfo _info({
  int width = 640,
  int height = 480,
  double pixelAspect = 1,
  int rotation = 0,
  int cropX = 0,
  int cropY = 0,
  int cropWidth = 0,
  int cropHeight = 0,
}) {
  return WindowsVideoInfo(
    width: width,
    height: height,
    pixelAspect: pixelAspect,
    rotation: rotation,
    cropX: cropX,
    cropY: cropY,
    cropWidth: cropWidth,
    cropHeight: cropHeight,
  );
}

void main() {
  group('WindowsVideoInfo', () {
    test('reads coded size, crop, PAR and fallback display aspect', () {
      final info = WindowsVideoInfo.fromProperties(
        (key) =>
            {
              'video-params/w': '3840',
              'video-params/h': '2160',
              'video-params/par': '1.000000',
              'video-params/aspect': '1.777778',
              'video-params/crop-x': '2',
              'video-params/crop-y': '4',
              'video-params/crop-w': '3836',
              'video-params/crop-h': '2152',
            }[key] ??
            '',
      );
      expect(info, isNotNull);
      final parsedInfo = info!;
      expect(parsedInfo.width, 3840);
      expect(parsedInfo.height, 2160);
      expect(parsedInfo.cropX, 2);
      expect(parsedInfo.cropY, 4);
      expect(parsedInfo.sourceWidth, 3836);
      expect(parsedInfo.sourceHeight, 2152);
      expect(
        parsedInfo.displayAspect,
        closeTo(3836 / 2152, 0.000001),
      );
    });

    test('returns null until dimensions are available', () {
      expect(WindowsVideoInfo.fromProperties((_) => ''), isNull);
      expect(
        WindowsVideoInfo.fromProperties(
          (key) => key == 'video-params/w' ? '0' : '1080',
        ),
        isNull,
      );
    });

    test('falls back to the reported aspect when PAR is missing', () {
      final info = WindowsVideoInfo.fromProperties(
        (key) =>
            {
              'video-params/w': '720',
              'video-params/h': '480',
              'video-params/aspect': '1.777778',
            }[key] ??
            '',
      );
      expect(info, isNotNull);
      final parsedInfo = info!;
      expect(
        parsedInfo.pixelAspect,
        closeTo(1.777778 * 480 / 720, 0.000001),
      );
      expect(parsedInfo.displayAspect, closeTo(1.777778, 0.000001));
    });
  });

  group('crop', () {
    test('centers a 16:9 crop inside a 4:3 frame', () {
      const geometry = WindowsGeometry(
        crop: WindowsCropMode.ratio16x9,
      );
      final rect = windowsCropRect(geometry, _info());
      expect(rect, isNotNull);
      final crop = rect!;
      expect(crop.width, 640);
      expect(crop.height, 360);
      expect(crop.x, 0);
      expect(crop.y, 60);
      expect(crop.toString(), '640x360+0+60');
    });

    test('honors anamorphic pixel aspect for the requested display ratio', () {
      const geometry = WindowsGeometry(
        crop: WindowsCropMode.ratio4x3,
      );
      final rect = windowsCropRect(
        geometry,
        _info(width: 720, height: 480, pixelAspect: 16 / 9 * 480 / 720),
      );
      expect(rect, isNotNull);
      final crop = rect!;
      expect(crop.width, 540);
      expect(crop.height, 480);
      expect(crop.x, 90);
      expect(crop.y, 0);
      expect(
        crop.width * (16 / 9 * 480 / 720) / crop.height,
        closeTo(4 / 3, 0.000001),
      );
    });

    test('keeps the container crop offset', () {
      final info = _info(
        width: 1920,
        height: 1080,
        cropX: 10,
        cropY: 20,
        cropWidth: 1900,
        cropHeight: 1040,
      );
      final rect = windowsCropRect(
        const WindowsGeometry(crop: WindowsCropMode.ratio1x1),
        info,
      );
      expect(rect, isNotNull);
      final crop = rect!;
      expect(crop.x, greaterThanOrEqualTo(10));
      expect(crop.y, greaterThanOrEqualTo(20));
      expect(crop.x + crop.width, lessThanOrEqualTo(10 + 1900));
      expect(crop.y + crop.height, lessThanOrEqualTo(20 + 1040));
      expect((crop.width - crop.height).abs(), lessThanOrEqualTo(2));
    });

    test('disabled crop produces the default property', () {
      final properties = windowsGeometryProperties(
        const WindowsGeometry(),
        _info(),
        const Size(800, 600),
      );
      expect(properties.videoCrop, isEmpty);
      expect(properties.aspectOverride, 'no');
      expect(properties.videoZoom, '0');
      expect(properties.videoPanX, '0');
      expect(properties.videoPanY, '0');
      expect(
        properties.libplaceboOpts,
        'distort=off,distort_scale_x=1,distort_scale_y=1',
      );
    });

    test('90 degree rotation swaps aspect and crop axes', () {
      final info = _info(width: 1920, height: 1080, rotation: 90);
      expect(info.displayAspect, closeTo(9 / 16, 0.000001));
      final rect = windowsCropRect(
        const WindowsGeometry(crop: WindowsCropMode.ratio16x9),
        info,
      );
      expect(rect, isNotNull);
      final crop = rect!;
      expect(crop.height, 1080);
      expect(crop.width, 608);
      expect(crop.x, 656);
      expect(crop.height / crop.width, closeTo(16 / 9, 0.01));
    });
  });

  group('aspect and zoom', () {
    test('aspect override wins over crop for the displayed shape', () {
      const geometry = WindowsGeometry(
        aspect: WindowsAspectMode.ratio21x9,
        crop: WindowsCropMode.ratio1x1,
      );
      final properties = windowsGeometryProperties(
        geometry,
        _info(),
        const Size(800, 600),
      );
      expect(properties.aspectOverride, '21:9');
      expect(properties.videoCrop, isNotEmpty);
      expect(
        windowsEffectiveAspect(geometry, _info()),
        closeTo(21 / 9, 0.000001),
      );
    });

    test('fit contain matches the source aspect', () {
      expect(
        windowsFitContain(const Size(800, 600), 4 / 3),
        const Size(800, 600),
      );
      expect(
        windowsFitContain(const Size(800, 600), 16 / 9),
        const Size(800, 450),
      );
    });

    test('zoom is stored as log2 for video-zoom', () {
      final properties = windowsGeometryProperties(
        const WindowsGeometry(zoom: 2),
        _info(),
        const Size(800, 600),
      );
      expect(properties.videoZoom, '1');
      final twice = windowsGeometryProperties(
        const WindowsGeometry(zoom: 4),
        _info(),
        const Size(800, 600),
      );
      expect(twice.videoZoom, '2');
    });

    test('pan bounds stay zero while the picture fits', () {
      const geometry = WindowsGeometry(zoom: 1);
      expect(
        windowsPanBounds(geometry, _info(), const Size(800, 600)),
        Offset.zero,
      );
    });

    test('pan bounds grow with zoom and are symmetric', () {
      final bounds = windowsPanBounds(
        const WindowsGeometry(zoom: 2),
        _info(),
        const Size(800, 600),
      );
      expect(bounds.dx, closeTo(0.25, 0.000001));
      expect(bounds.dy, closeTo(0.25, 0.000001));
    });

    test('pan is clamped to the visible picture', () {
      final clamped = windowsClampGeometry(
        const WindowsGeometry(zoom: 2, panX: 9, panY: -9),
        _info(),
        const Size(800, 600),
      );
      expect(clamped.panX, closeTo(0.25, 0.000001));
      expect(clamped.panY, closeTo(-0.25, 0.000001));
    });

    test('zoom at the center keeps the picture centered', () {
      final geometry = windowsZoomAt(
        const WindowsGeometry(),
        2,
        video: _info(),
        viewport: const Size(800, 600),
        focal: const Offset(400, 300),
      );
      expect(geometry.zoom, 2);
      expect(geometry.panX, closeTo(0, 0.000001));
      expect(geometry.panY, closeTo(0, 0.000001));
    });

    test('zoom at a corner keeps that point stationary when possible', () {
      final geometry = windowsZoomAt(
        const WindowsGeometry(),
        2,
        video: _info(),
        viewport: const Size(800, 600),
        focal: const Offset(800, 600),
      );
      expect(geometry.zoom, 2);
      expect(geometry.panX, closeTo(-0.25, 0.000001));
      expect(geometry.panY, closeTo(-0.25, 0.000001));
    });

    test('dragging moves in viewport pixels and respects bounds', () {
      final geometry = windowsPanBy(
        const WindowsGeometry(zoom: 2),
        const Offset(100, 50),
        video: _info(),
        viewport: const Size(800, 600),
      );
      expect(geometry.panX, closeTo(100 / 1600, 0.000001));
      expect(geometry.panY, closeTo(50 / 1200, 0.000001));

      final bounded = windowsPanBy(
        geometry,
        const Offset(10000, 10000),
        video: _info(),
        viewport: const Size(800, 600),
      );
      expect(bounded.panX, closeTo(0.25, 0.000001));
      expect(bounded.panY, closeTo(0.25, 0.000001));
    });

    test('switching to a taller viewport re-clamps the pan', () {
      final geometry = windowsClampGeometry(
        const WindowsGeometry(zoom: 2, panY: 0.25),
        _info(),
        const Size(1000, 400),
      );
      expect(geometry.panY, closeTo(0.25, 0.000001));
      final taller = windowsClampGeometry(
        geometry,
        _info(),
        const Size(1000, 1000),
      );
      expect(taller.panY, closeTo(1 / 6, 0.000001));
    });

    test('zoom is limited to the exposed range', () {
      expect(
        windowsClampGeometry(
          const WindowsGeometry(zoom: 99),
          _info(),
          const Size(800, 600),
        ).zoom,
        maxWindowsZoom,
      );
      expect(
        windowsClampGeometry(
          const WindowsGeometry(zoom: 0.1),
          _info(),
          const Size(800, 600),
        ).zoom,
        minWindowsZoom,
      );
    });
  });

  group('mirror', () {
    test('horizontal and vertical mirror use libplacebo distortion', () {
      final horizontal = windowsGeometryProperties(
        const WindowsGeometry(mirrorX: true),
        _info(),
        const Size(800, 600),
      );
      expect(
        horizontal.libplaceboOpts,
        'distort=on,distort_scale_x=-1,distort_scale_y=1',
      );
      expect(horizontal.mirrorX, isTrue);
      expect(horizontal.mirrorY, isFalse);

      final both = windowsGeometryProperties(
        const WindowsGeometry(mirrorX: true, mirrorY: true),
        _info(),
        const Size(800, 600),
      );
      expect(
        both.libplaceboOpts,
        'distort=on,distort_scale_x=-1,distort_scale_y=-1',
      );
    });

    test('mirror does not alter pan coordinates', () {
      final normal = windowsGeometryProperties(
        const WindowsGeometry(zoom: 2, panX: 0.1),
        _info(),
        const Size(800, 600),
      );
      final mirrored = windowsGeometryProperties(
        const WindowsGeometry(zoom: 2, panX: 0.1, mirrorX: true),
        _info(),
        const Size(800, 600),
      );
      expect(mirrored.videoPanX, normal.videoPanX);
      expect(mirrored.videoPanY, normal.videoPanY);
      expect(mirrored.videoZoom, normal.videoZoom);
    });
  });

  group('WindowsGeometryStore', () {
    test('iOS writes only zoom and pan to the current verified output', () {
      final player = _FakePlayer({
        'video-params/w': '640',
        'video-params/h': '480',
        'video-params/par': '1',
      });
      var ready = false;
      final store = WindowsGeometryStore.zoomPanOnly(allowShrink: false)
        ..bind(player, ready: () => ready)
        ..updateViewport(const Size(800, 600))
        ..refreshVideoInfo()
        ..setZoom(3)
        ..panBy(const Offset(160, -120))
        ..applyNow();
      expect(player.applied, isEmpty);

      ready = true;
      store.applyNow();
      expect(player.applied, {
        'video-zoom': '1',
        'video-pan-x': '0.1',
        'video-pan-y': '-0.1',
      });

      store
        ..updateViewport(const Size(1700, 600))
        ..applyNow();
      expect(player.applied['video-pan-x'], '0');
      expect(player.applied['video-pan-y'], '-0.1');

      ready = false;
      store
        ..reset()
        ..applyNow();
      expect(player.applied['video-zoom'], '1');
      ready = true;
      store.applyNow();
      expect(player.applied, {
        'video-zoom': '0',
        'video-pan-x': '0',
        'video-pan-y': '0',
      });
      store.detach();
    });

    test('iOS honors the SDR shrink preference and clamps invalid input', () {
      final player = _FakePlayer({
        'video-params/w': '640',
        'video-params/h': '480',
        'video-params/par': '1',
      });
      final store = WindowsGeometryStore.zoomPanOnly(allowShrink: true)
        ..bind(player, ready: () => true)
        ..updateViewport(const Size(800, 600))
        ..refreshVideoInfo()
        ..zoomAt(0.2, focal: const Offset(600, 150))
        ..zoomAt(double.nan)
        ..panBy(const Offset(double.infinity, 100))
        ..applyNow();
      expect(store.value.zoom, 0.75);
      expect(player.applied['video-zoom'], '-0.415037');
      expect(player.applied['video-pan-x'], '0');
      expect(player.applied['video-pan-y'], '0');
      store.detach();
    });

    test('waits for a verified output before applying properties', () async {
      final player = _FakePlayer({
        'video-params/w': '640',
        'video-params/h': '480',
        'video-params/par': '1',
      });
      var ready = false;
      final store = WindowsGeometryStore()
        ..bind(player, ready: () => ready)
        ..updateViewport(const Size(800, 600))
        ..refreshVideoInfo()
        ..setCrop(WindowsCropMode.ratio16x9);
      await Future<void>.delayed(Duration.zero);
      expect(player.applied, isEmpty);

      ready = true;
      store.applyNow();
      await Future<void>.delayed(Duration.zero);
      expect(player.applied['video-crop'], '640x360+0+60');
      expect(player.applied['video-aspect-override'], 'no');
      expect(player.applied['video-zoom'], '0');
    });

    test('detach stops applying and reset clears the stored values', () async {
      final player = _FakePlayer({
        'video-params/w': '640',
        'video-params/h': '480',
        'video-params/par': '1',
      });
      final store = WindowsGeometryStore()
        ..bind(player, ready: () => true)
        ..updateViewport(const Size(800, 600))
        ..refreshVideoInfo()
        ..setMirrorX(true);
      await Future<void>.delayed(Duration.zero);
      expect(player.applied['libplacebo-opts'], contains('distort_scale_x=-1'));

      store
        ..detach()
        ..reset();
      await Future<void>.delayed(Duration.zero);
      expect(store.value.isDefault, isTrue);
      expect(store.value.mirrorX, isFalse);
    });
  });
}
