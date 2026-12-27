import 'package:PiliPlus/plugin/pl_player/ios_native/menu.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/presentation.dart';
import 'package:flutter/material.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';

/// Covers are public thumbnails only. Media sources, account objects and
/// signed request parameters stay in the page controller.
String? iosLibraryCover(String? value) {
  if (value == null || value.isEmpty) return null;
  final uri = Uri.tryParse(value.startsWith('//') ? 'https:$value' : value);
  if (uri == null ||
      !['http', 'https'].contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      ![
        'hdslb.com',
        'biliimg.com',
        'bilibili.com',
        'biligame.com',
      ].any((domain) => uri.host == domain || uri.host.endsWith('.$domain'))) {
    return null;
  }
  return Uri(
    scheme: 'https',
    host: uri.host,
    pathSegments: uri.pathSegments,
  ).toString();
}

class IosLibraryEntry {
  IosLibraryEntry(
    this.title, {
    required this.open,
    this.hold,
    this.remove,
    this.note,
    this.nameColor,
    this.positionColor,
    this.cover,
    this.duration,
    this.badge,
    this.current = false,
    this.downloaded,
    this.parts = const [],
  });
  final String title;
  final String? note, cover, duration, badge;
  final Color? nameColor, positionColor;
  final bool current;
  final bool Function()? downloaded;
  final VoidCallback? open, hold, remove;
  final List<IosLibraryEntry> parts;

  PlayerFields describe() => {
    'title': title,
    'enabled': open != null,
    'current': current,
    if (downloaded != null) 'downloaded': downloaded!(),
    'duration': ?duration,
    'badge': ?badge,
    'note': ?note,
    'nameColor': ?nameColor?.toARGB32(),
    'positionColor': ?positionColor?.toARGB32(),
    'cover': ?iosLibraryCover(cover),
    if (hold != null) 'hold': true,
    if (remove != null) 'remove': true,
    if (parts.isNotEmpty) 'parts': [for (final part in parts) part.describe()],
  };
}

enum IosLibraryKind { video, notes, rank }

class IosLibraryTab {
  const IosLibraryTab(this.title, this.entries, {this.more = false});
  final bool more;
  final String title;
  final List<IosLibraryEntry> entries;
  PlayerFields describe() => {
    'title': title,
    'items': [for (final entry in entries) entry.describe()],
    if (more) 'more': true,
  };
}

class IosDownloadOptions {
  const IosDownloadOptions({required this.describe, required this.configure});
  final PlayerFields Function() describe;
  final void Function(String field, int value) configure;
}

/// Selection always addresses the original tab and item, even when display
/// order has been reversed. A revision prevents late page loads from
/// reinterpreting an old index after an insertion at the head of a playlist.
class IosLibrary {
  IosLibrary(this.view);
  final IosPresentation view;
  int _serial = 0;
  int _revision = 0;
  bool _disposed = false;
  bool _loading = false;
  List<IosLibraryTab>? _tabs;
  Future<List<IosLibraryEntry>> Function(bool previous)? _load;
  bool get shown => _tabs != null;
  IosDownloadOptions? _downloads;
  Future<IosLibraryTab?> Function(int, bool)? _fetch;
  final _pendingTabs = <int>{};
  final _tabVersions = <int, int>{};

  Future<void> _fetchTab(int serial, int index, bool next) async {
    final fetch = _fetch;
    final source = _tabs;
    if (fetch == null ||
        source == null ||
        index < 0 ||
        index >= source.length ||
        (next && !source[index].more) ||
        !_pendingTabs.add(index)) {
      return;
    }
    IosLibraryTab? group;
    try {
      group = await fetch(index, next);
    } catch (_) {
      // Keep the selected tab available for retry.
    }
    if (_disposed || serial != _serial || _tabs == null) return;
    _pendingTabs.remove(index);
    if (group != null) {
      _tabs![index] = group;
      _tabVersions[index] = (_tabVersions[index] ?? 0) + 1;
    }
    view.send('libraryUpdate', {
      'request': serial,
      'section': index,
      'sectionVersion': _tabVersions[index] ?? 0,
      'failed': group == null,
      'tab': (group ?? source[index]).describe(),
    });
  }

  void refreshDownloads(IosDownloadOptions options) {
    if (!identical(options, _downloads) || !shown || _disposed) return;
    view.send('libraryUpdate', {
      'request': _serial,
      'downloads': options.describe(),
    });
  }

  void _changeDownload(
    Map args,
    List<IosLibraryEntry> rows,
    IosDownloadOptions options,
  ) {
    final action = args['action'];
    final index = args['index'];
    if (index is! int || index < 0) return;
    if (action == 'open' || action == 'part') {
      if (index >= rows.length) return;
      final row = rows[index];
      final part = args['part'];
      final target = action == 'open'
          ? row
          : part is int && part >= 0 && part < row.parts.length
          ? row.parts[part]
          : null;
      if (target == null ||
          target.open == null ||
          target.downloaded?.call() == true) {
        return;
      }
      target.open!();
      view.send('libraryUpdate', {
        'request': _serial,
        'index': index,
        'entry': row.describe(),
      });
    } else if (action is String &&
        const ['quality', 'audio', 'captions'].contains(action)) {
      options.configure(action, index);
      refreshDownloads(options);
    }
  }

  Future<void> change(Map args) async {
    final tabs = _tabs;
    final load = _load;
    final direction = args['library'];
    if (direction == 'section' && args['request'] == _serial && !_disposed) {
      final index = args['index'];
      if (index is int &&
          args['sectionVersion'] == (_tabVersions[index] ?? 0)) {
        await _fetchTab(_serial, index, args['next'] == true);
      }
      return;
    }
    if (direction == 'download' &&
        tabs?.length == 1 &&
        args['request'] == _serial &&
        !_disposed) {
      final options = _downloads;
      if (options != null) _changeDownload(args, tabs!.single.entries, options);
      return;
    }
    if (_disposed ||
        _loading ||
        tabs == null ||
        load == null ||
        tabs.length != 1 ||
        args['request'] != _serial ||
        args['revision'] != _revision ||
        (direction != 'next' && direction != 'previous')) {
      return;
    }
    final serial = _serial;
    final previous = direction == 'previous';
    _loading = true;
    final old = tabs.first;
    List<IosLibraryEntry>? next;
    try {
      next = await load(previous);
    } catch (_) {
      // Failure leaves the existing rows and the explicit retry button.
    }
    if (_disposed || serial != _serial || _tabs == null) return;
    _loading = false;
    final changed = next != null && next.length > old.entries.length;
    final result = changed ? IosLibraryTab(old.title, next) : old;
    if (changed) {
      _tabs = [result];
      _revision++;
    }
    view.send('libraryUpdate', {
      'request': serial,
      'revision': _revision,
      'inserted': previous ? result.entries.length - old.entries.length : 0,
      if (changed) 'tab': result.describe(),
    });
  }

  Future<void> show({
    required String title,
    required List<IosLibraryTab> tabs,
    required Color accent,
    required Color foreground,
    required Color background,
    PlayerFields? theme,
    int current = 0,
    bool sortable = true,
    List<IosMenuItem> tools = const [],
    Future<List<IosLibraryEntry>> Function(bool previous)? load,
    bool previous = false,
    IosDownloadOptions? downloads,
    IosLibraryKind kind = IosLibraryKind.video,
    Future<IosLibraryTab?> Function(int, bool)? fetch,
  }) async {
    if (_disposed || tabs.isEmpty || !view.ready) return;
    final serial = ++_serial;
    _loading = false;
    _revision = 0;
    _tabs = List.of(tabs);
    _fetch = fetch;
    _tabVersions.clear();
    _pendingTabs.clear();
    _load = load;
    _downloads = downloads;
    final reply = await view.request<Map>('panel', {
      'request': serial,
      'title': title,
      'library': true,
      'theme': ?theme,
      'kind': kind.name,
      'lazy': fetch != null,
      'downloads': ?downloads?.describe(),
      'tabs': [for (final tab in tabs) tab.describe()],
      'current': current,
      'sortable': sortable,
      'icons': {
        'top': iosGlyph(Icons.vertical_align_top, size: 22),
        'bottom': iosGlyph(Icons.vertical_align_bottom, size: 22),
        'here': iosGlyph(Icons.my_location, size: 22),
        'asc': iosGlyph(MdiIcons.sortNumericAscending, size: 22),
        'desc': iosGlyph(MdiIcons.sortNumericDescending, size: 22),
        'remove': iosGlyph(Icons.delete_outline, size: 20),
      },
      'tools': [for (final item in tools) item.data],
      'load': load != null,
      'previous': load != null && previous,
      'accent': accent.toARGB32(),
      'foreground': foreground.toARGB32(),
      'background': background.toARGB32(),
    });
    if (_disposed || serial != _serial) return;
    final source = _tabs;
    _tabs = null;
    _load = null;
    _downloads = null;
    _fetch = null;
    _pendingTabs.clear();
    if (source == null || reply == null || reply['revision'] != _revision) {
      return;
    }
    final i = reply['index'];
    if (i is! int || i < 0) return;
    if (reply['phase'] == 'tool') {
      if (i < tools.length && tools[i].data['enabled'] != false) {
        tools[i].tap?.call();
      }
      return;
    }
    final group = reply['tab'];
    if (group is! int || group < 0 || group >= source.length) return;
    if (fetch != null &&
        reply['sectionVersion'] != (_tabVersions[group] ?? 0)) {
      return;
    }
    final entries = source[group].entries;
    if (i >= entries.length) return;
    final row = entries[i];
    switch (reply['phase']) {
      case 'open':
        row.open?.call();
      case 'remove':
        row.remove?.call();
      case 'hold':
        row.hold?.call();
      case 'part':
        final part = reply['part'];
        if (part is int && part >= 0 && part < row.parts.length) {
          row.parts[part].open?.call();
        }
    }
  }

  void dispose() {
    _disposed = true;
    ++_serial;
    if (shown) view.send('closePanel');
    _tabs = null;
    _load = null;
    _downloads = null;
    _fetch = null;
    _pendingTabs.clear();
  }
}
