enum BottomControlType {
  playOrPause,
  pre,
  next,
  time,
  episode,
  fit,
  subtitle,
  speed,
  fullscreen,
  viewPoints,
  superResolution,
  dmChart,
  qa,
  aiTranslate,
}

/// Both the original and UIKit bars consume the same grouping and breakpoints.
/// Availability of a subtitle, trend, translation or quality is evaluated by
/// each binding when the asynchronous data arrives.
({List<BottomControlType> left, List<BottomControlType> right})
bottomControlOrder({
  required bool file,
  required bool season,
  required bool chart,
  required bool anime,
  required bool chapters,
  required bool fullScreen,
  required bool desktopPip,
  required double width,
}) {
  final expanded = fullScreen || desktopPip || width >= 500;
  return (
    left: [
      .playOrPause,
      .time,
      if (file || season) ...[.pre, .next],
    ],
    right: [
      if (!file && chart) .dmChart,
      if (anime) .superResolution,
      if (chapters) .viewPoints,
      if (!file && season) .episode,
      if (expanded) .fit,
      if (!file) .aiTranslate,
      .subtitle,
      .speed,
      if (!file && expanded) .qa,
      if (!desktopPip) .fullscreen,
    ],
  );
}
