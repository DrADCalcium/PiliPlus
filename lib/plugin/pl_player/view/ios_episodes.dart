part of 'view.dart';

extension _IosEpisodes on _PLVideoPlayerState {
  Future<void> _iosBrowse(
    String title,
    List<IosLibraryTab> tabs, {
    int current = 0,
    bool sortable = true,
    List<IosMenuItem> tools = const [],
    Future<List<IosLibraryEntry>> Function(bool previous)? load,
    bool previous = false,
    IosDownloadOptions? downloads,
    IosLibraryKind kind = IosLibraryKind.video,
    Future<IosLibraryTab?> Function(int, bool)? fetch,
  }) async {
    if (!_activeHud ||
        kind == IosLibraryKind.video &&
            tabs.every((tab) => tab.entries.isEmpty)) {
      return;
    }
    final player = plPlayerController;
    if (widget.onManualStart == null) player.cancelHideTask();
    await _nativeLibrary!.show(
      title: title,
      tabs: tabs,
      tools: tools,
      current: current,
      sortable: sortable,
      accent: _primary,
      foreground: colorScheme.onSurface,
      background: colorScheme.surface,
      theme: {
        ..._barTypography,
        'font14': MediaQuery.textScalerOf(context).scale(14),
        'outline': colorScheme.outline.toARGB32(),
        'variant': colorScheme.onSurfaceVariant.toARGB32(),
      },
      load: load,
      previous: previous,
      downloads: downloads,
      kind: kind,
      fetch: fetch,
    );
    if (widget.onManualStart == null &&
        _activeHud &&
        !_nativeLibrary!.shown &&
        !_formOpen &&
        !_nativeMenu!.shown) {
      player.hideTaskControls();
    }
  }

  void _iosViewPoints() {
    final detail = videoDetailController;
    final position = plPlayerController.position.value;
    String time(int? value) =>
        value == null ? '' : DurationUtils.formatDuration(value);
    final rows = <IosLibraryEntry>[
      for (final point in detail.viewPointList)
        IosLibraryEntry(
          point.title ?? '',
          cover: point.url,
          note: '${time(point.from)} - ${time(point.to)}',
          current:
              point.from != null &&
              point.to != null &&
              position >= point.from! &&
              position < point.to!,
          open: point.from == null
              ? null
              : () => plPlayerController.seekTo(Duration(seconds: point.from!)),
        ),
    ];
    final enabled = detail.showVP.value;
    _iosBrowse(
      '看点',
      [IosLibraryTab('', rows)],
      sortable: false,
      tools: [
        IosMenuItem(
          enabled ? '隐藏看点' : '显示看点',
          icon: enabled ? Icons.visibility : Icons.visibility_off,
          selected: enabled,
          tap: () {
            detail.showVP.toggle();
            _iosViewPoints();
          },
        ),
      ],
    );
  }

  void _iosCover(ugc.BaseEpisodeItem item, String title, String url) {
    _sheet(title, [
      if (item.aid != null || item.bvid != null)
        IosMenuItem(
          '稍后再看',
          icon: Icons.watch_later_outlined,
          tap: () => UserHttp.toViewLater(aid: item.aid, bvid: item.bvid),
        ),
      IosMenuItem(
        '分享',
        icon: Icons.share,
        tap: () => ImageUtils.onShareImg(url),
      ),
      IosMenuItem(
        '保存封面图',
        icon: Icons.download,
        tap: () => ImageUtils.downloadImg([url]),
      ),
    ]);
  }

  String _iosStats({
    num? views,
    num? comments,
    String? author,
    int? published,
  }) {
    final date = published == null || published <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(published * 1000);
    return [
      if (author?.isNotEmpty == true) author!,
      if (date != null) '${date.year}-${date.month}-${date.day}',
      if (views != null) '$views 播放',
      if (comments != null) '$comments 弹幕',
    ].join('  ');
  }

  IosLibraryEntry _iosEpisode(ugc.BaseEpisodeItem item, bool current) {
    final detail = videoDetailController;
    String? cover = item.cover;
    String title = item.title ?? '';
    String? note;
    String? badge = item.badge;
    num? seconds;
    List<IosLibraryEntry> parts = const [];
    switch (item) {
      case Part part:
        title = part.part ?? title;
        cover = part.firstFrame ?? ugcController.videoDetail.value.pic;
        seconds = part.duration;
        note = _iosStats(published: part.ctime);
      case ugc.EpisodeItem episode:
        final arc = episode.arc;
        seconds = arc?.duration;
        note = _iosStats(
          views: arc?.stat?.view,
          comments: arc?.stat?.danmaku,
          published: arc?.pubdate,
        );
        if (episode.attribute == 8) badge = '充电专属';
        final pages = current && ugcController.videoDetail.value.hasParts
            ? ugcController.videoDetail.value.pages
            : episode.pages;
        if (pages != null && pages.length > 1) {
          parts = [
            for (final (i, part) in pages.indexed)
              IosLibraryEntry(
                'P${i + 1} ${part.part ?? ''}',
                current: current && part.cid == detail.cid.value,
                open: () {
                  if (current && part.cid == detail.cid.value) return;
                  part
                    ..bvid ??=
                        episode.bvid ??
                        (episode.aid == null
                            ? null
                            : IdUtils.av2bv(episode.aid!))
                    ..cover ??= cover;
                  ugcController.onChangeEpisode(part);
                },
              ),
          ];
        }
      case pgc.EpisodeItem episode:
        title = episode.showTitle ?? title;
        seconds = episode.from == 'pugv'
            ? episode.duration
            : (episode.duration == null ? null : episode.duration! ~/ 1000);
        note = _iosStats(
          views: episode.from == 'pugv' ? episode.play : null,
          published: episode.pubTime,
        );
      case MediaListItemModel media:
        seconds = media.duration;
        note = _iosStats(
          author: media.upper?.name,
          views: media.cntInfo?.play,
          comments: media.cntInfo?.danmaku,
        );
        if (media.type == 24 && media.intro?.isNotEmpty == true) {
          note = '${media.intro}\n$note';
        }
    }
    return IosLibraryEntry(
      title,
      current: current,
      cover: cover,
      duration: seconds == null ? null : DurationUtils.formatDuration(seconds),
      note: note,
      badge: badge,
      parts: parts,
      hold: cover?.isNotEmpty == true
          ? () => _iosCover(item, title, cover!)
          : null,
      remove:
          item is MediaListItemModel &&
              detail.canRemoveMedia &&
              detail.mediaList.length > 1
          ? () => _iosRemoveMedia(item)
          : null,
      open: current
          ? null
          : () {
              if (item is MediaListItemModel && item.type != 2) {
                SmartDialog.showToast('不支持播放该类型视频');
                return;
              }
              if (item.badge == '会员' && !Accounts.isVideoVip) {
                SmartDialog.showToast('需要大会员');
              }
              if (item is pgc.EpisodeItem) {
                pgcController.onChangeEpisode(
                  item,
                  episodeType: pgcController.episodeType,
                );
              } else {
                ugcController.onChangeEpisode(item);
              }
            },
    );
  }

  Future<void> _iosRemoveMedia(MediaListItemModel item) async {
    final detail = videoDetailController;
    if (!detail.canRemoveMedia || detail.mediaList.length <= 1) return;
    final response = await _form('移出播放列表', body: item.title, confirm: '确定');
    if (!_activeHud) return;
    if (response != null && detail.mediaList.length > 1) {
      await detail.removeMediaItem(item);
    }
    if (_activeHud) _iosMediaList();
  }

  Future<void> _iosMediaList() async {
    final detail = videoDetailController;
    if (detail.mediaList.isEmpty) await detail.getMediaList();
    if (!_activeHud || detail.mediaList.isEmpty) return;
    List<IosLibraryEntry> entries() => [
      for (final item in detail.mediaList)
        _iosEpisode(item, item.bvid == detail.bvid),
    ];
    final desc = detail.mediaDescending;
    final count = detail.args['count'];
    final more = count is! int || detail.mediaList.length < count;
    await _iosBrowse(
      detail.watchLaterTitle,
      [IosLibraryTab('', entries())],
      sortable: false,
      previous: detail.canLoadPreviousMedia,
      load: !more
          ? null
          : (previous) async {
              await detail.getMediaList(isLoadPrevious: previous);
              return _activeHud ? entries() : const [];
            },
      tools: [
        IosMenuItem(
          desc ? '顺序播放' : '倒序播放',
          icon: desc ? MdiIcons.sortDescending : MdiIcons.sortAscending,
          tap: detail.reverseMediaList,
        ),
      ],
    );
  }

  Future<void> _iosEpisodes() async {
    final detail = videoDetailController;
    final info = introController.videoDetail.value;
    if (detail.isPlayAll && !info.hasParts) return _iosMediaList();
    if (!detail.isUgc) {
      final pgc = pgcController;
      final normal = pgc.episodeType == .episode;
      final episodes = normal
          ? pgc.pgcItem.episodes
          : pgc.pgcItem.sections?.elementAtOrNull(pgc.sectionIndex)?.episodes;
      if (episodes == null) return;
      return _iosBrowse('剧集', [
        IosLibraryTab('', [
          for (final (i, e) in episodes.indexed)
            _iosEpisode(e, i == (normal ? pgc.episodeIndex : pgc.pvIndex)),
        ]),
      ]);
    }
    final intro = ugcController;
    final sections = info.ugcSeason?.sections;
    final season = sections != null && sections.isNotEmpty;
    final tabs = <IosLibraryTab>[];
    final tools = <IosMenuItem>[];
    final current = season ? intro.sectionIndex : 0;
    if (season) {
      for (final (tab, section) in sections.indexed) {
        tabs.add(
          IosLibraryTab(section.title ?? '分区 ${tab + 1}', [
            for (final (i, e)
                in section.episodes?.indexed ??
                    const <(int, ugc.EpisodeItem)>[])
              _iosEpisode(e, tab == current && i == intro.seasonIndex),
          ]),
        );
      }
      final id = info.seasonId;
      if (id != null && Accounts.main.isLogin) {
        var subscribed = intro.seasonFavState[id];
        if (subscribed == null) {
          final result = await VideoHttp.videoRelation(bvid: intro.bvid);
          if (!_activeHud || info != intro.videoDetail.value) return;
          if (result case Success(:final response)) {
            subscribed = response.seasonFav ?? false;
            intro.seasonFavState[id] = subscribed;
          }
        }
        if (subscribed case final bool on) {
          tools.add(
            IosMenuItem(
              on ? '取消订阅' : '订阅',
              icon: on
                  ? Icons.notifications_off_outlined
                  : Icons.notifications_active_outlined,
              selected: on,
              tap: () async {
                final result = await FavHttp.seasonFav(isFav: on, seasonId: id);
                if (result.isSuccess) {
                  intro.seasonFavState[id] = !on;
                  SmartDialog.showToast('${on ? '取消' : ''}订阅成功');
                } else {
                  result.toast();
                }
                if (_activeHud) _iosEpisodes();
              },
            ),
          );
        }
      }
    } else {
      final pages = info.pages;
      if (pages == null) return;
      tabs.add(
        IosLibraryTab('', [
          for (final (i, part) in pages.indexed)
            _iosEpisode(part, i == intro.partIndex),
        ]),
      );
    }
    final reverse = season
        ? sections.elementAtOrNull(current)?.isReversed == true
        : info.isPageReversed;
    if (widget.onReverseEpisodes case final callback?) {
      tools.add(
        IosMenuItem(
          reverse ? '正序播放' : '倒序播放',
          icon: reverse ? MdiIcons.sortDescending : MdiIcons.sortAscending,
          tap: () => callback(isSeason: season),
        )..data['activeOnly'] = true,
      );
    }
    await _iosBrowse(
      season ? '合集' : '分P',
      tabs,
      current: current,
      tools: tools,
    );
  }
}
