part of 'view.dart';

extension _IosPeople on _PLVideoPlayerState {
  Future<void> _iosNotes() async {
    final detail = videoDetailController;
    final oid = detail.aid;
    bool current() => _activeHud && oid == detail.aid;
    while (current()) {
      var page = 1;
      int? total;
      bool end = false;
      final rows = <IosLibraryEntry>[];
      Future<List<IosLibraryEntry>> load(bool previous) async {
        if (end || !current()) return List.of(rows);
        final result = await VideoHttp.getVideoNoteList(oid: oid, page: page);
        if (!current()) return const [];
        if (result case Success(:final response)) {
          total = response.page?.total;
          if (response.list?.isNotEmpty != true) end = true;
          for (final item in response.list ?? []) {
            final author = item.author;
            final mid = author?.mid;
            final id = item.cvid;
            final level = author?.level;
            rows.add(
              IosLibraryEntry(
                author?.name ?? '',
                note: item.summary,
                nameColor:
                    (author?.vipInfo?.status ?? 0) > 0 &&
                        author?.vipInfo?.type == 2
                    ? colorScheme.vipColor
                    : colorScheme.outline,
                duration: item.pubtime,
                cover: author?.face,
                badge: level == null ? null : 'Lv$level',
                open: id == null
                    ? null
                    : () => ArticlePage.toArticlePage(
                        id: id.toString(),
                        type: .read,
                      ),
                hold: mid == null
                    ? null
                    : () => Get.toNamed('/member?mid=$mid'),
              ),
            );
          }
          page++;
          if (total != null && total! >= 0 && rows.length >= total!) end = true;
        } else {
          result.toast();
        }
        return List.of(rows);
      }

      final initial = await load(false);
      if (!current()) return;
      bool refresh = false;
      bool write = false;
      await _iosBrowse(
        total == null ? '笔记' : '笔记($total)',
        [IosLibraryTab('', initial)],
        kind: IosLibraryKind.notes,
        sortable: false,
        load: end ? null : load,
        tools: [
          IosMenuItem('刷新', icon: Icons.refresh, tap: () => refresh = true),
          if (Accounts.main.isLogin)
            IosMenuItem(
              '开始记笔记',
              placement: IosMenuPlacement.footer,
              tap: () => write = true,
            ),
        ],
      );
      if (!current()) break;
      if (write && Accounts.main.isLogin && mounted) {
        final url =
            'https://www.bilibili.com/h5/note-app?oid=$oid&pagefrom=ugcvideo&is_stein_gate=${detail.graphVersion != null ? 1 : 0}';
        await Navigator.of(context).push(
          GetPageRoute(
            page: () => WebviewPage(
              oid: oid,
              title: introController.videoDetail.value.title,
              url: url,
            ),
          ),
        );
      } else if (!refresh) {
        break;
      }
    }
  }

  Future<void> _iosRank() async {
    final live = _liveHeader.liveController;
    final ruid = live.ruid;
    if (ruid == null) return;
    const ranks = LiveContributionRankType.values;
    final pages = List.filled(ranks.length, 0);
    final groups = List.generate(ranks.length, (_) => <IosLibraryEntry>[]);
    await _iosBrowse(
      '贡献榜',
      [
        for (final type in ranks) IosLibraryTab(type.title, const []),
      ],
      kind: IosLibraryKind.rank,
      sortable: false,
      fetch: (index, next) async {
        final page = next ? pages[index] + 1 : 1;
        final type = ranks[index];
        final result = await LiveHttp.liveContributionRank(
          ruid: ruid,
          roomId: live.roomId,
          page: page,
          type: type,
        );
        if (!_activeHud || live.ruid != ruid) return null;
        if (result case Success(:final response)) {
          pages[index] = page;
          final rows = groups[index];
          if (!next) rows.clear();
          for (final item in response.item ?? []) {
            rows.add(
              IosLibraryEntry(
                item.name ?? '',
                cover: item.face,
                positionColor: ColourUtils.index2Color(
                  rows.length,
                  colorScheme.outline,
                ),
                badge: item.uinfoMedal == null
                    ? null
                    : '${item.uinfoMedal!.name ?? ''} ${item.uinfoMedal!.level ?? ''}',
                duration: type == .online_rank ? '${item.score ?? 0}' : null,
                open: item.uid == null
                    ? null
                    : () => Get.toNamed('/member?mid=${item.uid}'),
              ),
            );
          }
          return IosLibraryTab(
            type.title,
            List.of(rows),
            more: (response.item?.length ?? 0) >= 100,
          );
        }
        result.toast();
        return null;
      },
    );
  }
}
