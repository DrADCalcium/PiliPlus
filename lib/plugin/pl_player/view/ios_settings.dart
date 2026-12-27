part of 'view.dart';

extension _IosPlayerSettings on _PLVideoPlayerState {
  bool _dismissIosPanel() {
    if (_composing ||
        _coinOpen ||
        _screenshotOpen ||
        _nativeLibrary?.shown == true) {
      _hud.send('closePanel');
      return true;
    }
    if (_formOpen) {
      _formOpen = false;
      ++_formSerial;
      _hud.send('closePanel');
      return true;
    }
    if (_nativeMenu?.shown != true) return false;
    _nativeMenu!.close();
    return true;
  }

  Future<Map?> _form(
    String title, {
    List<PlayerFields>? fields,
    String? body,
    String? confirm,
    int? minutes,
  }) async {
    if (!_activeHud || !_hud.ready) return null;
    final serial = ++_formSerial;
    _formOpen = true;
    final result = await _hud.request<Map>('form', {
      'title': title,
      ..._barTypography,
      'outline': colorScheme.outline.toARGB32(),
      'fields': ?fields,
      'body': ?body,
      'confirm': ?confirm,
      if (minutes != null) ...{'time': true, 'minutes': minutes},
      'accent': _primary.toARGB32(),
      'foreground': colorScheme.onSurface.toARGB32(),
      'background': colorScheme.surface.toARGB32(),
    });
    if (serial != _formSerial) return null;
    _formOpen = false;
    return _activeHud ? result : null;
  }

  String? _timeRemaining({bool header = false}) {
    final timer = shutdownTimerService;
    if (timer.isWaiting) return '当前播放结束后关闭';
    final remaining = timer.deadline?.difference(DateTime.now());
    if (remaining == null || remaining <= Duration.zero) return null;
    final time = DurationUtils.formatDuration(remaining.inSeconds);
    return header ? time : '剩余 $time';
  }

  Future<void> _iosSettings() async {
    if (!_activeHud || plPlayerController.isLive) return;
    final p = plPlayerController;
    final detail = videoDetailController;
    final info = introController;
    final file = p.isFileSource;
    final shader = p.superResolutionType.value;
    final bounds = p.backendBounds;
    final remaining = ValueNotifier(_timeRemaining());
    final timer = remaining.value == null
        ? null
        : Timer.periodic(const Duration(seconds: 1), (_) {
            remaining.value = _timeRemaining() ?? '已结束';
          });
    IosMenuItem row(
      String title,
      IconData icon,
      VoidCallback action, {
      String? note,
    }) => IosMenuItem(title, icon: icon, tap: action, note: note);
    IosMenuItem flip(bool horizontal) {
      final state = horizontal ? p.flipX : p.flipY;
      final reason = bounds.flipBlockedReason;
      return IosMenuItem.toggle(
        horizontal ? '左右翻转' : '上下翻转',
        state.value,
        (value) => state.value = value,
        enabled: reason == null,
        chipGroup: '画面与播放',
        note: reason,
        icon: horizontal ? Icons.flip : CustomIcons.flip_rotate_90,
      );
    }

    final separateAudio = file
        ? p.dataSource is FileSource && !(p.dataSource as FileSource).isMp4
        : detail.audioUrl?.isNotEmpty == true;
    try {
      await _sheet('更多设置', [
        row('添加至「稍后再看」', Icons.watch_later_outlined, info.viewLater),
        if (detail.epId == null)
          row(
            '查看笔记',
            Icons.note_alt_outlined,
            _iosNotes,
          ),
        if (!file)
          row(
            '离线缓存',
            MdiIcons.folderDownloadOutline,
            _iosDownload,
          ),
        if (detail.cover.value.isNotEmpty)
          row(
            '保存封面',
            Icons.image_outlined,
            () => ImageUtils.downloadImg([detail.cover.value]),
          ),
        IosMenuItem(
          '定时关闭',
          icon: Icons.hourglass_top_outlined,
          tap: _iosSchedule,
          liveNote: remaining,
        ),
        if (!file) ...[
          row('播放地址', Icons.link, _iosPlayUrl),
          row(
            '重载视频',
            Icons.refresh,
            () => detail.queryVideoUrl(fromReset: true),
          ),
        ],
        row(
          '超分辨率',
          Icons.stay_current_landscape_outlined,
          () => _sheet('超分辨率', [
            for (final choice in SuperResolutionType.values)
              IosMenuItem(
                choice.label,
                selected: shader == choice,
                tap: () => p.setShader(choice),
              ),
          ]),
          note:
              shader.label +
              (shader != SuperResolutionType.disable &&
                      bounds.suspendsAnime4KForHdr
                  ? ' · HDR 期间已暂挂'
                  : !bounds.supportsAnime4K
                  ? ' · 当前输出不支持'
                  : ''),
        ),
        if (p.hasEngine)
          row(
            '播放器音量',
            Icons.volume_up,
            _iosGain,
            note: bounds.isAvPlayer
                ? '超过 100% 时尝试同轨切换至原生 mpv'
                : '当前 ${p.iosPlayerGain.toStringAsFixed(0)}%',
          ),
        if (!file)
          row(
            'CDN 设置',
            MdiIcons.cloudPlusOutline,
            _iosCdn,
            note: '当前 ${VideoUtils.cdnService.desc}，无法播放请切换',
          ),
        flip(true),
        flip(false),
        if (separateAudio)
          IosMenuItem.toggle(
            '听视频',
            p.onlyPlayAudio.value,
            _iosOnlyAudio,
            chipGroup: '画面与播放',
            icon: Icons.headphones,
          ),
        IosMenuItem.toggle(
          '后台播放',
          p.continuePlayInBackground.value,
          (_) => p.setContinuePlayInBackground(),
          chipGroup: '画面与播放',
          icon: Icons.play_circle_outline,
        ),
        if (!file) ...[
          row(
            '选择画质',
            Icons.play_circle_outline,
            () => _qualityPicker(detailed: true),
            note: '当前画质 ${detail.currentVideoQa.value?.desc ?? ''}',
          ),
          if (detail.currentAudioQa case final audio?)
            row(
              '选择音质',
              Icons.album_outlined,
              _iosAudioQuality,
              note: '当前音质 ${audio.desc}',
            ),
          row(
            '解码格式',
            Icons.av_timer_outlined,
            _iosCodecs,
            note: '当前解码格式 ${detail.currentDecodeFormats.description}',
          ),
        ],
        row(
          '播放顺序',
          Icons.repeat,
          () => _sheet('播放顺序', [
            for (final choice in PlayRepeat.values)
              IosMenuItem(
                choice.label,
                selected: p.playRepeat == choice,
                tap: () => p.setPlayRepeat(choice),
              ),
          ]),
          note: p.playRepeat.label,
        ),
        row('弹幕列表', CustomIcons.dm_on, _iosDanmakuList),
        row('弹幕设置', CustomIcons.dm_settings, _iosDanmakuSettings),
        row('字幕设置', Icons.subtitles_outlined, _iosSubtitleSettings),
        row(
          '加载字幕',
          Icons.file_open_outlined,
          () => PlayerFileActions.load(detail),
        ),
        if (!file && detail.subtitles.isNotEmpty)
          row('保存字幕', Icons.download_outlined, _iosSubtitleExport),
        if (p.systemSession != null && p.systemAudioTracks.length > 1)
          row('音轨', Icons.audiotrack, _iosTracks),
        row('播放信息', Icons.info_outline, _iosDiagnostics),
        row('举报', Icons.report_outlined, () {
          if (!Accounts.main.isLogin) {
            SmartDialog.showToast('账号未登录');
            return;
          }
          PageUtils.reportVideo(detail.aid);
        }),
      ], layout: .settings);
    } finally {
      timer?.cancel();
      remaining.dispose();
    }
  }

  Future<void> _iosPlayUrl() async {
    final detail = videoDetailController;
    final cid = detail.cid.value;
    // One-shot input, never included in a replay snapshot or diagnostic.
    final response = await _form(
      '播放地址',
      fields: [
        {'label': 'Video Url', 'value': detail.videoUrl ?? '', 'url': true},
        {'label': 'Audio Url', 'value': detail.audioUrl ?? '', 'url': true},
      ],
    );
    if (!_activeHud || cid != detail.cid.value) return;
    if (response?['fields'] case [final String video, final String audio]) {
      detail
        ..videoUrl = video
        ..audioUrl = audio
        ..playerInit();
    }
  }

  void _iosOnlyAudio(bool value) {
    final p = plPlayerController;
    if (value == p.onlyPlayAudio.value) return;
    final player = p.videoPlayerController;
    final detail = videoDetailController;
    if (player == null && p.systemSession == null) return;
    final position = p.currentPosition;
    final playing = p.enginePlaying;
    p.onlyPlayAudio.value = value;
    if (player == null ||
        detail.reopenForAudioMode ||
        !value && player.state.tracks.video.length <= 2) {
      _nativeMenu?.close();
      detail
        ..playedTime = position
        ..playerInit(autoplay: playing);
    } else {
      player.setProperty('file-local-options/vid', value ? 'no' : 'auto');
    }
  }

  Future<void> _iosCdn() async {
    final detail = videoDetailController;
    final probe = CdnSpeedProbe(detail.data.dash?.video?.firstOrNull);
    try {
      await _sheet('CDN 设置', [
        for (final service in CDNService.values)
          IosMenuItem(
            service.desc,
            selected: VideoUtils.cdnService == service,
            liveNote: probe.enabled ? probe.result(service.index) : null,
            note: probe.enabled ? '---' : null,
            tap: () {
              VideoUtils.cdnService = service;
              GStorage.setting.put(SettingBoxKey.CDNService, service.name);
              SmartDialog.showToast('已设置为 ${service.desc}，正在重载视频');
              detail.queryVideoUrl(fromReset: true);
            },
          ),
      ], layout: .radio);
    } finally {
      probe.dispose();
    }
  }

  void _iosGain() {
    final p = plPlayerController;
    if (!p.hasEngine) {
      SmartDialog.showToast('当前没有可调的播放器');
      return;
    }
    _sheet('播放器音量', [
      IosMenuItem.slider(
        '播放器音量',
        p.iosPlayerGain.clamp(kMinVolume, kMaxVolume).toDouble(),
        min: kMinVolume,
        max: kMaxVolume,
        step: (kMaxVolume - kMinVolume) / 40,
        digits: 0,
        unit: '%',
        reset: 100,
        continuous: false,
        changed: (value) async {
          if (!_activeHud) return;
          final detail = widget.videoDetailController;
          if (!p.isLive && detail == null) return;
          final content = detail?.cid.value;
          if (p.backendBounds.isAvPlayer && value > 100) _nativeMenu?.close();
          try {
            final applied = p.isLive
                ? await p.applyIosGain(value)
                : await detail!.setIosPlayerGain(value);
            if (applied) return;
          } catch (_) {
            // Keep the old preference on cancellation or a rejected filter.
          }
          if (_activeHud &&
              detail?.isClosed != true &&
              content == detail?.cid.value) {
            SmartDialog.showToast('当前轨道无法应用增益，已保留原设置');
          }
        },
      ),
    ], layout: .gain);
  }

  void _iosTracks() {
    final p = plPlayerController;
    final session = p.systemSession;
    if (session == null) return;
    _sheet('音轨', [
      for (final item in p.systemAudioTracks)
        IosMenuItem(
          item.title.isEmpty ? '音轨 ${item.index + 1}' : item.title,
          note: item.language,
          selected: item.selected,
          tap: () {
            if (identical(session, p.systemSession)) {
              p.selectSystemAudio(item.index);
            }
          },
        ),
    ], layout: .tracks);
  }

  void _iosAudioQuality() {
    final detail = videoDetailController;
    final p = plPlayerController;
    _sheet('选择音质', [
      for (final item in detail.data.dash?.audio ?? [])
        IosMenuItem(
          item.quality,
          note: item.codecs,
          selected: item.id == detail.currentAudioQa?.code,
          tap: () async {
            if (detail.currentAudioQa?.code == item.id) return;
            final quality = AudioQuality.fromCode(item.id);
            detail
              ..plPlayerController.cacheAudioQa = quality.code
              ..currentAudioQa = quality
              ..updatePlayer();
            SmartDialog.showToast('音质已变为：${quality.desc}');
            if (!p.tempPlayerConf) {
              GStorage.setting.put(
                await ConnectivityUtils.isWiFi
                    ? SettingBoxKey.defaultAudioQa
                    : SettingBoxKey.defaultAudioQaCellular,
                item.id,
              );
            }
          },
        ),
    ], layout: .choices);
  }

  void _iosCodecs() {
    final detail = videoDetailController;
    final code = detail.firstVideo.quality.code;
    final formats = {
      for (final item in detail.data.dash?.video ?? [])
        if (item.id == code &&
            item.playUrls.isNotEmpty &&
            VideoDecodeFormatType.tryParse(item.codecs) != null)
          item.codecs!,
    };
    if (formats.isEmpty) {
      SmartDialog.showToast('当前视频没有可选解码格式');
      return;
    }
    _sheet('选择解码格式', [
      for (final codec in formats)
        IosMenuItem(
          VideoDecodeFormatType.fromString(codec).description,
          note: codec,
          selected:
              VideoDecodeFormatType.fromString(codec) ==
              detail.currentDecodeFormats,
          tap: () {
            final format = VideoDecodeFormatType.fromString(codec);
            if (detail.currentDecodeFormats == format) return;
            detail
              ..currentDecodeFormats = format
              ..updatePlayer();
            SmartDialog.showToast('解码已变为：${format.name}');
          },
        ),
    ], layout: .choices);
  }

  void _iosRoutes() {
    final live = _liveBar.liveRoomCtr;
    _sheet('切换路线', [
      for (final (si, stream) in live.stream.indexed)
        for (final (fi, format) in stream.format.indexed)
          for (final (ci, codec) in format.codec.indexed)
            for (final (ui, url) in codec.urlInfo.indexed)
              IosMenuItem(
                '${stream.protocolName ?? si} · ${format.formatName ?? fi} · ${codec.codecName ?? ci} (${codec.currentQn.desc})',
                note: '${url.host}...',
                selected:
                    si == live.streamIndex &&
                    fi == live.formatIndex &&
                    ci == live.codecIndex &&
                    ui == live.liveUrlIndex,
                tap: () {
                  if (si == live.streamIndex &&
                      fi == live.formatIndex &&
                      ci == live.codecIndex &&
                      ui == live.liveUrlIndex) {
                    return;
                  }
                  live.initLiveUrl(
                    streamIndex: si,
                    formatIndex: fi,
                    codecIndex: ci,
                    liveUrlIndex: ui,
                  );
                  if (stream.protocolName != null &&
                      format.formatName != null &&
                      codec.codecName != null) {
                    GStorage.setting.put(SettingBoxKey.liveStream, [
                      stream.protocolName!,
                      format.formatName!,
                      codec.codecName!,
                    ]);
                  }
                },
              ),
    ]);
  }

  Future<void> _iosSchedule() async {
    final timer = shutdownTimerService;
    final live = plPlayerController.isLive;
    if (live) timer.waitUntilCompleted = false;
    final duration = timer.selectedMinutes;
    final times = {
      ...ShutdownTimerService.scheduleMinutes,
      duration,
    }.sorted(Comparable.compare);
    final remaining = ValueNotifier(_timeRemaining(header: true));
    final watch = remaining.value == null
        ? null
        : Timer.periodic(const Duration(seconds: 1), (ticker) {
            remaining.value = _timeRemaining(header: true);
            if (remaining.value == null || timer.isWaiting) ticker.cancel();
          });
    try {
      await _sheet('定时关闭', [
        IosMenuItem('倒计时', placement: .countdown, liveNote: remaining),
        for (final minutes in times)
          IosMenuItem(
            timer.durationLabel(minutes),
            selected: duration == minutes,
            tap: () => timer.schedule(minutes),
          ),
        IosMenuItem(
          '自定义',
          tap: () async {
            final response = await _form('定时关闭', minutes: duration);
            if (response?['minutes'] case final int value) {
              timer.schedule(value);
            }
          },
        ),
        if (!live)
          IosMenuItem.toggle(
            '额外等待视频播放完毕',
            timer.waitUntilCompleted,
            (v) => timer.waitUntilCompleted = v,
          ),
        for (final exit in [false, true])
          IosMenuItem.toggle(
            exit ? '退出APP' : '暂停视频',
            timer.exitAfterTimer == exit,
            (selected) {
              if (selected) timer.exitAfterTimer = exit;
            },
            chipGroup: '倒计时结束:',
          ),
      ], layout: .schedule);
    } finally {
      watch?.cancel();
      remaining.dispose();
    }
  }

  Future<void> _iosDiagnostics() async {
    final p = plPlayerController;
    final performance = await p.iosPerformance();
    if (!_activeHud) return;
    final snapshot = PlaybackInfoSnapshot.capture(
      controller: p,
      performance: performance,
    );
    final report = snapshot.structuredReport;
    final range = snapshot.dynamicRange;
    IosMenuItem info(String title, String value, {bool selectable = false}) =>
        IosMenuItem(
          title,
          note: value,
          multiline: true,
          keepOpen: true,
          selectable: selectable,
          tap: () => Utils.copyText('$title\n$value', toastText: '已复制脱敏诊断信息'),
        );
    await _sheet('播放信息', [
      if (report != null) info('播放诊断', report, selectable: true),
      if (range != null && report?.contains(range) != true)
        info('视频动态范围', range, selectable: true),
      for (final row in snapshot.rows) info(row.title, row.value),
      if (snapshot.isEmpty) IosMenuItem('播放器不存在或已释放，暂无可用播放信息', enabled: false),
      IosMenuItem(
        '复制诊断信息',
        placement: .footer,
        keepOpen: true,
        tap: () => Utils.copyText(snapshot.exportText, toastText: '已复制脱敏诊断信息'),
      ),
      IosMenuItem(
        '保存诊断文件',
        placement: .footer,
        keepOpen: true,
        tap: snapshot.save,
      ),
      IosMenuItem('确定', placement: .footer),
    ], layout: .diagnostics);
  }
}
