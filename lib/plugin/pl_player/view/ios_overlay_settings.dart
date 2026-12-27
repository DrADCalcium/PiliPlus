part of 'view.dart';

extension _IosOverlaySettings on _PLVideoPlayerState {
  IosMenuItem _percent(
    String name,
    double value,
    double reset,
    ValueChanged<double> set, {
    double min = 0,
    double max = 1,
    double step = 0.01,
  }) => IosMenuItem.slider(
    name,
    value,
    min: min,
    max: max,
    step: step,
    reset: reset,
    unit: '%',
    factor: 100,
    changed: (v) => set((v * 100).round() / 100),
  );

  Future<void> _iosSubtitleSettings() async {
    final p = plPlayerController;
    final detail = videoDetailController;
    void update(void Function() apply) {
      apply();
      p.updateSubtitleStyle();
    }

    await _sheet('字幕设置', [
      _percent(
        '字体大小',
        p.subtitleFontScale,
        1,
        (v) => update(() => p.subtitleFontScale = v),
        min: 0.5,
        max: 2.5,
      ),
      _percent(
        '全屏字体大小',
        p.subtitleFontScaleFS,
        1.5,
        (v) => update(() => p.subtitleFontScaleFS = v),
        min: 0.5,
        max: 2.5,
      ),
      IosMenuItem.slider(
        '字体粗细',
        p.subtitleFontWeight + 1,
        min: 1,
        max: 9,
        step: 1,
        digits: 0,
        reset: 6,
        suffix: '（可能无法精确调节）',
        changed: (v) => update(() => p.subtitleFontWeight = v.round() - 1),
      ),
      IosMenuItem.slider(
        '描边粗细',
        p.subtitleStrokeWidth,
        min: 0,
        max: 5,
        step: 0.5,
        reset: 2,
        changed: (v) => update(() => p.subtitleStrokeWidth = v),
      ),
      IosMenuItem.slider(
        '左右边距',
        p.subtitlePaddingH,
        min: 0,
        max: 100,
        step: 1,
        reset: 24,
        digits: 0,
        changed: (v) => update(() => p.subtitlePaddingH = v.round()),
      ),
      IosMenuItem.slider(
        '底部边距',
        p.tmpSubtitlePaddingB ?? p.subtitlePaddingB,
        min: 0,
        max: 200,
        step: 1,
        reset: 24,
        digits: 0,
        changed: (v) => update(() {
          final bottom = v.round();
          if (p.showControls.value && !p.controlsLock.value && bottom < 70) {
            p
              ..tmpSubtitlePaddingB = bottom
              ..subtitlePaddingB = 70;
          } else {
            p
              ..tmpSubtitlePaddingB = null
              ..subtitlePaddingB = bottom;
          }
        }),
      ),
      _percent(
        '背景不透明度',
        p.subtitleBgOpacity,
        0.67,
        (v) => update(() => p.subtitleBgOpacity = v),
      ),
      IosMenuItem.slider(
        '字幕偏移',
        detail.subtitleDelayMs.value / 1000,
        min: -5,
        max: 5,
        step: 0.05,
        digits: 2,
        unit: ' 秒',
        suffix: '（正数延后）',
        reset: 0,
        changed: (v) =>
            detail.setSubtitleDelay(Duration(milliseconds: (v * 1000).round())),
      ),
    ], layout: .sliders);
    if (!p.tempPlayerConf) p.putSubtitleSettings();
  }

  void _iosSubtitleExport([SubtitleFormat format = SubtitleFormat.vtt]) {
    final detail = videoDetailController;
    final cid = detail.cid.value;
    _sheet('保存字幕', [
      IosMenuItem(
        '格式',
        note: format.label,
        detail: true,
        tap: () => _sheet('格式', [
          for (final option in SubtitleFormat.values)
            IosMenuItem(
              option.label,
              selected: option == format,
              tap: () => _iosSubtitleExport(option),
            ),
        ]),
      ),
      for (final (i, sub) in detail.subtitles.indexed)
        IosMenuItem(
          sub.lanDoc ?? sub.lan,
          enabled: sub.subtitleUrl?.isNotEmpty == true,
          tap: () {
            if (detail.cid.value != cid ||
                i >= detail.subtitles.length ||
                !identical(detail.subtitles[i], sub)) {
              return;
            }
            PlayerFileActions.exportSubtitle(
              detail,
              introController,
              i,
              format,
            );
          },
        ),
    ]);
  }

  Future<void> _iosDanmakuSettings() async {
    final p = plPlayerController;
    final controller = p.danmakuController;
    void update(void Function() apply) {
      apply();
      controller?.updateOption(
        DanmakuOptions.get(
          notFullscreen: !isFullScreen,
          speed: p.playbackSpeed,
        ),
      );
    }

    await _sheet('弹幕设置', [
      if (!p.isLive) ...[
        IosMenuItem(
          '屏蔽管理(${p.filters.count})',
          placement: .sliderAction,
          tap: () => Get.toNamed('/danmakuBlock', arguments: p),
        ),
        IosMenuItem.slider(
          '智能云屏蔽',
          DanmakuOptions.danmakuWeight,
          min: 0,
          max: 11,
          step: 1,
          digits: 0,
          unit: ' 级',
          indicatorUnit: '',
          changed: (v) => DanmakuOptions.danmakuWeight = v.round(),
        ),
      ],
      for (final (code, label) in const [
        (2, '滚动'),
        (5, '顶部'),
        (4, '底部'),
        (6, '彩色'),
        (7, '高级'),
      ])
        IosMenuItem.toggle(
          label,
          DanmakuOptions.blockTypes.contains(code),
          (v) => update(() {
            if (v) {
              DanmakuOptions.blockTypes.add(code);
            } else {
              DanmakuOptions.blockTypes.remove(code);
            }
            DanmakuOptions.blockColorful = DanmakuOptions.blockTypes.contains(
              6,
            );
          }),
          chipGroup: '按类型屏蔽',
        ),
      IosMenuItem.toggle(
        '海量弹幕',
        DanmakuOptions.danmakuMassiveMode,
        (v) => update(() => DanmakuOptions.danmakuMassiveMode = v),
        chipGroup: '其他',
      ),
      IosMenuItem.toggle(
        '固定转滚动',
        DanmakuOptions.danmakuStatic2Scroll,
        (v) => update(() => DanmakuOptions.danmakuStatic2Scroll = v),
        chipGroup: '其他',
      ),
      IosMenuItem.toggle(
        '滚动弹幕固定速度',
        DanmakuOptions.danmakuFixedV,
        (v) => update(() => DanmakuOptions.danmakuFixedV = v),
        chipGroup: '其他',
      ),
      _percent(
        '显示区域',
        DanmakuOptions.danmakuShowArea,
        0.5,
        (v) => update(() => DanmakuOptions.danmakuShowArea = v),
        min: 0.1,
        step: 0.1,
      ),
      _percent(
        '不透明度',
        p.danmakuOpacity.value,
        1,
        (v) => p.danmakuOpacity.value = v,
      ),
      IosMenuItem.slider(
        '字体粗细',
        DanmakuOptions.danmakuFontWeight + 1,
        min: 1,
        max: 9,
        step: 1,
        digits: 0,
        reset: 6,
        suffix: '（可能无法精确调节）',
        changed: (v) =>
            update(() => DanmakuOptions.danmakuFontWeight = v.round() - 1),
      ),
      IosMenuItem.slider(
        '描边粗细',
        DanmakuOptions.danmakuStrokeWidth,
        min: 0,
        max: 5,
        step: 0.5,
        reset: 1.5,
        changed: (v) => update(() => DanmakuOptions.danmakuStrokeWidth = v),
      ),
      _percent(
        '字体大小',
        DanmakuOptions.danmakuFontScale,
        1,
        (v) => update(() => DanmakuOptions.danmakuFontScale = v),
        min: 0.5,
        max: 2.5,
      ),
      _percent(
        '全屏字体大小',
        DanmakuOptions.danmakuFontScaleFS,
        1.2,
        (v) => update(() => DanmakuOptions.danmakuFontScaleFS = v),
        min: 0.5,
        max: 2.5,
      ),
      IosMenuItem.slider(
        '滚动弹幕时长',
        DanmakuOptions.danmakuDuration,
        min: 1,
        max: 50,
        step: 1,
        unit: ' 秒',
        indicatorUnit: '',
        reset: 7,
        changed: (v) => update(() => DanmakuOptions.danmakuDuration = v),
      ),
      IosMenuItem.slider(
        '静态弹幕时长',
        DanmakuOptions.danmakuStaticDuration,
        min: 1,
        max: 50,
        step: 1,
        unit: ' 秒',
        indicatorUnit: '',
        reset: 4,
        changed: (v) => update(() => DanmakuOptions.danmakuStaticDuration = v),
      ),
      IosMenuItem.slider(
        '弹幕行高',
        DanmakuOptions.danmakuLineHeight,
        min: 1,
        max: 3,
        step: 0.1,
        reset: 1.6,
        discrete: false,
        changed: (v) => update(
          () => DanmakuOptions.danmakuLineHeight = (v * 10).round() / 10,
        ),
      ),
    ], layout: .sliders);
    if (!p.tempPlayerConf) await DanmakuOptions.save(p.danmakuOpacity.value);
  }

  Future<void> _iosDanmakuList() async {
    final messages = await _nativeDanmaku!.snapshot();
    if (!_activeHud) return;
    _sheet('弹幕列表', [
      IosMenuItem('刷新', icon: Icons.refresh, tap: _iosDanmakuList),
      for (final item in messages)
        if (item.extra case final VideoDanmaku data)
          IosMenuItem(
            item.text,
            multiline: true,
            note: data.like > 0 ? '${data.like} 赞' : null,
            icon: data.isLike
                ? CustomIcons.player_dm_tip_like_solid
                : CustomIcons.player_dm_tip_like,
            hold: () => Utils.copyText(item.text),
            tap: () => _iosMessageDetail(item, data),
          ),
    ]);
  }

  void _iosMessageDetail(DmContent item, VideoDanmaku extra) {
    final p = plPlayerController;
    final cid = p.cid;
    if (cid == null) return;
    final offset = _getValidOffset(item.text);
    _sheet('弹幕', [
      IosMenuItem(
        item.text,
        multiline: true,
        hold: () => Utils.copyText(item.text),
        tap: () => Utils.copyText(item.text),
      ),
      IosMenuItem(
        extra.isLike ? '取消点赞' : '点赞',
        icon: extra.isLike
            ? CustomIcons.player_dm_tip_like_solid
            : CustomIcons.player_dm_tip_like,
        tap: () async {
          await HeaderControl.likeDanmaku(extra, cid);
          if (_activeHud && cid == p.cid) _iosDanmakuList();
        },
      ),
      if (item.selfSend)
        IosMenuItem(
          '撤回',
          icon: CustomIcons.player_dm_tip_recall,
          tap: () => HeaderControl.deleteDanmaku(extra.id, cid),
        )
      else
        IosMenuItem(
          '举报',
          icon: CustomIcons.player_dm_tip_back,
          tap: () => HeaderControl.reportDanmaku(context, extra: extra, ctr: p),
        ),
      if (offset != null)
        IosMenuItem(
          '跳转',
          icon: Icons.gps_fixed_outlined,
          tap: () => p.seekTo(Duration(seconds: offset)),
        ),
    ]);
  }
}
