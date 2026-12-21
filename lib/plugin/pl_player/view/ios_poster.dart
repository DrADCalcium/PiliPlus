part of 'view.dart';

/// A cover is independent of playback. It owns no player, audio session,
/// brightness listener, or playback timer. Share the native library and sheets.
extension _IosPoster on _PLVideoPlayerState {
  void _initIosPoster() {
    final view = _presentation = IosPresentation(
      engine: 0,
      viewport: 0,
      live: false,
      interactive: true,
      onAction: _posterAction,
    );
    _nativeMenu = IosMenu(view);
    _nativeLibrary = IosLibrary(view);
    plPlayerController.iosDismissPanel = _closeIosPanel;
    view.set('poster', {
      'back': iosButton(
        'posterBack',
        '返回',
        icon: FontAwesomeIcons.arrowLeft,
        size: 15,
      ),
      'home': iosButton(
        'posterHome',
        '返回主页',
        icon: FontAwesomeIcons.house,
        size: 15,
      ),
      'menu': iosButton('posterMore', '更多', icon: Icons.more_vert, size: 22),
    });
    unawaited(_loadPosterIcon(view));
  }

  void _disposeIosPoster() {
    if (identical(plPlayerController.iosDismissPanel, _closeIosPanel)) {
      plPlayerController.iosDismissPanel = null;
    }
    _dismissIosPanel();
    _nativeMenu?.dispose();
    _nativeLibrary?.dispose();
    _presentation?.dispose();
    _presentation = null;
  }

  Future<void> _loadPosterIcon(IosPresentation view) async {
    final bytes = await RenderPlay.posterArtwork;
    if (_activeHud && bytes != null) view.set('posterIcon', {'data': bytes});
  }

  Widget _buildIosPoster() => Obx(() {
    final url = videoDetailController.cover.value;
    if (url != _posterSource) {
      _posterSource = url;
      unawaited(_loadPosterCover(url, ++_posterRevision));
    }
    return _hud.buildView(size: Size(maxWidth, maxHeight));
  });

  Future<void> _loadPosterCover(String source, int revision) async {
    _hud.set('posterCover', const {});
    if (source.isEmpty) return;
    final edge = (maxWidth * MediaQuery.devicePixelRatioOf(context)).ceil();
    try {
      final file = await CacheManager.manager.getSingleFile(
        ImageUtils.thumbnailUrl(source, 60),
        headers: Constants.baseHeaders,
      );
      if (!_activeHud || revision != _posterRevision) return;
      final bytes = await file.readAsBytes();
      if (_activeHud && revision == _posterRevision) {
        _hud.set('posterCover', {'data': bytes, 'edge': edge});
      }
    } on Object {
      // A missing cover must not prevent manually starting a local/online video.
    }
  }

  Future<Object?> _posterAction(String action, Map arguments) async {
    if (!_activeHud) return null;
    if (action == 'panelChange') {
      _handleNativeAction(action, arguments);
      return null;
    }
    if (action != 'action' || arguments['phase'] != 'tap') return null;
    final detail = videoDetailController;
    switch (arguments['id']) {
      case 'posterPlay':
        widget.onManualStart?.call();
      case 'posterBack':
        Get.back<void>();
      case 'posterHome':
        plPlayerController.onCloseAll();
      case 'posterMore':
        await _sheet('', [
          IosMenuItem('稍后再看', tap: introController.viewLater),
          if (detail.epId == null) IosMenuItem('查看笔记', tap: _iosNotes),
          if (!detail.isFileSource) IosMenuItem('缓存视频', tap: _iosDownload),
          if (detail.cover.value.isNotEmpty)
            IosMenuItem(
              '保存封面',
              tap: () => ImageUtils.downloadImg([detail.cover.value]),
            ),
          if (!detail.isFileSource && detail.isUgc)
            IosMenuItem('听音频', tap: detail.toAudioPage),
          IosMenuItem(
            '举报',
            tap: () {
              if (!Accounts.main.isLogin) {
                SmartDialog.showToast('账号未登录');
              } else {
                PageUtils.reportVideo(detail.aid);
              }
            },
          ),
        ], anchor: 'posterMore');
    }
    return null;
  }
}
