import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/output/subtitle_clock.dart';
import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart'
    show SubtitleViewConfiguration;

/// 无 Flutter 纹理时使用的字幕层：由应用解析后的字幕和统一播放位置驱动，
/// 不依赖 media_kit 的 [VideoController]。
class FlutterSubtitleView extends StatefulWidget {
  const FlutterSubtitleView({
    super.key,
    required this.controller,
    required this.document,
    required this.configuration,
    required this.playbackSpeed,
    required this.delay,
    this.enableDragSubtitle = false,
    this.onUpdatePadding,
  });

  final PlPlayerController controller;
  final SubtitleDocument? document;
  final SubtitleViewConfiguration configuration;
  final double playbackSpeed;
  final Duration delay;
  final bool enableDragSubtitle;
  final ValueChanged<EdgeInsets>? onUpdatePadding;

  @override
  State<FlutterSubtitleView> createState() => _FlutterSubtitleViewState();
}

class _FlutterSubtitleViewState extends State<FlutterSubtitleView> {
  static const _tickInterval = Duration(milliseconds: 50);
  static const _dragDuration = Duration(milliseconds: 100);
  static const _resumeSnapThreshold = Duration(milliseconds: 500);

  final _clock = SubtitleClock();

  Timer? _ticker;
  StreamSubscription<bool>? _bufferingSubscription;
  String? _text;
  Duration? _lastControllerPosition;
  late EdgeInsets _padding;

  late final ValueChanged<Duration> _positionListener = _onPosition;
  late final ValueChanged<PlayerStatus> _statusListener = _onStatus;

  bool get _isBuffering => widget.controller.isBuffering.value;

  bool get _shouldDisplay {
    if (!widget.configuration.visible) return false;
    if (!widget.controller.hasEngine) return false;
    final document = widget.document;
    return document != null && !document.isEmpty;
  }

  @override
  void initState() {
    super.initState();
    _padding = widget.configuration.padding;
    _clock.setOffset(widget.delay);
    _bindController(widget.controller);
    _syncFromController();
    _refresh(notify: false);
    _scheduleTicker();
  }

  @override
  void didUpdateWidget(FlutterSubtitleView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller
        ..removePositionListener(_positionListener)
        ..removeStatusLister(_statusListener);
      _bufferingSubscription?.cancel();
      _bufferingSubscription = null;
      _bindController(widget.controller);
      _syncFromController();
    } else if (oldWidget.playbackSpeed != widget.playbackSpeed) {
      _clock.setRate(widget.playbackSpeed);
    }
    // 倍速、字幕轨道或输出切换后都按当前真实位置刷新一次，暂停状态也能立即更新。
    _observeEngine();
    if (oldWidget.delay != widget.delay) {
      _clock.setOffset(widget.delay);
    }
    if (oldWidget.configuration.padding != widget.configuration.padding) {
      _padding = widget.configuration.padding;
    }
    _refresh(notify: false);
    _scheduleTicker();
  }

  @override
  void dispose() {
    _stopTicker();
    _bufferingSubscription?.cancel();
    _bufferingSubscription = null;
    widget.controller
      ..removePositionListener(_positionListener)
      ..removeStatusLister(_statusListener);
    super.dispose();
  }

  void _bindController(PlPlayerController controller) {
    controller
      ..addPositionListener(_positionListener)
      ..addStatusLister(_statusListener);
    _bufferingSubscription = controller.isBuffering.listen(
      _onBufferingChanged,
    );
  }

  void _syncFromController() {
    final controller = widget.controller;
    final position = controller.currentPosition;
    _lastControllerPosition = position;
    _clock.sync(
      position,
      playing: controller.enginePlaying && !controller.isBuffering.value,
      rate: widget.playbackSpeed,
    );
  }

  void _onBufferingChanged(bool buffering) {
    if (!mounted) return;
    if (buffering) {
      // 缓冲期间画面与真实位置停住，冻结时钟并立刻停掉计时器。
      _clock.setPlaying(false);
      _stopTicker();
      _refresh();
      return;
    }
    // 缓冲结束时即使没有新的播放状态事件，也按真实位置重新对时并恢复计时。
    _syncFromController();
    _refresh();
    _scheduleTicker();
  }

  void _onPosition(Duration position) {
    if (!mounted) return;
    _lastControllerPosition = position;
    final controller = widget.controller;
    _clock.sync(
      position,
      playing: controller.enginePlaying && !controller.isBuffering.value,
      rate: widget.playbackSpeed,
    );
    _refresh();
    _scheduleTicker();
  }

  void _onStatus(PlayerStatus status) {
    if (!mounted) return;
    _applyPlayingChange(status.isPlaying);
    _refresh();
    _scheduleTicker();
  }

  void _applyPlayingChange(bool playing) {
    if (!playing || _isBuffering) {
      // 暂停、完成或缓冲时停在受控时钟此刻的位置，不用上一次较粗的位置事件回拨。
      _clock.setPlaying(false);
      return;
    }
    final predicted = _clock.mediaPosition;
    final reported = widget.controller.currentPosition;
    final diff = reported > predicted
        ? reported - predicted
        : predicted - reported;
    if (diff > _resumeSnapThreshold) {
      _lastControllerPosition = reported;
      _clock.sync(
        reported,
        playing: true,
        rate: widget.playbackSpeed,
      );
    } else {
      _clock.setPlaying(true);
    }
  }

  void _observeEngine() {
    final controller = widget.controller;
    final position = controller.currentPosition;
    final playing = controller.enginePlaying && !controller.isBuffering.value;
    final speed = widget.playbackSpeed;
    if (_lastControllerPosition != position) {
      _lastControllerPosition = position;
      _clock.sync(position, playing: playing, rate: speed);
      return;
    }
    if (playing != _clock.playing) {
      _applyPlayingChange(playing);
    } else if (!controller.isBuffering.value &&
        speed.isFinite &&
        speed > 0 &&
        speed != _clock.rate) {
      _clock.setRate(speed);
    }
  }

  void _onTick() {
    if (!mounted) return;
    if (_isBuffering) {
      _stopTicker();
      return;
    }
    _observeEngine();
    _refresh();
    if (!_shouldDisplay || !_clock.playing) {
      _stopTicker();
    }
  }

  void _refresh({bool notify = true}) {
    final document = widget.document;
    final next = _shouldDisplay
        ? document!.textAt(_clock.subtitlePosition)
        : null;
    if (next == _text) return;
    if (notify && mounted) {
      setState(() {
        _text = next;
      });
    } else {
      _text = next;
    }
  }

  void _scheduleTicker() {
    if (!_shouldDisplay || _isBuffering || !_clock.playing) {
      _stopTicker();
      return;
    }
    _ticker ??= Timer.periodic(_tickInterval, (_) => _onTick());
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  @override
  Widget build(BuildContext context) {
    final text = _text;
    if (!_shouldDisplay || text == null || text.isEmpty) {
      return const SizedBox.shrink();
    }

    final configuration = widget.configuration;
    Widget textWidget(TextStyle style) => Text(
      text,
      style: style,
      textAlign: configuration.textAlign,
      textScaler: TextScaler.linear(configuration.textScaleFactor ?? 1.0),
    );

    Widget subtitleView() {
      final strokeStyle = configuration.strokeStyle;
      if (strokeStyle != null) {
        return Stack(
          clipBehavior: Clip.none,
          children: [
            textWidget(strokeStyle),
            textWidget(configuration.style),
          ],
        );
      }
      return textWidget(configuration.style);
    }

    return AnimatedContainer(
      margin: _padding,
      duration: _dragDuration,
      alignment: Alignment.bottomCenter,
      child: widget.enableDragSubtitle
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: (details) {
                final bottom = (_padding.bottom - details.delta.dy)
                    .clamp(0.0, 200.0)
                    .toDouble();
                if (bottom == _padding.bottom) return;
                setState(() {
                  _padding = _padding.copyWith(bottom: bottom);
                });
              },
              onVerticalDragEnd: (_) {
                widget.onUpdatePadding?.call(_padding);
              },
              child: subtitleView(),
            )
          : subtitleView(),
    );
  }
}
