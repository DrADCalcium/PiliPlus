import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' show NativePlayer;

/// Smallest/largest zoom used by the native Windows (gpu-next) output.
///
/// The value is a linear scale. At 1.0 the video is fitted into the host
/// window without being enlarged; values below 1 are deliberately not exposed
/// because they would leave a visible hole around the native child window.
const double minWindowsZoom = 1.0;
const double maxWindowsZoom = 4.0;
const _windowsZoomRange = (min: minWindowsZoom, max: maxWindowsZoom);

/// Display aspect override applied through `video-aspect-override`.
///
/// This only changes the shape of the video rectangle inside the native child
/// window. It does not crop or resample the decoded frame.
enum WindowsAspectMode with EnumWithLabel {
  source('原始'),
  ratio4x3('4:3'),
  ratio16x9('16:9'),
  ratio1x1('1:1'),
  ratio21x9('21:9');

  const WindowsAspectMode(this.label);

  @override
  final String label;

  double? get ratio => switch (this) {
    source => null,
    ratio4x3 => 4 / 3,
    ratio16x9 => 16 / 9,
    ratio1x1 => 1,
    ratio21x9 => 21 / 9,
  };

  String get mpvValue => switch (this) {
    source => 'no',
    ratio4x3 => '4:3',
    ratio16x9 => '16:9',
    ratio1x1 => '1:1',
    ratio21x9 => '21:9',
  };
}

/// Centered source crop applied through `video-crop`.
///
/// mpv applies `video-crop` in the video output, before the anamorphic stretch
/// and without touching `vf`, so it keeps hardware decoding and Dolby Vision
/// metadata processing intact.
enum WindowsCropMode with EnumWithLabel {
  none('关闭'),
  ratio16x9('16:9'),
  ratio4x3('4:3'),
  ratio1x1('1:1'),
  ratio21x9('21:9');

  const WindowsCropMode(this.label);

  @override
  final String label;

  double? get ratio => switch (this) {
    none => null,
    ratio16x9 => 16 / 9,
    ratio4x3 => 4 / 3,
    ratio1x1 => 1,
    ratio21x9 => 21 / 9,
  };
}

/// Properties of the frame currently decoded by mpv.
///
/// [width] and [height] are the coded dimensions. [cropX]/[cropY] and
/// [cropWidth]/[cropHeight] describe the container crop already applied by
/// mpv (`video-params/crop-*`); when the container does not crop, they equal
/// the coded dimensions. [pixelAspect] comes from `video-params/par`, which is
/// not affected by a runtime `video-aspect-override`.
@immutable
class WindowsVideoInfo {
  const WindowsVideoInfo({
    required this.width,
    required this.height,
    required this.pixelAspect,
    this.rotation = 0,
    this.cropX = 0,
    this.cropY = 0,
    this.cropWidth = 0,
    this.cropHeight = 0,
  });

  final int width;
  final int height;
  final double pixelAspect;

  /// Clockwise display rotation reported by `video-params/rotate`.
  final int rotation;
  final int cropX;
  final int cropY;
  final int cropWidth;
  final int cropHeight;

  bool get swapsAxes => rotation % 180 != 0;

  int get sourceWidth => cropWidth > 0 ? cropWidth : width;
  int get sourceHeight => cropHeight > 0 ? cropHeight : height;

  /// Aspect of the visible source rectangle, including anamorphic pixels and
  /// 90°/270° display rotation.
  double get displayAspect {
    final w = sourceWidth;
    final h = sourceHeight;
    if (w <= 0 || h <= 0) return 1;
    final aspect = pixelAspect > 0 ? pixelAspect * w / h : w / h;
    if (!aspect.isFinite || aspect <= 0) return 1;
    return swapsAxes ? 1 / aspect : aspect;
  }

  /// Reads the properties mpv exposes after the first frame is decoded.
  ///
  /// Returns null while the player is still opening the file or when the
  /// dimensions are not known yet.
  static WindowsVideoInfo? fromProperties(String Function(String) read) {
    final width = int.tryParse(read('video-params/w')) ?? 0;
    final height = int.tryParse(read('video-params/h')) ?? 0;
    if (width <= 0 || height <= 0) return null;

    final cropWidth = int.tryParse(read('video-params/crop-w')) ?? 0;
    final cropHeight = int.tryParse(read('video-params/crop-h')) ?? 0;
    final cropX = int.tryParse(read('video-params/crop-x')) ?? 0;
    final cropY = int.tryParse(read('video-params/crop-y')) ?? 0;
    final rawRotation = int.tryParse(read('video-params/rotate')) ?? 0;
    final rotation = ((rawRotation % 360) + 360) % 360;

    final baseWidth = cropWidth > 0 ? cropWidth : width;
    final baseHeight = cropHeight > 0 ? cropHeight : height;

    // par is a pixel aspect and is independent of video-aspect-override. Fall
    // back to the reported display aspect for old/malformed files.
    final par = double.tryParse(read('video-params/par')) ?? 0;
    final reportedAspect = double.tryParse(read('video-params/aspect')) ?? 0;
    final pixelAspect = par > 0
        ? par
        : reportedAspect > 0
        ? reportedAspect * baseHeight / baseWidth
        : 1.0;

    if (!pixelAspect.isFinite || pixelAspect <= 0) return null;

    return WindowsVideoInfo(
      width: width,
      height: height,
      pixelAspect: pixelAspect,
      rotation: rotation,
      cropX: cropX,
      cropY: cropY,
      cropWidth: baseWidth,
      cropHeight: baseHeight,
    );
  }

  static WindowsVideoInfo? fromPlayer(NativePlayer player) {
    try {
      return fromProperties(player.getProperty);
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is WindowsVideoInfo &&
      other.width == width &&
      other.height == height &&
      other.pixelAspect == pixelAspect &&
      other.rotation == rotation &&
      other.cropX == cropX &&
      other.cropY == cropY &&
      other.cropWidth == cropWidth &&
      other.cropHeight == cropHeight;

  @override
  int get hashCode => Object.hash(
    width,
    height,
    pixelAspect,
    rotation,
    cropX,
    cropY,
    cropWidth,
    cropHeight,
  );
}

/// Geometry state of the native Windows output.
///
/// Pan values use mpv's `video-pan-x/y` unit: a fraction of the scaled video
/// rectangle. Positive values move the picture right/down.
@immutable
class WindowsGeometry {
  const WindowsGeometry({
    this.aspect = WindowsAspectMode.source,
    this.crop = WindowsCropMode.none,
    this.zoom = 1,
    this.panX = 0,
    this.panY = 0,
    this.mirrorX = false,
    this.mirrorY = false,
  });

  final WindowsAspectMode aspect;
  final WindowsCropMode crop;
  final double zoom;
  final double panX;
  final double panY;
  final bool mirrorX;
  final bool mirrorY;

  bool get isDefault =>
      aspect == WindowsAspectMode.source &&
      crop == WindowsCropMode.none &&
      (zoom - 1).abs() < 0.000001 &&
      panX.abs() < 0.000001 &&
      panY.abs() < 0.000001 &&
      !mirrorX &&
      !mirrorY;

  WindowsGeometry copyWith({
    WindowsAspectMode? aspect,
    WindowsCropMode? crop,
    double? zoom,
    double? panX,
    double? panY,
    bool? mirrorX,
    bool? mirrorY,
  }) {
    return WindowsGeometry(
      aspect: aspect ?? this.aspect,
      crop: crop ?? this.crop,
      zoom: zoom ?? this.zoom,
      panX: panX ?? this.panX,
      panY: panY ?? this.panY,
      mirrorX: mirrorX ?? this.mirrorX,
      mirrorY: mirrorY ?? this.mirrorY,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WindowsGeometry &&
      other.aspect == aspect &&
      other.crop == crop &&
      other.zoom == zoom &&
      other.panX == panX &&
      other.panY == panY &&
      other.mirrorX == mirrorX &&
      other.mirrorY == mirrorY;

  @override
  int get hashCode => Object.hash(
    aspect,
    crop,
    zoom,
    panX,
    panY,
    mirrorX,
    mirrorY,
  );
}

/// Source rectangle consumed by `video-crop`, in coded pixels.
@immutable
class WindowsCropRect {
  const WindowsCropRect({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final int x;
  final int y;
  final int width;
  final int height;

  @override
  bool operator ==(Object other) =>
      other is WindowsCropRect &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(x, y, width, height);

  @override
  String toString() => '${width}x$height+$x+$y';
}

/// Aspect of the visible picture after aspect override/crop.
double windowsEffectiveAspect(
  WindowsGeometry geometry,
  WindowsVideoInfo video,
) {
  return geometry.aspect.ratio ?? geometry.crop.ratio ?? video.displayAspect;
}

/// Size that `BoxFit.contain` would use inside [viewport].
Size windowsFitContain(Size viewport, double aspect) {
  if (viewport.width <= 0 ||
      viewport.height <= 0 ||
      !aspect.isFinite ||
      aspect <= 0) {
    return Size.zero;
  }
  if (viewport.width / viewport.height > aspect) {
    return Size(viewport.height * aspect, viewport.height);
  }
  return Size(viewport.width, viewport.width / aspect);
}

/// Axis-aligned limit for `video-pan-x/y` at the current zoom.
///
/// The limit is derived from the overflow of the scaled picture over the
/// native host window, so panning can never expose a gap on any side. It also
/// re-clamps automatically when the host window or fullscreen aspect changes.
Offset windowsPanBounds(
  WindowsGeometry geometry,
  WindowsVideoInfo video,
  Size viewport,
) {
  if (viewport.width <= 0 || viewport.height <= 0) return Offset.zero;
  final base = windowsFitContain(
    viewport,
    windowsEffectiveAspect(geometry, video),
  );
  if (base.width <= 0 || base.height <= 0) return Offset.zero;

  final scaledWidth = base.width * geometry.zoom;
  final scaledHeight = base.height * geometry.zoom;
  if (scaledWidth <= 0 || scaledHeight <= 0) return Offset.zero;

  return Offset(
    math.max(0.0, (scaledWidth - viewport.width) / (2 * scaledWidth)),
    math.max(0.0, (scaledHeight - viewport.height) / (2 * scaledHeight)),
  );
}

/// Clamps zoom and pan into the supported range for [viewport].
WindowsGeometry windowsClampGeometry(
  WindowsGeometry geometry,
  WindowsVideoInfo video,
  Size viewport, {
  ({double min, double max}) zoomRange = _windowsZoomRange,
}) {
  final zoom = (geometry.zoom.isFinite ? geometry.zoom : 1.0)
      .clamp(zoomRange.min, zoomRange.max)
      .toDouble();
  final zoomed = geometry.copyWith(zoom: zoom);
  final bounds = windowsPanBounds(zoomed, video, viewport);
  final panX = zoomed.panX.isFinite
      ? zoomed.panX.clamp(-bounds.dx, bounds.dx).toDouble()
      : 0.0;
  final panY = zoomed.panY.isFinite
      ? zoomed.panY.clamp(-bounds.dy, bounds.dy).toDouble()
      : 0.0;
  return zoomed.copyWith(panX: panX, panY: panY);
}

/// Zooms while keeping the picture under [focal] (local viewport coordinates)
/// stationary. A null focal point zooms around the center.
WindowsGeometry windowsZoomAt(
  WindowsGeometry geometry,
  double targetZoom, {
  required WindowsVideoInfo video,
  required Size viewport,
  Offset? focal,
  ({double min, double max}) zoomRange = _windowsZoomRange,
}) {
  if (!targetZoom.isFinite || targetZoom <= 0) return geometry;
  final zoom = targetZoom.clamp(zoomRange.min, zoomRange.max).toDouble();
  if (focal == null || viewport.width <= 0 || viewport.height <= 0) {
    return windowsClampGeometry(
      geometry.copyWith(zoom: zoom),
      video,
      viewport,
      zoomRange: zoomRange,
    );
  }

  final base = windowsFitContain(
    viewport,
    windowsEffectiveAspect(geometry, video),
  );
  if (base.width <= 0 || base.height <= 0) {
    return windowsClampGeometry(
      geometry.copyWith(zoom: zoom),
      video,
      viewport,
      zoomRange: zoomRange,
    );
  }

  final scale = zoom / geometry.zoom;
  final oldWidth = base.width * geometry.zoom;
  final oldHeight = base.height * geometry.zoom;
  final newWidth = base.width * zoom;
  final newHeight = base.height * zoom;
  final fx = focal.dx - viewport.width / 2;
  final fy = focal.dy - viewport.height / 2;
  final panX = (fx - (fx - geometry.panX * oldWidth) * scale) / newWidth;
  final panY = (fy - (fy - geometry.panY * oldHeight) * scale) / newHeight;

  return windowsClampGeometry(
    geometry.copyWith(zoom: zoom, panX: panX, panY: panY),
    video,
    viewport,
    zoomRange: zoomRange,
  );
}

/// Moves the picture by [delta] in viewport (logical) pixels.
WindowsGeometry windowsPanBy(
  WindowsGeometry geometry,
  Offset delta, {
  required WindowsVideoInfo video,
  required Size viewport,
  ({double min, double max}) zoomRange = _windowsZoomRange,
}) {
  if (!delta.isFinite) return geometry;
  final base = windowsFitContain(
    viewport,
    windowsEffectiveAspect(geometry, video),
  );
  final width = base.width * geometry.zoom;
  final height = base.height * geometry.zoom;
  if (width <= 0 || height <= 0) return geometry;
  return windowsClampGeometry(
    geometry.copyWith(
      panX: geometry.panX + delta.dx / width,
      panY: geometry.panY + delta.dy / height,
    ),
    video,
    viewport,
    zoomRange: zoomRange,
  );
}

/// Computes the centered crop rectangle for [WindowsCropMode].
///
/// The target rectangle is expressed in coded pixels. `pixelAspect` is used so
/// anamorphic sources are cropped to the requested *display* ratio.
WindowsCropRect? windowsCropRect(
  WindowsGeometry geometry,
  WindowsVideoInfo video,
) {
  final target = geometry.crop.ratio;
  if (target == null || target <= 0) return null;

  final baseWidth = video.sourceWidth;
  final baseHeight = video.sourceHeight;
  if (baseWidth <= 0 || baseHeight <= 0) return null;

  final pixelAspect = video.pixelAspect > 0 ? video.pixelAspect : 1.0;
  // video-crop runs before 90°/270° display rotation. A pre-rotation ratio of
  // 1/T becomes T after the axes are swapped.
  final targetBeforeRotation = video.swapsAxes ? 1 / target : target;
  final targetPixelAspect = targetBeforeRotation / pixelAspect;
  if (!targetPixelAspect.isFinite || targetPixelAspect <= 0) return null;

  int width;
  int height;
  if (baseWidth / baseHeight > targetPixelAspect) {
    height = baseHeight;
    width = _evenDimension((height * targetPixelAspect).round(), baseWidth);
    height = _evenDimension(
      (width / targetPixelAspect).round().clamp(1, baseHeight),
      baseHeight,
    );
  } else {
    width = baseWidth;
    height = _evenDimension((width / targetPixelAspect).round(), baseHeight);
    width = _evenDimension(
      (height * targetPixelAspect).round().clamp(1, baseWidth),
      baseWidth,
    );
  }

  final x = video.cropX + (baseWidth - width) ~/ 2;
  final y = video.cropY + (baseHeight - height) ~/ 2;
  return WindowsCropRect(x: x, y: y, width: width, height: height);
}

int _evenDimension(num value, int max) {
  final clamped = value.round().clamp(1, max).toInt();
  if (clamped <= 1) return 1;
  return clamped.isEven ? clamped : clamped - 1;
}

/// The exact mpv properties used for the native Windows output.
@immutable
class WindowsGeometryProperties {
  const WindowsGeometryProperties({
    required this.aspectOverride,
    required this.videoCrop,
    required this.videoZoom,
    required this.videoPanX,
    required this.videoPanY,
    required this.libplaceboOpts,
  });

  final String aspectOverride;
  final String videoCrop;
  final String videoZoom;
  final String videoPanX;
  final String videoPanY;

  /// Clearing the option alone leaves the last transform active in gpu-next.
  ///
  /// gpu-next can mirror in the libplacebo render pass with
  /// `libplacebo-opts=distort=on,distort_scale_x/y=-1`. This avoids a `vf`
  /// chain, which would force frame download and disable Dolby Vision RPU
  /// reshaping. It does not touch the decoded frame or the video filter list.
  final String libplaceboOpts;

  Map<String, String> get asMap => {
    'video-aspect-override': aspectOverride,
    'video-crop': videoCrop,
    ...zoomPan,
    'libplacebo-opts': libplaceboOpts,
  };

  Map<String, String> get zoomPan => {
    'video-zoom': videoZoom,
    'video-pan-x': videoPanX,
    'video-pan-y': videoPanY,
  };

  bool get mirrorX => libplaceboOpts.contains('distort_scale_x=-1');
  bool get mirrorY => libplaceboOpts.contains('distort_scale_y=-1');
}

/// Resolves the geometry into the properties mpv should receive.
///
/// Callers should apply the result only after the native output is ready.
WindowsGeometryProperties windowsGeometryProperties(
  WindowsGeometry geometry,
  WindowsVideoInfo video,
  Size viewport, {
  ({double min, double max}) zoomRange = _windowsZoomRange,
}) {
  final clamped = windowsClampGeometry(
    geometry,
    video,
    viewport,
    zoomRange: zoomRange,
  );
  final crop = windowsCropRect(clamped, video);
  final zoomLog2 = math.log(clamped.zoom) / math.ln2;
  final mirror = clamped.mirrorX || clamped.mirrorY;

  return WindowsGeometryProperties(
    aspectOverride: clamped.aspect.mpvValue,
    videoCrop: crop?.toString() ?? '',
    videoZoom: _mpvNumber(zoomLog2),
    videoPanX: _mpvNumber(clamped.panX),
    videoPanY: _mpvNumber(clamped.panY),
    libplaceboOpts: mirror
        ? 'distort=on,'
              'distort_scale_x=${clamped.mirrorX ? -1 : 1},'
              'distort_scale_y=${clamped.mirrorY ? -1 : 1}'
        : 'distort=off,distort_scale_x=1,distort_scale_y=1',
  );
}

String _mpvNumber(double value) {
  if (!value.isFinite) return '0';
  final fixed = value.toStringAsFixed(6);
  if (fixed == '-0.000000') return '0';
  return fixed.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// Applies the playback geometry to a verified native mpv output.
///
/// The store is intentionally independent from the widget tree: the header
/// menu and the video surface both use the same instance, and gestures keep
/// working while controls are animating. It can be created by the controller
/// and shared across layouts. Call [bind] when the native output is ready.
class WindowsGeometryStore extends ValueNotifier<WindowsGeometry> {
  WindowsGeometryStore([
    super.value = const WindowsGeometry(),
  ]) : _zoomPanOnly = false,
       _zoomRange = _windowsZoomRange;

  WindowsGeometryStore.zoomPanOnly({required bool allowShrink})
    : _zoomPanOnly = true,
      _zoomRange = (min: allowShrink ? 0.75 : 1.0, max: 2.0),
      super(const WindowsGeometry());

  final bool _zoomPanOnly;
  final ({double min, double max}) _zoomRange;

  NativePlayer? _player;
  bool Function()? _ready;
  WindowsVideoInfo? _video;
  Size _viewport = Size.zero;
  Map<String, String>? _applied;
  bool _flushScheduled = false;

  /// Last decoded video information, if known.
  WindowsVideoInfo? get videoInfo => _video;

  /// Last known native surface size in logical pixels.
  Size get viewport => _viewport;

  @override
  set value(WindowsGeometry newValue) {
    final info = _video;
    final next = info == null || _viewport.isEmpty
        ? newValue
        : windowsClampGeometry(
            newValue,
            info,
            _viewport,
            zoomRange: _zoomRange,
          );
    if (super.value == next) return;
    super.value = next;
    _scheduleFlush();
  }

  /// Binds the native player. [ready] must return false until the HDR/DV
  /// output has been verified; properties are then applied on the first
  /// successful flush.
  void bind(NativePlayer player, {required bool Function() ready}) {
    final changed = !identical(_player, player);
    _player = player;
    _ready = ready;
    if (changed) {
      _applied = null;
      _video = null;
    }
    _scheduleFlush();
  }

  /// Drops the player reference before mpv is disposed.
  ///
  /// Geometry values are deliberately kept so a temporary output fallback
  /// does not silently reset the user's crop/mirror choice.
  void detach() {
    _player = null;
    _ready = null;
    _applied = null;
  }

  /// Updates the host rectangle. Called from layout, no-op for same size.
  void updateViewport(Size viewport) {
    if (viewport == _viewport) return;
    _viewport = viewport;
    final info = _video;
    if (info != null && viewport.width > 0 && viewport.height > 0) {
      final next = windowsClampGeometry(
        value,
        info,
        viewport,
        zoomRange: _zoomRange,
      );
      if (next != value) {
        super.value = next;
      }
    }
    _scheduleFlush();
  }

  /// Re-reads dimensions, PAR and container crop from mpv.
  ///
  /// Call after the first frame is ready and after switching source in the
  /// same player. Missing/invalid values keep the previous metadata so a
  /// transient buffering state does not reset the geometry.
  WindowsVideoInfo? refreshVideoInfo() {
    final player = _player;
    if (player == null) return _video;
    final info = WindowsVideoInfo.fromPlayer(player);
    if (info != null && info != _video) {
      _video = info;
      final viewport = _viewport;
      if (viewport.width > 0 && viewport.height > 0) {
        final next = windowsClampGeometry(
          value,
          info,
          viewport,
          zoomRange: _zoomRange,
        );
        if (next != value) {
          super.value = next;
        }
      }
    }
    _scheduleFlush();
    return _video;
  }

  void setAspect(WindowsAspectMode aspect) {
    value = value.copyWith(aspect: aspect);
  }

  void setCrop(WindowsCropMode crop) {
    value = value.copyWith(crop: crop);
  }

  void setZoom(double zoom) {
    zoomAt(zoom);
  }

  void zoomAt(double zoom, {Offset? focal}) {
    final info = _video;
    if (info == null) {
      value = value.copyWith(zoom: zoom);
      return;
    }
    value = windowsZoomAt(
      value,
      zoom,
      video: info,
      viewport: _viewport,
      focal: focal,
      zoomRange: _zoomRange,
    );
  }

  void panBy(Offset delta) {
    final info = _video;
    if (info == null) return;
    value = windowsPanBy(
      value,
      delta,
      video: info,
      viewport: _viewport,
      zoomRange: _zoomRange,
    );
  }

  void setMirrorX(bool mirror) {
    value = value.copyWith(mirrorX: mirror);
  }

  void setMirrorY(bool mirror) {
    value = value.copyWith(mirrorY: mirror);
  }

  void toggleMirrorX() => setMirrorX(!value.mirrorX);

  void toggleMirrorY() => setMirrorY(!value.mirrorY);

  void reset() {
    value = const WindowsGeometry();
  }

  /// Applies the current properties immediately instead of waiting for the
  /// next microtask.
  void applyNow() => _flush();

  void _scheduleFlush() {
    if (_flushScheduled) return;
    _flushScheduled = true;
    scheduleMicrotask(_flush);
  }

  void _flush() {
    _flushScheduled = false;
    final player = _player;
    final info = _video;
    final ready = _ready;
    if (player == null ||
        info == null ||
        _viewport.width <= 0 ||
        _viewport.height <= 0 ||
        !(ready?.call() ?? false)) {
      return;
    }

    final properties = windowsGeometryProperties(
      value,
      info,
      _viewport,
      zoomRange: _zoomRange,
    );
    final values = _zoomPanOnly ? properties.zoomPan : properties.asMap;
    for (final entry in values.entries) {
      if (_applied?[entry.key] == entry.value) continue;
      _setProperty(player, entry.key, entry.value);
    }
    _applied = values;
  }

  void _setProperty(NativePlayer player, String key, String value) {
    try {
      player.setProperty(key, value);
    } catch (_) {
      // The player can be disposed while a property update is in flight.
    }
  }
}
