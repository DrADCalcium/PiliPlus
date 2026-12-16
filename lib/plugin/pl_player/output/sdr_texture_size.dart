import 'dart:math' as math;

import 'package:flutter/painting.dart';

Size? sourceDisplaySize(int? width, int? height, int rotation) {
  if (width == null || height == null || width <= 0 || height <= 0) return null;
  final swap = rotation % 180 != 0;
  return Size(
    (swap ? height : width).toDouble(),
    (swap ? width : height).toDouble(),
  );
}

Size _scaled(Size source, double scale) => Size(
  math.max(1, (source.width * scale).round()).toDouble(),
  math.max(1, (source.height * scale).round()).toDouble(),
);

Size? fixedSdrTextureSize(Size source, int maxEdge) {
  if (source.isEmpty || !source.isFinite || maxEdge <= 0) return null;
  return _scaled(source, math.min(1, maxEdge / source.longestSide));
}

/// Pure preparation for a later viewport experiment. This is not used to
/// resize a playing session until fixed-size device comparisons are accepted.
Size? viewportSdrTextureSize({
  required Size source,
  required Size viewport,
  required double dpr,
  required BoxFit fit,
  double zoom = 1,
  double margin = 1,
  bool pip = false,
  bool anime4k = false,
}) {
  if (source.isEmpty ||
      !source.isFinite ||
      viewport.isEmpty ||
      !viewport.isFinite ||
      !dpr.isFinite ||
      dpr <= 0 ||
      !zoom.isFinite ||
      zoom <= 0 ||
      !margin.isFinite ||
      margin < 1) {
    return null;
  }
  if (pip || anime4k || fit == BoxFit.none || fit == BoxFit.scaleDown) {
    return source;
  }
  final fitted = applyBoxFit(fit, source, viewport);
  final scale =
      math.max(
        fitted.destination.width / fitted.source.width,
        fitted.destination.height / fitted.source.height,
      ) *
      dpr *
      zoom *
      margin;
  return _scaled(source, math.min(1, scale));
}
