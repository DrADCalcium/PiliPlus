import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/pages/danmaku/bucket_cursor.dart';
import 'package:PiliPlus/pages/danmaku/controller.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/danmaku/playback_activity.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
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

class _PlDanmakuState extends State<PlDanmaku> with WidgetsBindingObserver {
  PlPlayerController get playerController => widget.playerController;

  late final PlDanmakuController _plDanmakuController;
  DanmakuController<DanmakuExtra>? _controller;
  StreamSubscription<bool>? _bufferingSubscription;
  final _activitySubscriptions = <StreamSubscription>[];
  DanmakuPlaybackActivity? _activity;
  bool _foreground = true;
  final _bucketCursor = DanmakuBucketCursor();
  int _lastPlaybackSession = -1;
  int _lastSeekGeneration = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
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
    _activitySubscriptions.addAll([
      playerController.enableShowDanmaku.listen((_) => _syncActivity()),
      playerController.danmakuPageVisible.listen((_) => _syncActivity()),
      playerController.danmakuOpacity.listen((_) => _syncActivity()),
    ]);
  }

  void _onBufferingChanged(bool buffering) {
    _syncActivity(buffering: buffering);
  }

  bool get _layerVisible =>
      playerController.enableShowDanmaku.value &&
      (_foreground || widget.isPipMode) &&
      !playerController.isVerificationSession &&
      playerController.danmakuOpacity.value > 0 &&
      (playerController.showDanmaku || widget.isPipMode);

  void _syncActivity({PlayerStatus? status, bool? buffering}) {
    _activity?.update(
      visible: _layerVisible,
      playing: (status ?? playerController.playerStatus).isPlaying,
      buffering: buffering ?? playerController.isBuffering.value,
      seeking: playerController.isDanmakuSeekInProgress,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    setState(() => _foreground = foreground);
    _syncActivity();
  }

  @override
  void didUpdateWidget(PlDanmaku oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncActivity();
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
    _syncActivity(status: status);
  }

  @pragma('vm:notify-debugger-on-exception')
  void videoPositionListen(Duration position) {
    _syncActivity();
    if (_controller == null || _activity?.running != true) {
      _bucketCursor.suspend();
      return;
    }
    if (_lastPlaybackSession != playerController.playbackSessionId ||
        _lastSeekGeneration != playerController.seekGeneration) {
      _lastPlaybackSession = playerController.playbackSessionId;
      _lastSeekGeneration = playerController.seekGeneration;
      _bucketCursor.reset();
    }

    _bucketCursor.advance(position.inMilliseconds, _addBucket);
  }

  bool _addBucket(int bucket) {
    final currentDanmakuList = _plDanmakuController.getDanmakuBucket(bucket);
    if (currentDanmakuList == null) return false;
    if (currentDanmakuList.isNotEmpty) {
      final blockColorful = DanmakuOptions.blockColorful;
      final danmakuWeight = DanmakuOptions.danmakuWeight;
      for (DanmakuElem e in currentDanmakuList) {
        if (e.weight < danmakuWeight) continue;
        if (e.mode == 7) {
          try {
            _controller!.addDanmaku(
              SpecialDanmakuContentItem.fromList(
                DmUtils.decimalToColor(e.color),
                e.fontsize.toDouble(),
                jsonDecode(e.content.replaceAll('\n', '\\n')),
                extra: VideoDanmaku(
                  id: e.id.toInt(),
                  mid: e.midHash,
                  like: e.likeCount.toInt(),
                ),
              ),
            );
          } catch (_) {}
        } else {
          _controller!.addDanmaku(
            DanmakuContentItem(
              e.content,
              color: blockColorful
                  ? Colors.white
                  : DmUtils.decimalToColor(e.color),
              type: DmUtils.getPosition(e.mode),
              isColorful:
                  playerController.showVipDanmaku &&
                  e.colorful == DmColorfulType.VipGradualColor,
              count: e.count > 1 ? e.count : null,
              selfSend: e.isSelf,
              extra: VideoDanmaku(
                id: e.id.toInt(),
                mid: e.midHash,
                like: e.likeCount.toInt(),
              ),
            ),
          );
        }
      }
    }
    return true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final subscription in _activitySubscriptions) {
      subscription.cancel();
    }
    _activitySubscriptions.clear();
    _activity = null;
    _bufferingSubscription?.cancel();
    _bufferingSubscription = null;
    playerController
      ..removePositionListener(videoPositionListen)
      ..removeStatusLister(playerListener);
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
    return Obx(
      () => AnimatedOpacity(
        opacity: _layerVisible
            ? playerController.danmakuOpacity.value
            : 0,
        duration: const Duration(milliseconds: 100),
        child: DanmakuScreen<DanmakuExtra>(
          createdController: (e) {
            playerController.danmakuController = _controller = e;
            _activity = DanmakuPlaybackActivity(
              pause: e.pause,
              resume: e.resume,
              clear: e.clear,
              suspendCursor: _bucketCursor.suspend,
            );
            _syncActivity();
          },
          option: option,
          size: widget.size,
        ),
      ),
    );
  }
}
