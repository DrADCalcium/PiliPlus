import 'package:PiliPlus/plugin/pl_player/ios_native/mpv_player.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/viewport.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// No texture is allocated. A fresh host simply reattaches the compositor's
/// layer to the existing player on a route or layout change.
final class IosSdrOutput extends PlatformVideoController {
  IosSdrOutput(IosMpvPlayer player)
    : super(player, const VideoControllerConfiguration()) {
    player.release.add(() async {
      id.dispose();
      rect.dispose();
    });
    player.firstFrame.then((_) {
      if (!player.disposed &&
          !waitUntilFirstFrameRenderedCompleter.isCompleted) {
        waitUntilFirstFrameRenderedCompleter.complete();
      }
    });
  }

  @override
  Future<void>? setSize({int? width, int? height}) => null;

  final viewport = IosViewport();

  Widget buildView() => IgnorePointer(
    child: UiKitView(
      key: ObjectKey(this),
      viewType: 'piliplus/native-mpv-view',
      creationParams: {
        'session': (player as IosMpvPlayer).session,
        ...viewport.arguments,
      },
      onPlatformViewCreated: (_) => viewport.attach(),
      creationParamsCodec: const StandardMessageCodec(),
    ),
  );
}
