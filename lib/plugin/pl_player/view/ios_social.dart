part of 'view.dart';

extension _IosSocial on _PLVideoPlayerState {
  Future<void> _iosReport(OnReport send, int? mid) async {
    final player = plPlayerController;
    final source = player.cid;
    bool valid() => _activeHud && player.cid == source && Accounts.main.isLogin;
    final options = (player.isLive
        ? ReportOptions.liveDanmakuReport
        : ReportOptions.danmakuReport)['']!;
    final needsText = player.isLive
        ? ReportOptions.liveDanmakuReportCheck
        : ReportOptions.danmakuReportCheck;
    bool block = false;
    int? reason;
    String text = '';
    while (valid()) {
      int? chosen;
      await _sheet('请选择举报的理由', [
        for (final entry in options.entries)
          IosMenuItem(
            entry.value,
            selected: reason == entry.key,
            tap: () => chosen = entry.key,
          ),
        if (mid != null) ...[
          IosMenuItem.toggle(
            '拉黑该用户',
            block,
            (flag) => block = flag,
            checkbox: true,
          ),
          IosMenuItem(
            '本地屏蔽',
            placement: IosMenuPlacement.footer,
            tap: () {
              if (valid()) Pref.setBlackMid(mid);
            },
          ),
        ],
        IosMenuItem('取消', placement: IosMenuPlacement.footer),
      ]);
      final type = chosen;
      if (!valid() || type == null) return;
      reason = type;
      final detail = needsText(type);
      final response = await _form(
        '举报',
        body: options[type],
        confirm: '确定',
        fields: detail
            ? [
                {'label': '请补充问题类型和出现位置等详细信息', 'value': text},
              ]
            : null,
      );
      if (!valid() || response == null) return;
      if (detail) {
        if (response['fields'] case [final String value]) text = value.trim();
        if (text.isEmpty) {
          SmartDialog.showToast('理由不能为空');
          continue;
        }
      }
      SmartDialog.showLoading();
      try {
        final result = await send(
          type,
          detail ? text : null,
          mid != null && block,
        );
        if (result.isSuccess) {
          SmartDialog.showToast('举报成功');
          return;
        }
        result.toast();
      } catch (_) {
        SmartDialog.showToast('提交失败，请重试');
      } finally {
        SmartDialog.dismiss(status: SmartStatus.loading);
      }
    }
  }

  void _iosShare() {
    if (!_activeHud) return;
    final source = videoDetailController.cid.value;
    final actions = introController.shareActions(context);
    void invoke(VoidCallback run) {
      if (_activeHud && videoDetailController.cid.value == source) run();
    }

    _sheet('分享', [
      for (final item in actions)
        IosMenuItem(
          item.title,
          tap: () => invoke(item.run),
          buttons: [
            if (item.precise case final copy?)
              IosMenuItem(
                '精确分享',
                icon: Icons.timer_outlined,
                tap: () => invoke(copy),
              ),
          ],
        ),
    ]);
  }

  Future<void> _iosCoins() async {
    if (!_activeHud || _coinOpen || !_hud.ready) return;
    final intro = introController;
    final offer = intro.prepareCoins();
    if (offer == null) return;
    final source = intro.bvid;
    final balance = GlobalData().coins;
    final text = [
      if (balance != null)
        '硬币余额：${math.max(0.0, balance.toDouble()).toStringAsFixed(1)}',
      if (offer.hasCoin) '已投1枚硬币',
    ].join('，');
    _coinOpen = true;
    plPlayerController.cancelHideTask();
    try {
      final reply = await _hud.request<Map>('coins', {
        'two': offer.hasCopyright,
        'oneEnabled': balance == null || balance >= 1,
        'twoEnabled':
            offer.hasCopyright &&
            !offer.hasCoin &&
            (balance == null || balance >= 2),
        'like': Pref.coinWithLike,
        'text': text,
        'checked': iosGlyph(Icons.check_box_outlined),
        'empty': iosGlyph(Icons.check_box_outline_blank),
        'images': {
          'box': Assets.payBox,
          'one': Assets.coinsOne,
          'two': Assets.coinsTwo,
          'single': Assets.mario,
          'double': Assets.gunSister,
          'insufficient': Assets.notEnough,
          'left': Assets.left,
          'right': Assets.right,
          'leftOff': Assets.leftDisable,
          'rightOff': Assets.rightDisable,
          'close': Assets.panelClose,
          'effect1': Assets.thunder1,
          'effect2': Assets.thunder2,
          'effect3': Assets.thunder3,
        },
      });
      if (!_activeHud ||
          intro.isClosed ||
          intro.bvid != source ||
          !intro.isLogin ||
          reply == null) {
        return;
      }
      final count = reply['count'];
      final available = GlobalData().coins;
      final limit = intro.isHasCopyright(intro.copyright) ? 2 : 1;
      if (count is! int ||
          count < 1 ||
          count > 2 ||
          reply['like'] is! bool ||
          count + intro.coinNum.value > limit ||
          (available != null && available < count)) {
        return;
      }
      await intro.onPayCoin(count, reply['like'] as bool);
    } finally {
      _coinOpen = false;
      if (_activeHud) plPlayerController.hideTaskControls();
    }
  }

  Future<void> _iosFavorite(bool hold) async {
    final intro = introController;
    if (!_activeHud || _favoriteOpen) return;
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    if (!intro.enableQuickFav && hold) return;
    final source = intro.getFavRidType;
    bool current() =>
        _activeHud &&
        !intro.isClosed &&
        intro.getFavRidType == source &&
        Accounts.main.isLogin;
    _favoriteOpen = true;
    try {
      if (intro.enableQuickFav && !hold) {
        await intro.actionFavVideo(isQuick: true);
        return;
      }
      final result = await intro.queryVideoInFolder();
      if (!current()) return;
      if (!result.isSuccess) {
        result.toast();
        return;
      }
      final folders = intro.favFolderData.value.list;
      if (folders == null) return;
      final selected = {
        for (final item in folders)
          if (item.favState == 1) item.id,
      };
      IosMenuItem folder(FavFolderInfo item) {
        final full =
            BiliUtils.isFavFolderFull(item.attr, item.mediaCount) &&
            item.favState != 1;
        return IosMenuItem.toggle(
          item.title,
          selected.contains(item.id),
          (enabled) {
            if (enabled) {
              selected.add(item.id);
            } else {
              selected.remove(item.id);
            }
          },
          icon: BiliUtils.isPublicFav(item.attr)
              ? Icons.folder_outlined
              : Icons.lock_outline,
          checkbox: true,
          enabled: !full,
          note:
              '${NumUtils.numFormat(item.mediaCount)}个内容${full ? '(已满)' : ''} · ${BiliUtils.isPublicFavText(item.attr)}',
        );
      }

      while (current()) {
        bool create = false;
        bool commit = false;
        await _sheet('添加到收藏夹', [
          IosMenuItem(
            '新建收藏夹',
            icon: Icons.add,
            placement: IosMenuPlacement.header,
            tap: () => create = true,
          ),
          for (final item in folders) folder(item),
          IosMenuItem('取消', placement: IosMenuPlacement.footer),
          IosMenuItem(
            '完成',
            selected: true,
            placement: IosMenuPlacement.footer,
            tap: () => commit = true,
          ),
        ], key: 'fav-$source');
        if (!current()) return;
        if (create) {
          final result = await Get.toNamed('/createFav');
          if (!current()) return;
          if (result is FavFolderInfo &&
              !folders.any((item) => item.id == result.id)) {
            folders.insert(math.min(1, folders.length), result);
            selected.add(result.id);
          }
        } else if (commit) {
          for (final item in folders) {
            item.favState = selected.contains(item.id) ? 1 : 0;
          }
          if (await intro.submitFavFolders()) return;
        } else {
          return;
        }
      }
    } finally {
      _favoriteOpen = false;
    }
  }
}
