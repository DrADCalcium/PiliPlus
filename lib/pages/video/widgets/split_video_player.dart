import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

/// The scaffold already places the row below the top inset. On iOS only
/// the interactive controls need to clear the home indicator in fullscreen.
Widget buildSplitVideoPlayer({
  required double width,
  required double screenHeight,
  required EdgeInsets padding,
  required bool isFullScreen,
  required Widget Function({required double width, required double height})
  builder,
}) {
  final height = isFullScreen && defaultTargetPlatform == TargetPlatform.iOS
      ? screenHeight - padding.top
      : screenHeight - padding.vertical;
  return SizedBox(
    width: width,
    height: height,
    child: builder(width: width, height: height),
  );
}
