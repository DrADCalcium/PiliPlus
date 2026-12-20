part of 'view.dart';

extension _IosDownloads on _PLVideoPlayerState {
  Future<void> _iosDownload() =>
      videoDetailController.onDownload(context, present: _iosDownloadPicker);

  Future<void> _iosDownloadPicker(VideoDownloads selection) async {
    if (!_activeHud) return;
    final source = videoDetailController.cid.value;
    bool active() => _activeHud && source == videoDetailController.cid.value;
    var wifi = await ConnectivityUtils.isWiFi;
    if (!active()) return;
    final service = selection.service;
    final controls = IosDownloadOptions(
      describe: () => {
        'quality': [for (final option in VideoQuality.values) option.desc],
        'qualityIndex': VideoQuality.values.indexOf(selection.quality),
        'qualityTitle': selection.quality.desc,
        'audio': [for (final option in AudioQuality.values) option.desc],
        'audioIndex': AudioQuality.values.indexOf(selection.audioQuality),
        'audioTitle': selection.audioQuality.desc,
        'captions': service.cachePlayInfo,
        'captionIcon': iosGlyph(
          service.cachePlayInfo
              ? Icons.subtitles_outlined
              : Icons.subtitles_off_outlined,
        ),
        'network': iosGlyph(wifi ? Icons.wifi : Icons.signal_cellular_alt),
        'wifi': wifi,
      },
      configure: (field, value) {
        if (!active()) return;
        switch (field) {
          case 'quality' when value < VideoQuality.values.length:
            selection.quality = VideoQuality.values[value];
          case 'audio' when value < AudioQuality.values.length:
            selection.audioQuality = AudioQuality.values[value];
          case 'captions' when value <= 1:
            if (service.cachePlayInfo != (value == 1)) {
              service.toggleCachePlayInfo();
            }
        }
      },
    );
    final observer = Connectivity().onConnectivityChanged.listen((data) {
      final next = data.contains(ConnectivityResult.wifi);
      if (active() && wifi != next) {
        wifi = next;
        _nativeLibrary?.refreshDownloads(controls);
      }
    }, onError: (_) {});
    try {
      final entries = <IosLibraryEntry>[];
      for (final (i, item) in selection.episodes.indexed) {
        final metadata = _iosEpisode(item, selection.index == i);
        final parts = <IosLibraryEntry>[];
        if (item is ugc.EpisodeItem && (item.pages?.length ?? 0) > 1) {
          for (final (j, part) in item.pages!.indexed) {
            parts.add(
              IosLibraryEntry(
                'P${j + 1} ${part.part ?? ''}',
                current: part.cid == source,
                downloaded: () => selection.cidSet.contains(part.cid),
                open: () {
                  if (active()) {
                    selection.enqueue(
                      indexInSeason: i,
                      episode: part,
                      parent: item,
                    );
                  }
                },
              ),
            );
          }
        }
        entries.add(
          IosLibraryEntry(
            metadata.title,
            cover: metadata.cover,
            note: metadata.note,
            duration: metadata.duration,
            badge: metadata.badge,
            current: metadata.current,
            parts: parts,
            hold: metadata.hold,
            downloaded: () => parts.isNotEmpty
                ? parts.every((part) => part.downloaded!())
                : selection.cidSet.contains(item.cid),
            open: parts.isNotEmpty
                ? null
                : () {
                    if (active()) {
                      selection.enqueue(indexInSeason: i, episode: item);
                    }
                  },
          ),
        );
      }
      while (active()) {
        bool all = false;
        bool manage = false;
        await _iosBrowse(
          '离线缓存',
          [IosLibraryTab('', entries)],
          sortable: false,
          downloads: controls,
          tools: [
            IosMenuItem('缓存全部', tap: () => all = true),
            IosMenuItem('查看缓存', tap: () => manage = true),
          ],
        );
        if (!active()) break;
        if (all) {
          final answer = await _form('确定缓存全部？', confirm: '确定');
          if (answer != null && active()) selection.enqueueAll();
        } else if (manage && mounted) {
          await Navigator.of(context)
              .push(GetPageRoute(page: () => const DownloadPage()));
        } else {
          break;
        }
      }
    } finally {
      await observer.cancel();
    }
  }
}
