part of 'view.dart';

extension _IosPlayerActions on _PLVideoPlayerState {
  void _handleNativeAction(String action, Map args) {
    final p = plPlayerController;
    final phase = args['phase'];
    switch (action) {
      case 'action':
        _iosButton(args['id'] as String, phase as String);
      case 'superChat':
        if (p.isLive) _iosChatAction(args);
      case 'coinLike':
        if (_coinOpen && args['value'] is bool) {
          GStorage.setting.put(SettingBoxKey.coinWithLike, args['value']);
        }
      case 'prompt':
        if (!p.isLive && !p.controlsLock.value) _inlineActions.handle(args);
      case 'loadEmotes':
        if (_composing && args['serial'] == _draftSerial && p.isLive) {
          _iosLoadEmotes(_draftSerial);
        }
      case 'panelChange':
        if (args.containsKey('library')) {
          _nativeLibrary?.change(args);
        } else {
          _nativeMenu?.change(args);
        }
      case 'screen':
        if (args['full'] != isFullScreen && !p.controlsLock.value) {
          p.triggerFullScreen(status: args['full'] == true);
        }
      case 'skip':
        if (p.isLive || p.controlsLock.value) return;
        final seconds = args['seconds'] as int;
        if (seconds < 0) {
          p.onBackward(Duration(seconds: -seconds));
        } else if (seconds > 0) {
          p.onForward(Duration(seconds: seconds));
        }
      case 'hold':
        _holdSpeed(args['active'] == true);
      case 'level':
        final delta = (args['delta'] as num?)?.toDouble() ?? 0;
        switch (phase) {
          case 'begin':
            _gestureType = args['brightness'] == true
                ? GestureType.left
                : GestureType.right;
            _startLevelDrag(delta);
          case 'move':
            _updateLevelDrag(delta);
          case 'end' || 'cancel':
            _endLevelDrag(cancel: phase == 'cancel');
            _gestureType = null;
        }
      case 'seek':
        _iosSeek(phase as String, args['ms'] as int);
      case 'dmHit':
        _iosHit(args);
      case 'dmAction':
        _iosMessageAction(args['id'] as int, args['action'] as String);
    }
  }

  // In particular a finger may lift before the asynchronous rate change has
  // reached the engine. Settle it before restoring the user's previous speed.
  void _holdSpeed(bool active) {
    final p = plPlayerController;
    if (p.isLive || _nativeHolding == active) return;
    _nativeHolding = active;
    final engine = _hud.engine;
    _nativeSpeed = _nativeSpeed
        .then((_) async {
          if (engine != p.iosPresentationEngine ||
              active && (!_nativeHolding || !mounted)) {
            return;
          }
          await p.setLongPressStatus(active);
        })
        .catchError((Object e) {
          if (!active && engine == p.iosPresentationEngine) {
            p.longPressStatus.value = false;
          }
        });
  }

  void _cancelIosGesture() {
    _holdSpeed(false);
    _endLevelDrag(cancel: true);
    _gestureType = null;
    if (_nativeTriple) _triple('cancel');
    if (_nativeSeeking) _iosSeek('cancel', 0);
  }

  void _iosSeek(String phase, int ms) {
    final p = plPlayerController;
    if (phase == 'begin') {
      if (p.isLive || p.controlsLock.value) return;
      _nativeSeeking = true;
      _onHorizontalDragStart();
      return;
    }
    if (!_nativeSeeking) return;
    if (phase == 'cancel' || phase == 'commit') {
      _nativeSeeking = false;
      _previewRevision++;
      p.seekToPos = phase == 'commit' && !p.controlsLock.value
          ? Duration(milliseconds: ms.clamp(0, p.durationInMilliseconds))
          : null;
      _onHorizontalDragEnd();
      return;
    }
    if (phase == 'corner') {
      ++_previewRevision;
      p.hidePreviewIfNeeded();
      return;
    }
    final seconds = ms ~/ 1000;
    p.seekPosition.value = seconds;
    if (!p.isFileSource && p.showSeekPreview) {
      p.updatePreviewIndex(seconds);
      _iosPreview(seconds, ++_previewRevision);
    }
  }

  Future<void> _iosPreview(int second, int revision) async {
    final p = plPlayerController;
    final index = p.previewIndex.value;
    if (!p.showPreview.value || index == null || p.videoShot == null) return;
    final data = p.videoShot!.data;
    if (data.image.isEmpty ||
        data.imgXLen < 1 ||
        data.imgYLen < 1 ||
        data.totalPerImage < 1) {
      return;
    }
    final page = (index ~/ data.totalPerImage).clamp(0, data.image.length - 1);
    final offset = index % data.totalPerImage;
    final height = isFullScreen && !p.isVertical ? 108.0 : 81.0;
    final message = <String, Object>{
      'second': second,
      'page': page,
      'cols': data.imgXLen,
      'rows': data.imgYLen,
      'x': offset % data.imgXLen,
      'y': offset ~/ data.imgXLen,
      'height': maxHeight > 190 ? math.min(height, maxHeight - 140) : height,
    };
    if (_previewPage != page) {
      final url = data.image[page];
      try {
        final file = await CacheManager.manager.getSingleFile(
          ImageUtils.safeThumbnailUrl(url),
          key: Utils.getFileName(url, fileExt: false),
          headers: Constants.baseHeaders,
        );
        if (!_activeHud ||
            revision != _previewRevision ||
            await file.length() > 16 * 1024 * 1024) {
          return;
        }
        message['image'] = await file.readAsBytes();
      } catch (_) {
        return;
      }
    }
    if (!_activeHud || revision != _previewRevision) return;
    _previewPage = page;
    _hud.send('thumbnail', message);
  }

  void _iosHit(Map args) {
    final item = _nativeDanmaku?.message(args['id'] as int);
    if (item == null || item.extra == null) {
      _hud.send('dmClose');
      return;
    }
    final extra = item.extra;
    final seek =
        !plPlayerController.isLive && _getValidOffset(item.text) != null;
    _hud.send('dmMenu', {
      ...args.cast<String, Object>(),
      'buttons': [
        if (extra is VideoDanmaku)
          iosButton(
            'like',
            '点赞',
            icon: extra.isLike
                ? CustomIcons.player_dm_tip_like_solid
                : CustomIcons.player_dm_tip_like,
            hint: extra.like > 0 ? '${extra.like}' : null,
          )
        else
          iosButton('author', '用户主页', icon: MdiIcons.accountOutline),
        iosButton('copy', '复制', icon: CustomIcons.player_dm_tip_copy, size: 19),
        if (extra is VideoDanmaku && item.selfSend)
          iosButton('delete', '撤回', icon: CustomIcons.player_dm_tip_recall)
        else
          iosButton('report', '举报', icon: CustomIcons.player_dm_tip_back),
        if (seek)
          iosButton('jump', '跳转', icon: Icons.gps_fixed_outlined, size: 18),
      ],
    });
  }

  void _iosMessageAction(int id, String action) {
    final item = _nativeDanmaku?.message(id);
    if (item == null) return;
    final p = plPlayerController;
    final extra = item.extra;
    switch (action) {
      case 'copy':
        Utils.copyText(item.text);
      case 'jump' when !p.isLive:
        if (_getValidOffset(item.text) case final sec?) {
          p.seekTo(Duration(seconds: sec));
        }
      case 'author' when extra is LiveDanmaku:
        Get.toNamed('/member?mid=${extra.mid}');
      case 'like' when extra is VideoDanmaku && p.cid != null:
        HeaderControl.likeDanmaku(extra, p.cid!);
      case 'delete'
          when extra is VideoDanmaku && item.selfSend && p.cid != null:
        HeaderControl.deleteDanmaku(extra.id, p.cid!);
      case 'report':
        if (extra is LiveDanmaku) {
          HeaderControl.reportLiveDanmaku(
            context,
            present: _iosReport,
            roomId: _liveBar.liveRoomCtr.roomId,
            msg: item.text,
            extra: extra,
          );
        } else if (extra is VideoDanmaku && !item.selfSend) {
          HeaderControl.reportDanmaku(
            context,
            extra: extra,
            ctr: p,
            present: _iosReport,
          );
        }
    }
  }

  void _triple(String phase) {
    final p = plPlayerController;
    if (phase == 'tap') {
      introController.actionLikeVideo();
      return;
    }
    if (phase == 'hold') {
      if (_nativeTriple) return;
      p.tripling = _nativeTriple = true;
      introController.onStartTriple();
    } else if (_nativeTriple) {
      p
        ..tripling = _nativeTriple = false
        ..hideTaskControls();
      introController.onCancelTriple(phase == 'release');
    }
  }

  Future<void> _iosScreenshot() async {
    if (_screenshotOpen || !_activeHud) return;
    final p = plPlayerController;
    final support = p.backendBounds.screenshot;
    if (!support.supported) {
      SmartDialog.showToast(support.reason ?? '当前输出不支持截图');
      return;
    }
    final hud = _hud;
    final cid = p.cid;
    final time = DurationUtils.formatDuration(
      p.positionInMilliseconds / 1000,
    ).replaceAll(':', '-');
    _screenshotOpen = true;
    try {
      SmartDialog.showToast('点击弹窗或按 Enter 保存截图');
      final bytes = await hud.request<Uint8List>('screenshot', {
        'border': colorScheme.surface.toARGB32(),
      });
      if (!_activeHud || hud != _presentation || cid != p.cid) return;
      if (bytes == null) {
        SmartDialog.showToast('未能取得当前画面，已取消保存截图');
      } else if (bytes.isNotEmpty) {
        await ImageUtils.saveByteImg(
          bytes: bytes,
          fileName: 'screenshot_${cid}_$time',
        );
      }
    } on Object {
      SmartDialog.dismiss();
      SmartDialog.showToast('保存失败');
    } finally {
      _screenshotOpen = false;
    }
  }

  void _iosButton(String id, String phase) {
    final p = plPlayerController;
    if (id == 'like' && !p.isLive) {
      _triple(phase);
      return;
    }
    if (phase != 'tap' && phase != 'hold') return;
    final hold = phase == 'hold';
    switch (id) {
      case 'settings':
        _iosSettings();
      case 'dmOptions':
        _iosDanmakuSettings();
      case 'schedule':
        _iosSchedule();
      case 'liveMore' when p.isLive:
        _sheet(
          '',
          iosLiveMenu(
            gain: p.iosPlayerGain,
            routes: _iosRoutes,
            diagnostics: _iosDiagnostics,
            volume: _iosGain,
          ),
          anchor: 'liveMore',
        );
      case 'chrome':
        p.controls = !p.showControls.value;
      case 'lock':
        _cancelIosGesture();
        p.onLockControl(!p.controlsLock.value);
      case 'back':
        if (p.isLive && isFullScreen) {
          p.triggerFullScreen(status: false);
        } else {
          p.onPopInvokedWithResult(false, null);
        }
      case 'home':
        p.onCloseAll();
      case 'playOrPause':
        p.onDoubleTapCenter();
      case 'fullscreen':
        p.triggerFullScreen(status: !isFullScreen);
      case 'pip':
        p.togglePip();
      case 'screenshot':
        if (hold && kDebugMode && !p.isLive) {
          _screenshotWebp();
        } else {
          _iosScreenshot();
        }
      case 'retry':
        p.refreshPlayer();
      case 'dmToggle':
        final enabled = p.enableShowDanmakuAdaptive..toggle();
        if (!p.tempPlayerConf) {
          GStorage.setting.put(
            p.isLive
                ? SettingBoxKey.enableShowLiveDanmaku
                : SettingBoxKey.enableShowDanmaku,
            enabled.value,
          );
        }
      case 'fit':
        _sheet('画面比例', [
          for (final fit in VideoFitType.values)
            IosMenuItem(
              p.backendBounds.supportsFit(fit) ? fit.desc : '${fit.desc}（不支持）',
              selected: fit == p.videoFit.value,
              tap: () => p.toggleVideoFit(fit),
            ),
        ], anchor: id);
      case 'qa':
        _qualityPicker();
      case 'send':
        if (p.isLive) {
          _liveHeader.liveController.onSendDanmaku(false, true);
        } else {
          videoDetailController.showShootDanmakuSheet();
        }
      case 'audience' when p.isLive:
        _iosRank();
      case 'refresh' when p.isLive:
        _liveBar.onRefresh();
      case 'block' when p.isLive:
        final live = _liveBar.liveRoomCtr;
        if (kDebugMode || live.isMainLogin) {
          Get.toNamed(
            '/liveDmBlockPage',
            parameters: {'roomId': live.roomId.toString()},
            arguments: live,
          );
        } else {
          SmartDialog.showToast('账号未登录');
        }
      case 'audioOnly' when p.isLive:
        p.onlyPlayAudio.toggle();
        _liveHeader.onPlayAudio();
      case 'background':
        p.setContinuePlayInBackground();
      case 'pre':
        if (!introController.prevPlay()) SmartDialog.showToast('已经是第一集了');
      case 'next':
        if (!introController.nextPlay()) SmartDialog.showToast('已经是最后一集了');
      case 'dmChart':
        videoDetailController.showDmTrendChart.toggle();
      case 'superResolution':
        _sheet('超分辨率', [
          for (final mode in SuperResolutionType.values)
            IosMenuItem(
              mode.label,
              selected: p.superResolutionType.value == mode,
              tap: () => p.setShader(mode),
            ),
        ], anchor: id);
      case 'viewPoints':
        if (hold) {
          videoDetailController.showVP.toggle();
          feedBack();
        } else {
          _iosViewPoints();
        }
      case 'episode':
        _iosEpisodes();
      case 'aiTranslate':
        final detail = videoDetailController;
        _sheet('翻译', [
          IosMenuItem(
            '关闭翻译',
            selected: detail.currLang.value == '',
            tap: () => detail.setLanguage(''),
          ),
          for (final language in detail.languages.value ?? [])
            if (language.lang case final String lang)
              IosMenuItem(
                language.title ?? lang,
                selected: detail.currLang.value == lang,
                tap: () => detail.setLanguage(lang),
              ),
        ], anchor: id);
      case 'subtitle':
        final detail = videoDetailController;
        _sheet('字幕', [
          IosMenuItem(
            '关闭字幕',
            selected: detail.vttSubtitlesIndex.value == 0,
            tap: () => detail.setSubtitle(0),
          ),
          for (final (i, sub) in detail.subtitles.indexed)
            IosMenuItem(
              sub.lanDoc ?? sub.lan,
              selected: i + 1 == detail.vttSubtitlesIndex.value,
              tap: () => detail.setSubtitle(i + 1),
            ),
        ], anchor: id);
      case 'speed':
        _sheet('倍速', [
          for (final speed in p.speedList)
            IosMenuItem(
              '${speed}X',
              selected: p.playbackSpeed == speed,
              tap: () => p.setPlaybackSpeed(speed),
            ),
        ], anchor: id);
      case 'listen':
        videoDetailController.toAudioPage();
      case 'cast':
        videoDetailController.onCast();
      case 'postSegment':
        _iosEditSegments();
      case 'segments':
        _iosSegments();
      case 'coin':
        _iosCoins();
      case 'favorite':
        _iosFavorite(hold);
      case 'cache':
        _iosDownload();
      case 'share':
        _iosShare();
    }
  }

  Future<bool> _sheet(
    String title,
    List<IosMenuItem> rows, {
    String? anchor,
    String? key,
    IosMenuLayout layout = IosMenuLayout.standard,
  }) async {
    if (!_activeHud) return false;
    final p = plPlayerController;
    if (widget.onManualStart == null) p.cancelHideTask();
    final theme = Theme.of(context);
    final themedMenu = const {
      'posterMore',
      'liveMore',
      'superChat',
    }.contains(anchor);
    final popup = theme.popupMenuTheme;
    final popupColor = themedMenu
        ? popup.color ?? colorScheme.surfaceContainer
        : const Color(0xCC000000);
    final shown = await _nativeMenu!.show(
      title,
      rows,
      anchor: anchor,
      key: key,
      layout: layout,
      theme: {
        ..._barTypography,
        if (anchor != null) ...{
          'live': p.isLive,
          'popupSize': MediaQuery.textScalerOf(context).scale(
            anchor == 'liveMore' || anchor == 'posterMore' ? 14 : 13,
          ),
          'textWeight':
              (theme.textTheme.labelLarge?.fontWeight?.value ?? 500) ~/ 100 - 1,
          'highlight': theme.highlightColor.toARGB32(),
          'splash': theme.splashColor.toARGB32(),
        },
        'outline': colorScheme.outline.toARGB32(),
        'onPrimary': colorScheme.onPrimary.toARGB32(),
        'onPrimaryContainer': colorScheme.onPrimaryContainer.toARGB32(),
        'track': colorScheme.surfaceContainerHighest.toARGB32(),
        'variant': colorScheme.onSurfaceVariant.toARGB32(),
        'container': colorScheme.secondaryContainer.toARGB32(),
        'onContainer': colorScheme.onSecondaryContainer.toARGB32(),
        'inactive': colorScheme.onInverseSurface.toARGB32(),
        'refresh': iosGlyph(Icons.refresh, size: 24),
        'done': iosGlyph(Icons.done, size: 24),
        'info': iosGlyph(Icons.info_outline, size: 16),
        'font18': MediaQuery.textScalerOf(context).scale(18),
        'font14': MediaQuery.textScalerOf(context).scale(14),
        'font12': MediaQuery.textScalerOf(context).scale(12),
      },
      accent: anchor == null ? colorScheme.primary : _primary,
      background: anchor == null
          ? colorScheme.surface
          : ElevationOverlay.applySurfaceTint(
              popupColor,
              popup.surfaceTintColor,
              popup.elevation ?? 3,
            ),
      foreground: anchor == null || themedMenu
          ? colorScheme.onSurface
          : Colors.white,
    );
    if (widget.onManualStart == null &&
        _activeHud &&
        _nativeMenu?.shown == false) {
      p.hideTaskControls();
    }
    return shown;
  }

  void _qualityPicker({bool detailed = false}) {
    final p = plPlayerController;
    if (p.isLive) {
      final live = _liveBar.liveRoomCtr;
      _sheet('画质', [
        for (final quality in live.acceptQnList)
          IosMenuItem(
            quality.desc,
            selected: quality == live.currentQn.value,
            tap: () => live.changeQn(quality),
          ),
      ], anchor: 'qa');
      return;
    }
    final detail = videoDetailController;
    final available = detail.data.dash?.video?.availableVideoQualities;
    if (available == null) {
      SmartDialog.showToast('当前视频不支持选择画质');
      return;
    }
    _sheet(
      detailed ? '选择画质' : '画质',
      [
        if (detailed)
          IosMenuItem(
            '画质说明',
            placement: .titleInfo,
            note: '标灰画质需要bilibili会员（已是会员？请关闭无痕模式）；4k和杜比视界播放效果可能不佳',
          ),
        for (final format in detail.data.supportFormats ?? [])
          if (format.quality case final int quality)
            IosMenuItem(
              format.newDesc ?? quality.toString(),
              trailing: detailed ? format.format : null,
              allowReselect: detailed && detail.canRetryCurrentQuality,
              selected: detail.currentVideoQa.value?.code == quality,
              enabled: available.contains(quality),
              tap: () {
                if (detail.currentVideoQa.value?.code != quality ||
                    detailed && detail.canRetryCurrentQuality) {
                  detail.selectVideoQuality(quality);
                }
              },
            ),
      ],
      anchor: detailed ? null : 'qa',
      layout: detailed ? .choices : .standard,
    );
  }
}
