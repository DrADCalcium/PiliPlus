part of 'view.dart';

/// Data bindings for UIKit. Only business callbacks, preference storage and
/// infrequent snapshots cross this boundary. No Flutter player controls are
/// built on this route.
extension _IosControlBinding on _PLVideoPlayerState {
  IosPresentation get _hud => _presentation!;
  live_bottom.BottomControl get _liveBar =>
      widget.bottomControl! as live_bottom.BottomControl;
  LiveHeaderControl get _liveHeader =>
      widget.headerControl as LiveHeaderControl;
  bool get _activeHud =>
      mounted &&
      _presentation != null &&
      (widget.onManualStart == null
          ? _presentation!.engine == plPlayerController.iosPresentationEngine
          : !videoDetailController.autoPlay);

  Widget _buildIosPlayer() {
    final p = plPlayerController;
    final video = videoController;
    return SizedBox(
      width: maxWidth,
      height: maxHeight,
      child: Stack(
        key: _playerKey,
        fit: StackFit.expand,
        children: [
          if (video is IosSdrOutput)
            Obx(
              () =>
                  p.iosSurface(video.buildView(), alignment: widget.alignment),
            ),
          if (widget.danmuWidget case final danmaku?)
            IosDanmakuScope(adapter: _nativeDanmaku!, child: danmaku),
          _iosOverlays(_hud),
          if (p.isLive) _iosLiveCard(),
          // Separate reactive dependencies keep the clock from rebuilding the
          // action tree. Every observer returns a zero-size noninteractive child.
          Obx(() {
            final active = p.showControls.value;
            final locked = p.controlsLock.value;
            final isFull = isFullScreen;
            final useSafe = p.removeSafeArea;
            final top = _iosNavigation();
            final bottom = _iosTransport();
            final social = _iosSocial();
            final double timeSize = MediaQuery.textScalerOf(context).scale(10);
            _hud.set('controls', {
              'visible': active,
              'lock': locked,
              'full': isFull,
              'live': p.isLive,
              'quick': p.enableQuickDouble,
              'step': p.fastForBackwardInSeconds,
              'fastForward': iosGlyph(Icons.fast_forward, size: 24),
              'fastRewind': iosGlyph(Icons.fast_rewind, size: 24),
              'levels': p.enableSlideVolumeBrightness,
              'slideFS': p.enableSlideFS,
              'reverse': p.fullScreenGestureReverse,
              'zoom': p.backendBounds.supportsZoomPan,
              'slider': p.sliderScale,
              'tapDm': p.enableTapDm,
              'showDm': p.enableShowDanmakuAdaptive.value,
              'thin': p.progressType.name,
              'removeSafeArea': useSafe,
              'timeSize': timeSize,
              'restoreBackground': colorScheme.secondaryContainer
                  .withValues(alpha: 0.8)
                  .toARGB32(),
              'restoreForeground': colorScheme.onSecondaryContainer.toARGB32(),
              'cancelBackground': colorScheme.secondaryContainer.toARGB32(),
              'restoreFont': MediaQuery.textScalerOf(context).scale(14),
              'battery': Pref.showBatteryLevel,
              'top': top,
              'extra': {'right': social},
              'social': social.isNotEmpty,
              'bottom': bottom,
              'left': {
                'left': [
                  if (isFull && p.showFsLockBtn)
                    iosButton(
                      'lock',
                      locked ? '解锁' : '锁定',
                      icon: locked
                          ? FontAwesomeIcons.lock
                          : FontAwesomeIcons.lockOpen,
                      width: 34,
                      size: 15,
                    ),
                ],
              },
              'right': {
                'right': [
                  if (isFull && p.showFsScreenshotBtn)
                    iosButton(
                      'screenshot',
                      '截图',
                      icon: Icons.photo_camera,
                      width: 34,
                      long: kDebugMode && !p.isLive,
                    ),
                ],
              },
            });
            return const SizedBox.shrink();
          }),
          Obx(() {
            final position = p.position.value;
            final duration = p.duration.value;
            _hud.set('time', {
              'position': position * 1000,
              'total': p.durationInMilliseconds > 0
                  ? p.durationInMilliseconds
                  : duration * 1000,
              'buffer': p.buffered.value * 1000,
            });
            return const SizedBox.shrink();
          }),
          Obx(() {
            final accent = _primary;
            final detail = widget.videoDetailController;
            _hud.set('markers', {
              'accent': accent.toARGB32(),
              if (detail != null) ...{
                'segments': [
                  if (p.enableBlock)
                    for (final item in detail.segmentProgressList)
                      {
                        'start': item.start,
                        'end': item.end,
                        'color': item.color.toARGB32(),
                      },
                ],
                'chapters': [
                  if (p.showViewPoints && detail.showVP.value)
                    for (final item in detail.viewPointList)
                      {
                        'end': item.end,
                        'from': ?item.from,
                        'title': item.title ?? '',
                      },
                ],
                if (p.showDmChart && detail.showDmTrendChart.value)
                  'trend': detail.dmTrend.value?.dataOrNull ?? const <double>[],
              },
            });
            return const SizedBox.shrink();
          }),
          if (!p.isLive)
            Obx(() {
              final detail = videoDetailController;
              detail.promptRevision.value;
              final choices = detail.interactiveChoices;
              final revision = _inlineActions.begin();
              _hud.set('prompts', {
                'revision': revision,
                'background': colorScheme.secondaryContainer
                    .withValues(alpha: 0.8)
                    .toARGB32(),
                'foreground': colorScheme.onSecondaryContainer.toARGB32(),
                'font': MediaQuery.textScalerOf(context).scale(14),
                'choices': [
                  for (final choice in choices)
                    _inlineActions.add(
                      choice.option ?? '',
                      () => detail.selectInteractiveChoice(choice),
                    ),
                ],
                'skips': [
                  for (final item in detail.listData)
                    {
                      ..._inlineActions.add(
                        detail.promptTitle(item),
                        () => detail.activatePrompt(item),
                        dismiss: () =>
                            detail.activatePrompt(item, dismiss: true),
                      ),
                      'identity': identityHashCode(item),
                    },
                ],
              });
              return const SizedBox.shrink();
            }),
          Obx(() {
            final busy = p.isBuffering.value;
            final level = p.volume.value;
            final brightness = _brightnessValue.value;
            _hud.set('status', {
              'reconnecting':
                  p.isLive && _liveHeader.liveController.isReconnecting.value,
              'buffering':
                  p.dataStatus.loading || (busy && _nativePlaying.value),
              if (busy) 'buffered': p.buffered.value,
              'font': MediaQuery.textScalerOf(context).scale(12),
              'retry': p.dataStatus.error,
              'feedbackFont': MediaQuery.textScalerOf(context).scale(13),
              'speed': p.longPressStatus.value
                  ? '${p.enableAutoLongPressSpeed ? p.lastPlaybackSpeed * 2 : p.longPressSpeed}倍速中'
                  : '',
              if (_brightnessIndicator.value)
                'brightness': {
                  ...iosGlyph(
                    brightness < 1 / 3
                        ? Icons.brightness_low
                        : brightness < 2 / 3
                        ? Icons.brightness_medium
                        : Icons.brightness_high,
                    size: 18,
                  ),
                  'text': '${(brightness * 100).round()}%',
                },
              if (p.volumeIndicator.value)
                'volume': {
                  ...iosGlyph(
                    level == 0
                        ? Icons.volume_off
                        : level < 0.5
                        ? Icons.volume_down
                        : Icons.volume_up,
                  ),
                  'text': '${(level * 100).round()}%',
                },
            });
            return const SizedBox.shrink();
          }),
        ],
      ),
    );
  }

  Color get _primary => isFullScreen && colorScheme.isLight
      ? colorScheme.inversePrimary
      : colorScheme.primary;

  PlayerFields get _barTypography {
    final scaler = MediaQuery.textScalerOf(context);
    final style = Theme.of(context).textTheme.bodyMedium;
    final family = style?.fontFamily;
    return {
      if (family != null)
        'textFamily': family.contains('/') ? '@custom' : family,
      'textWeight': (style?.fontWeight?.value ?? 400) ~/ 100 - 1,
      'textSize': scaler.scale(13),
    };
  }

  PlayerFields _iosNavigation() {
    final p = plPlayerController;
    final full = isFullScreen;
    final live = p.isLive;
    final source = p.isFileSource;
    final detail = widget.videoDetailController;
    final portrait = live
        ? _liveHeader.isPortrait
        : (widget.headerControl as HeaderControl).isPortrait;
    final width = live ? 34.0 : 42.0;
    PlayerFields button(
      String id,
      String label,
      IconData icon, [
      double size = 20,
    ]) => iosButton(id, label, icon: icon, width: width, size: size);
    String title = '', subtitle = '';
    List<String>? liveDetails;
    int? audienceIndex;
    if (live) {
      final controller = _liveHeader.liveController;
      title = controller.title.value;
      if (full) {
        final liveTime = controller.liveTime.value;
        final elapsed = liveTime == null
            ? ''
            : DurationUtils.formatDurationBetween(
                liveTime * 1000,
                DateTime.now().millisecondsSinceEpoch,
              );
        // The live header has three persistent widget slots. Empty ones
        // still participate in Row.spacing, only the audience opens rank.
        final online = controller.onlineCount.value;
        final name = _liveHeader.upName;
        liveDetails = [
          ?name,
          controller.watchedShow.value ?? '',
          online == null ? '' : '高能观众($online)',
          liveTime == null ? '' : (elapsed.isEmpty ? '刚刚开播' : '开播$elapsed'),
        ];
        if (online != null) audienceIndex = name == null ? 1 : 2;
      }
    } else if (detail != null &&
        (full || (!detail.horizontalScreen && !portrait))) {
      final info = introController.videoDetail.value;
      title = source || info.videos == 1
          ? info.title ?? ''
          : info.pages
                    ?.firstWhereOrNull((e) => e.cid == detail.cid.value)
                    ?.part ??
                info.title ??
                '';
      if (introController.isShowOnlineTotal) {
        subtitle = '${introController.total.value}人正在看';
      }
    }
    return {
      ..._barTypography,
      'titleSize': MediaQuery.textScalerOf(context).scale(live ? 15 : 16),
      'subtitleSize': MediaQuery.textScalerOf(context).scale(live ? 12 : 11),
      'title': title,
      'subtitle': subtitle,
      'lineHeight': DefaultTextStyle.of(context).style.height ?? 1.43,
      'live': live,
      'portrait': portrait,
      'liveDetails': ?liveDetails,
      if (audienceIndex != null) ...{
        'subtitleAction': 'audience',
        'subtitleIndex': audienceIndex,
      },
      'left': [
        if (!live || full) button('back', '返回', FontAwesomeIcons.arrowLeft, 15),
        if (!live && (!full || !portrait))
          button('home', '返回主页', FontAwesomeIcons.house, 15),
      ],
      'right': [
        if (!portrait && (full || (!live && !p.horizontalScreen)))
          iosButton(
            'clock',
            '时间和电量',
            text: '',
            width: Pref.showBatteryLevel ? 99 : 52,
          ),
        if (live) ...[
          if (full) button('send', '发弹幕', Icons.comment_outlined, 18),
          if (IOSPipHelper.isAvailable)
            button('pip', '画中画', Icons.picture_in_picture_outlined, 18),
          button(
            'audioOnly',
            '仅播放音频',
            p.onlyPlayAudio.value
                ? MdiIcons.musicCircle
                : MdiIcons.musicCircleOutline,
            18,
          ),
          button(
            'background',
            p.continuePlayInBackground.value ? '关闭后台播放' : '后台播放',
            p.continuePlayInBackground.value
                ? Icons.play_circle
                : Icons.play_circle_outline,
            18,
          ),
          button('schedule', '定时关闭', Icons.schedule, 18),
          if (p.hasEngine)
            iosButton(
              'liveMore',
              MaterialLocalizations.of(context).showMenuTooltip,
              icon: Icons.more_horiz,
              width: 30,
              size: 18,
            ),
        ] else ...[
          if (!source) ...[
            if (!full) ...[
              if (detail?.isUgc == true)
                button('listen', '听音频', Icons.headphones_outlined, 19),
              button('cast', '投屏', Icons.cast, 19),
            ],
            if (kDebugMode || p.enableSponsorBlock)
              button('postSegment', '提交片段', CustomIcons.shield_play_arrow),
            if (p.enableBlock &&
                detail != null &&
                detail.segmentProgressList.isNotEmpty)
              button('segments', '片段信息', MdiIcons.advertisements, 19),
          ],
          if (!portrait || full) ...[
            button('send', '发弹幕', Icons.comment_outlined, 19),
            _dmButton(width),
            button('dmOptions', '弹幕设置', CustomIcons.dm_settings),
          ],
          if (IOSPipHelper.isAvailable)
            button('pip', '画中画', Icons.picture_in_picture_outlined, 19),
          button('settings', '更多设置', Icons.more_vert_outlined, 19),
        ],
      ],
    };
  }

  PlayerFields _dmButton(double width, {double size = 20}) {
    final show = plPlayerController.enableShowDanmakuAdaptive.value;
    return iosButton(
      'dmToggle',
      show ? '关闭弹幕' : '开启弹幕',
      width: width,
      icon: show ? CustomIcons.dm_on : CustomIcons.dm_off,
      size: size,
    );
  }

  List<PlayerFields> _iosSocial() {
    final p = plPlayerController;
    if (!isFullScreen || p.isLive || p.isFileSource || !p.showFSActionItem) {
      return [];
    }
    final intro = introController;
    PlayerFields item(
      String key,
      String label,
      IconData icon, {
      IconData? active,
      bool selected = false,
      bool hold = false,
    }) => iosButton(
      key,
      label,
      icon: selected ? active ?? icon : icon,
      selected: selected,
      color: selected ? _primary : null,
      size: 18,
      width: 42,
      long: hold,
    );
    return [
      item(
        'like',
        '点赞',
        FontAwesomeIcons.thumbsUp,
        active: FontAwesomeIcons.solidThumbsUp,
        selected: intro.hasLike.value,
        hold: true,
      ),
      item('coin', '投币', FontAwesomeIcons.b, selected: intro.hasCoin),
      item(
        'favorite',
        '收藏',
        FontAwesomeIcons.star,
        active: FontAwesomeIcons.solidStar,
        selected: intro.hasFav.value,
        hold: true,
      ),
      item('cache', '缓存', CustomIcons.download),
      item('share', '分享', FontAwesomeIcons.shareFromSquare),
    ];
  }

  PlayerFields _iosTransport() {
    final p = plPlayerController;
    final full = isFullScreen;
    final playing = _nativePlaying.value;
    final width = full && maxWidth > maxHeight ? 42.0 : 35.0;
    final timeSize = MediaQuery.textScalerOf(context).scale(10);
    final play = iosButton(
      'playOrPause',
      playing ? '暂停' : '播放',
      width: 42,
      size: 20,
      icon: playing ? Icons.pause : Icons.play_arrow,
    )..['playing'] = playing;
    final expand = iosButton(
      'fullscreen',
      full ? '退出全屏' : '全屏',
      width: p.isLive ? 34 : width,
      icon: full ? Icons.fullscreen_exit : Icons.fullscreen,
      size: 24,
    );
    if (p.isLive) {
      final live = _liveBar.liveRoomCtr;
      return {
        ..._barTypography,
        'liveBottom': true,
        'left': [
          play,
          iosButton('refresh', '刷新', icon: Icons.refresh, width: 34, size: 18),
        ],
        'right': [
          iosButton('block', '屏蔽', icon: Icons.block, width: 34, size: 18),
          _dmButton(34, size: 18),
          iosButton(
            'dmOptions',
            '弹幕设置',
            icon: CustomIcons.dm_settings,
            width: 34,
            size: 18,
          ),
          iosButton('fit', '画面比例', text: p.videoFit.value.desc, padding: 20),
          if (live.currentQn.value case final quality?)
            iosButton('qa', '画质', text: quality.desc, padding: 20),
          expand,
        ],
      };
    }
    final info = introController.videoDetail.value;
    final detail = videoDetailController;
    final order = bottomControlOrder(
      file: p.isFileSource,
      season:
          info.ugcSeason != null ||
          info.hasParts ||
          !detail.isUgc ||
          detail.isPlayAll,
      chart: p.showDmChart,
      anime: p.isAnim,
      chapters: p.showViewPoints,
      fullScreen: full,
      desktopPip: false,
      width: maxWidth,
    );
    PlayerFields? field(BottomControlType type) {
      PlayerFields icon(
        String label,
        IconData icon, {
        bool long = false,
        bool selected = true,
        double size = 22,
      }) => iosButton(
        type.name,
        label,
        icon: icon,
        size: size,
        width: width,
        long: long,
        color: selected ? null : const Color(0x80ffffff),
      );
      switch (type) {
        case .playOrPause:
          return play;
        case .time:
          final end = DurationUtils.formatDuration(p.duration.value);
          return iosButton(
            'time',
            '播放进度',
            text: end,
            size: timeSize,
            padding: 0,
          );
        case .pre:
          return icon('上一集', Icons.skip_previous);
        case .next:
          return icon('下一集', Icons.skip_next);
        case .episode:
          return icon('选集', Icons.list);
        case .fit:
          return iosButton('fit', '画面比例', text: p.videoFit.value.desc);
        case .subtitle:
          if (detail.subtitles.isEmpty) return null;
          return icon(
            '字幕',
            detail.vttSubtitlesIndex.value == 0
                ? Icons.closed_caption_off_outlined
                : Icons.closed_caption_off_rounded,
          );
        case .speed:
          return iosButton('speed', '倍速', text: '${p.playbackSpeed}X');
        case .fullscreen:
          return expand;
        case .viewPoints:
          if (detail.viewPointList.isEmpty) return null;
          return icon(
            '分段信息',
            CustomIcons.view_headline_rotate_90,
            long: true,
            selected: detail.showVP.value,
          );
        case .superResolution:
          final bounds = p.backendBounds;
          final suffix = bounds.suspendsAnime4KForHdr
              ? '（HDR 暂挂）'
              : !bounds.supportsAnime4K
              ? '（当前不可用）'
              : '';
          return iosButton(
            type.name,
            '超分辨率',
            text: '${p.superResolutionType.value.label}$suffix',
          );
        case .dmChart:
          if (detail.dmTrend.value?.dataOrNull?.isNotEmpty != true) return null;
          return icon(
            '高能进度条',
            Icons.show_chart,
            selected: detail.showDmTrendChart.value,
          );
        case .qa:
          final quality = detail.currentVideoQa.value;
          if (quality == null || detail.data.dash == null) return null;
          return iosButton('qa', '画质', text: quality.shortDesc);
        case .aiTranslate:
          if (detail.languages.value?.isNotEmpty != true) return null;
          return icon('翻译', Icons.translate, size: 18);
      }
    }

    return {
      ..._barTypography,
      'transport': true,
      'left': [for (final type in order.left) ?field(type)],
      'right': [for (final type in order.right) ?field(type)],
    };
  }
}
