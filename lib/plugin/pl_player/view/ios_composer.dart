part of 'view.dart';

extension _IosComposer on _PLVideoPlayerState {
  Future<Map?> _showComposer(PlayerFields data) async {
    if (!_activeHud || !_hud.ready || _composing) return null;
    _composing = true;
    final serial = ++_draftSerial;
    plPlayerController.cancelHideTask();
    try {
      final response = await _hud.request<Map>('compose', {
        'serial': serial,
        'live': plPlayerController.isLive,
        'accent': colorScheme.primary.toARGB32(),
        'variant': colorScheme.onSurfaceVariant.toARGB32(),
        'outline': colorScheme.outline.toARGB32(),
        'container': colorScheme.secondaryContainer.toARGB32(),
        'onContainer': colorScheme.onSecondaryContainer.toARGB32(),
        'inactive': colorScheme.onInverseSurface.toARGB32(),
        ..._barTypography,
        'font18': MediaQuery.textScalerOf(context).scale(18),
        'dialog': colorScheme.surface.toARGB32(),
        'panelHeight': MediaQuery.isTabletOf(context) ? 300.0 : 170.0,
        'edit': iosGlyph(Icons.edit, size: 22),
        'foreground': colorScheme.onSurface.toARGB32(),
        'background': colorScheme.surface.toARGB32(),
        'clear': iosGlyph(Icons.clear, size: 22),
        'send': iosGlyph(Icons.send, size: 22),
        'toggle': iosGlyph(
          plPlayerController.isLive
              ? Icons.emoji_emotions_outlined
              : Icons.text_format,
          size: plPlayerController.isLive ? 22 : 24,
        ),
        ...data,
      });
      if (serial != _draftSerial || !_activeHud) return null;
      return response;
    } finally {
      _composing = false;
      if (_activeHud) plPlayerController.hideTaskControls();
    }
  }

  Future<void> _iosComposeVideo(bool Function() valid) async {
    final detail = videoDetailController;
    final p = plPlayerController;
    final progress = p.positionInMilliseconds;
    final posted = await IosVideoDraft.compose(
      active: () => valid() && _activeHud,
      isVip: () => Accounts.isMainVip,
      edit: () {
        final style = detail.dmConfig;
        return _showComposer({
          'text': detail.savedDanmaku ?? '',
          'mode': style?.mode ?? 1,
          'size': style?.fontSize ?? 25,
          'color': (style?.color ?? Colors.white).toARGB32(),
          'colors': [for (final c in SendDanmakuPanel.palette) c.toARGB32()],
        });
      },
      save: (draft) {
        detail
          ..savedDanmaku = draft.text
          ..dmConfig = draft.style;
      },
      publish: (draft) {
        feedBack();
        return SendDanmakuPanel.publish(
          cid: detail.cid.value,
          bvid: detail.bvid,
          progress: progress,
          text: draft.text,
          mode: draft.style.mode,
          fontSize: draft.style.fontSize,
          color: draft.style.color,
        );
      },
      onError: () => SmartDialog.showToast('弹幕发送失败，请重试'),
    );
    if (posted != null && valid() && _activeHud) {
      detail.savedDanmaku = null;
      SmartDialog.showToast('发送成功');
      p.danmakuController?.addDanmaku(posted);
    }
  }

  Future<void> _iosLoadEmotes(int serial) async {
    final live = _liveHeader.liveController;
    final data = <PlayerFields>[];
    final unique = <String>[];
    try {
      final response = await LiveHttp.getLiveEmoticons(roomId: live.roomId);
      if (response case Success(:final response)) {
        for (final group in response ?? []) {
          final cells = <PlayerFields>[];
          for (final emote in group.emoticons ?? []) {
            final token = emote.emoticonUnique;
            if (group.pkgType != 3 && (token == null || token.isEmpty)) {
              continue;
            }
            cells.add({
              'title': emote.emoji ?? '',
              'url': emote.url ?? '',
              'width': emote.width ?? 80,
              'height': emote.height ?? 80,
              if (group.pkgType != 3) 'direct': unique.length,
            });
            if (group.pkgType != 3) unique.add(token!);
          }
          if (cells.isNotEmpty) {
            data.add({'cover': group.currentCover ?? '', 'items': cells});
          }
        }
      }
    } catch (_) {
      /* No emotes does not disable the keyboard. */
    }
    if (!_activeHud || !_composing || _draftSerial != serial) return;
    _uniqueEmotes = unique;
    _hud.send('emotes', {'serial': serial, 'groups': data});
  }

  Future<void> _iosComposeLive(bool fromEmote) async {
    final live = _liveHeader.liveController;
    if (_liveSending || live.isClosed) return;
    _liveSending = true;
    final room = live.roomId;
    bool valid() => _activeHud && !live.isClosed && live.roomId == room;
    try {
      while (valid()) {
        final draft = IosLiveDraft(live.savedDanmaku);
        final medal = live.medal.value;
        _uniqueEmotes = const [];
        final result = await _showComposer({
          'text': draft.text,
          'reply': ?draft.mention?.text,
          'emoji': fromEmote,
          if (live.isMainLogin && (medal != null || live.hasMedal))
            'medal': medal == null
                ? '未佩戴'
                : '${medal.name ?? ''} ${medal.level ?? ''}',
        });
        if (!valid() || result == null) return;
        final value = result['text'];
        if (value is! String) return;
        live.savedDanmaku = draft.revise(
          value,
          keepMention: result['reply'] == true,
        );
        if (result['action'] == 'medal') {
          await _iosMedals();
          continue;
        }
        if (result['action'] != 'send') return;
        final index = result['direct'];
        final direct = index is int
            ? _uniqueEmotes.elementAtOrNull(index)
            : null;
        if (index != null && direct == null ||
            direct == null && value.trim().isEmpty) {
          return;
        }
        try {
          final sent = await LiveSendDmPanel.publish(
            live,
            live.savedDanmaku ?? [],
            message: direct,
            dmType: direct == null ? null : 1,
            emoticonOptions: direct == null ? null : '[object Object]',
          );
          if (!valid()) return;
          if (sent) {
            live.savedDanmaku = null;
            SmartDialog.showToast('发送成功');
            return;
          }
        } catch (_) {
          SmartDialog.showToast('弹幕发送失败，请重试');
        }
      }
    } finally {
      _liveSending = false;
      _uniqueEmotes = const [];
    }
  }

  Future<void> _iosMedals() async {
    final live = _liveHeader.liveController;
    final ctr = live.medalController;
    await ctr.onRefresh();
    while (_activeHud && !live.isClosed) {
      final items = ctr.loadingState.value.dataOrNull;
      if (items == null || items.isEmpty) return;
      Future<void>? action;
      await _sheet('我的粉丝勋章', [
        for (final item in items)
          IosMenuItem(
            '${item.uinfoMedal.name ?? ''} ${item.uinfoMedal.level ?? ''}   ${item.anchorInfo.nickName}',
            selected: item.medal.wearingStatus == 1,
            tap: () {
              action = () async {
                final wearing = item.medal.wearingStatus == 1;
                final ok = wearing
                    ? await ctr.onTakeOff(item)
                    : await ctr.onWear(item);
                if (!ok || !_activeHud) return;
                final refreshed = await live.getUserMedal();
                final current = live.medal.value;
                if (!wearing &&
                    refreshed &&
                    current != null &&
                    current.id != item.uinfoMedal.id) {
                  SmartDialog.showToast('该直播间不支持展示其他粉丝牌');
                }
              }();
            },
          ),
        if (!ctr.isEnd)
          IosMenuItem('加载更多', tap: () => action = ctr.onLoadMore()),
        IosMenuItem('展示设置', tap: () => action = _iosMedalSettings()),
        IosMenuItem(
          '勋章管理',
          tap: () {
            action = () async {
              await Get.to(() => const FansMedalPage());
              if (_activeHud) await live.getUserMedal();
            }();
          },
        ),
      ]);
      if (action == null) return;
      await action;
    }
  }

  Future<void> _iosMedalSettings() async {
    final ctr = _liveHeader.liveController.medalController;
    if (ctr.config == null && !await ctr.getConfigPlus()) return;
    if (!_activeHud || ctr.config == null) return;
    final config = ctr.config!;
    await _sheet('展示设置', [
      IosMenuItem.toggle(
        '个人空间公开显示佩戴的粉丝勋章',
        !config.closeSpaceMedal,
        (value) => ctr.setConfigPlus(
          key: ConfigPlusData.kCloseSpaceMedalKey,
          status: !value,
        ),
      ),
      IosMenuItem.toggle(
        '勋章墙公开显示所有的粉丝勋章',
        !config.closeSpaceMedal && !config.onlyShowWearing,
        (value) {
          if (config.closeSpaceMedal) {
            SmartDialog.showToast('需先开启“个人空间公开显示佩戴的粉丝勋章”');
            return;
          }
          ctr.setConfigPlus(
            key: ConfigPlusData.kOnlyShowWearingKey,
            status: !value,
          );
        },
        note: '关闭后，勋章墙仅显示佩戴中的勋章',
      ),
    ]);
  }
}
