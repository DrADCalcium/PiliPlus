import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/pages/danmaku/controller.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/danmaku/playback_cursor.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/danmaku.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/utils/danmaku_options.dart';
import 'package:PiliPlus/utils/danmaku_utils.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 传入播放器控制器，监听播放进度，加载对应弹幕
class PlDanmaku extends StatefulWidget {
  final int cid;
  final PlPlayerController playerController;
  final bool isPipMode;
  final bool isFullScreen;
  final bool isFileSource;
  final Size size;

  const PlDanmaku({
    super.key,
    required this.cid,
    required this.playerController,
    this.isPipMode = false,
    required this.isFullScreen,
    required this.isFileSource,
    required this.size,
  });

  @override
  State<PlDanmaku> createState() => _PlDanmakuState();

  bool get notFullscreen => !isFullScreen || isPipMode;
}

class _PlDanmakuState extends State<PlDanmaku> {
  PlPlayerController get playerController => widget.playerController;

  late final PlDanmakuController _plDanmakuController;
  DanmakuController<DanmakuExtra>? _controller;
  StreamSubscription<bool>? _bufferingSubscription;
  IosDanmaku? _native;
  final _cursor = DanmakuPlaybackCursor();

  @override
  void initState() {
    super.initState();
    _plDanmakuController = PlDanmakuController(
      widget.cid,
      playerController,
      widget.isFileSource,
    );
    if (!playerController.isVerificationSession &&
        playerController.enableShowDanmaku.value) {
      if (widget.isFileSource) {
        _plDanmakuController.initFileDmIfNeeded();
      } else {
        _plDanmakuController.queryDanmaku(
          DmUtils.calcSegment(playerController.positionInMilliseconds),
        );
      }
    }
    playerController
      ..addStatusLister(playerListener)
      ..addPositionListener(videoPositionListen);
    _bufferingSubscription = playerController.isBuffering.listen(
      _onBufferingChanged,
    );
  }

  void _onBufferingChanged(bool buffering) {
    final controller = _controller;
    if (controller == null) return;
    if (buffering || !playerController.playerStatus.isPlaying) {
      controller.pause();
    } else {
      controller.resume();
    }
  }

  @override
  void didUpdateWidget(PlDanmaku oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.notFullscreen != widget.notFullscreen &&
        !DanmakuOptions.sameFontScale) {
      _controller?.updateOption(
        DanmakuOptions.get(
          notFullscreen: widget.notFullscreen,
          speed: playerController.playbackSpeed,
        ),
      );
    }
  }

  // 播放器状态监听
  void playerListener(PlayerStatus status) {
    if (_controller case final controller?) {
      if (status.isPlaying && !playerController.isBuffering.value) {
        controller.resume();
      } else {
        controller.pause();
      }
    }
  }

  @pragma('vm:notify-debugger-on-exception')
  void videoPositionListen(Duration position) {
    if (_controller == null ||
        playerController.isVerificationSession ||
        !playerController.enableShowDanmaku.value) {
      _cursor.reset();
      return;
    }

    if (!playerController.showDanmaku && !widget.isPipMode) {
      _cursor.reset();
      return;
    }

    if (!playerController.playerStatus.isPlaying ||
        playerController.isBuffering.value) {
      return;
    }
    if (_native != null) {
      _nativeWindow(position);
      return;
    }
    _cursor.advance(
      milliseconds: position.inMilliseconds,
      session: playerController.playbackSessionId,
      seek: playerController.seekGeneration,
      fillGaps: playerController.systemSession != null,
      emit: _emitBucket,
    );
  }

  void _emitBucket(int currentPosition) {
    List<DanmakuElem>? currentDanmakuList = _plDanmakuController
        .getCurrentDanmaku(currentPosition);
    if (currentDanmakuList != null) {
      for (final element in currentDanmakuList) {
        if (_content(element) case final item?) _controller!.addDanmaku(item);
      }
    }
  }

  DanmakuContentItem<DanmakuExtra>? _content(DanmakuElem e) {
    if (e.weight < DanmakuOptions.danmakuWeight) return null;
    final extra = VideoDanmaku(
      id: e.id.toInt(),
      mid: e.midHash,
      like: e.likeCount.toInt(),
    );
    if (e.mode == 7) {
      try {
        return SpecialDanmakuContentItem<DanmakuExtra>.fromList(
          DmUtils.decimalToColor(e.color),
          e.fontsize.toDouble(),
          jsonDecode(e.content.replaceAll('\n', '\\n')),
          extra: extra,
        );
      } on Object {
        return null;
      }
    }
    return DanmakuContentItem(
      e.content,
      color: DanmakuOptions.blockColorful
          ? Colors.white
          : DmUtils.decimalToColor(e.color),
      type: DmUtils.getPosition(e.mode),
      isColorful:
          playerController.showVipDanmaku &&
          e.colorful == DmColorfulType.VipGradualColor,
      count: e.count > 1 ? e.count : null,
      selfSend: e.isSelf,
      extra: extra,
    );
  }

  void _refreshNative() {
    if (!mounted ||
        playerController.isVerificationSession ||
        !playerController.enableShowDanmaku.value ||
        (!playerController.showDanmaku && !widget.isPipMode)) {
      return;
    }
    _nativeWindow(playerController.currentPosition, force: true);
  }

  void _nativeWindow(Duration position, {bool force = false}) {
    _native?.window<DanmakuElem>(
      now: position.inMilliseconds,
      seek: playerController.seekGeneration,
      bucket: _plDanmakuController.getCurrentDanmaku,
      content: _content,
      force: force,
    );
  }

  @override
  void dispose() {
    _bufferingSubscription?.cancel();
    _bufferingSubscription = null;
    playerController
      ..removePositionListener(videoPositionListen)
      ..removeStatusLister(playerListener);
    if (_native case final adapter? when adapter.refresh == _refreshNative) {
      adapter
        ..refresh = null
        ..clear();
      if (identical(playerController.danmakuController, adapter.controller)) {
        playerController.danmakuController = null;
      }
    }
    if (identical(playerController.danmakuController, _controller)) {
      playerController.danmakuController = null;
    }
    _plDanmakuController.dispose();
    _controller = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final option = DanmakuOptions.get(
      notFullscreen: widget.notFullscreen,
      speed: playerController.playbackSpeed,
    );
    final native = IosDanmakuScope.maybeOf(context);
    if (native != null) {
      if (_native != native) {
        _native = native;
        native
          ..refresh = _refreshNative
          ..clear();
        _plDanmakuController.onData = _refreshNative;
        playerController.danmakuController = _controller = native.controller;
        _onBufferingChanged(playerController.isBuffering.value);
        scheduleMicrotask(_refreshNative);
      }
      native.updateOption(option);
      return Obx(() {
        native.show(
          enabled: playerController.enableShowDanmaku.value,
          opacity: playerController.danmakuOpacity.value,
        );
        return const SizedBox.shrink();
      });
    }
    return Obx(
      () => AnimatedOpacity(
        opacity: playerController.enableShowDanmaku.value
            ? playerController.danmakuOpacity.value
            : 0,
        duration: const Duration(milliseconds: 100),
        child: DanmakuScreen<DanmakuExtra>(
          createdController: (e) {
            playerController.danmakuController = _controller = e;
          },
          option: option,
          size: widget.size,
        ),
      ),
    );
  }
}
