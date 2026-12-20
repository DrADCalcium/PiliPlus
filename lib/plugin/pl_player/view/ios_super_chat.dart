part of 'view.dart';

extension _IosSuperChat on _PLVideoPlayerState {
  Widget _iosLiveCard() => Obx(() {
    final live = _liveHeader.liveController;
    final full = isFullScreen;
    final item = full && live.showSuperChat && live.enableFSSC
        ? live.fsSC.value
        : null;
    _hud.set(
      'superChat',
      item == null
          ? {}
          : iosSuperChat(
              item,
              width: Pref.fullScreenSCWidth,
              scale: live.fsSCScale,
              opacity: live.fsSCOpacity,
            ),
    );
    return const SizedBox.shrink();
  });

  Future<void> _iosChatAction(Map args) async {
    if (!_activeHud || !plPlayerController.isLive || !isFullScreen) return;
    final live = _liveHeader.liveController;
    final item = live.fsSC.value;
    if (item == null || item.id != args['id']) return;
    final action = args['phase'];
    if (action == 'expire' || action == 'close') {
      if (action == 'expire') item.expired = true;
      live.fsSC.value = null;
      return;
    }
    if (action == 'search' || action == 'video') {
      final text = args['text'];
      if (text is! String || text.isEmpty || !item.message.contains(text)) {
        return;
      }
      if (action == 'search') {
        Get.toNamed('/searchResult', parameters: {'keyword': text});
      } else {
        PiliScheme.videoPush(null, text);
      }
      return;
    }
    if (action != 'menu') return;
    final hud = _hud;
    final id = {'id': item.id};
    bool current() => _activeHud && identical(item, live.fsSC.value);
    try {
      await _sheet('醒目留言', [
        IosMenuItem(
          '访问: ${item.userInfo.uname}',
          tap: () {
            if (current()) Get.toNamed('/member?mid=${item.uid}');
          },
        ),
        IosMenuItem(
          '复制 SC 信息',
          tap: () {
            if (current()) {
              Utils.copyText(Utils.jsonEncoder.convert(item.toJson()));
            }
          },
        ),
        IosMenuItem(
          '保存为图片',
          tap: () async {
            if (!current()) return;
            final bytes = await hud.request<Uint8List>('superChatImage', id);
            if (bytes == null || bytes.isEmpty) {
              if (current()) SmartDialog.showToast('保存图片失败');
              return;
            }
            ImageUtils.saveByteImg(
              bytes: bytes,
              fileName:
                  'Bili_SuperChat_${item.roomid}_${item.userInfo.uname}_￥${item.price}_${item.id}',
            );
          },
        ),
        IosMenuItem(
          '举报',
          tap: () {
            if (current()) {
              live.reportSC(item, present: (send) => _iosReport(send, null));
            }
          },
        ),
      ], anchor: 'superChat');
    } finally {
      hud.send('superChatResume', id);
    }
  }
}
