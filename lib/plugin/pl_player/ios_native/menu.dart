import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/ios_native/presentation.dart';
import 'package:flutter/widgets.dart';

typedef PlayerFields = Map<String, Object>;

PlayerFields iosGlyph(IconData icon, {double size = 20}) => {
  'icon': icon.codePoint,
  'family': icon.fontPackage == null
      ? icon.fontFamily ?? 'MaterialIcons'
      : 'packages/${icon.fontPackage}/${icon.fontFamily}',
  'size': size,
};

PlayerFields iosButton(
  String id,
  String label, {
  IconData? icon,
  String? text,
  String? hint,
  double? width,
  double? size,
  double? padding,
  bool selected = false,
  bool enabled = true,
  bool long = false,
  Color? color,
}) => {
  'id': id,
  'label': label,
  'enabled': enabled,
  if (icon != null) ...iosGlyph(icon, size: size ?? 20),
  if (text != null) ...{'text': text, 'size': size ?? 13},
  'width': ?width,
  'hint': ?hint,
  'padding': ?padding,
  'color': ?color?.toARGB32(),
  if (long) 'long': true,
  if (selected) 'selected': true,
};

/// Row actions are deliberately kept on the business side. The native view
/// only receives an index, never a login, a media URL or a token.
final class IosMenuItem {
  IosMenuItem(
    String label, {
    String? note,
    IconData? icon,
    bool detail = false,
    bool selected = false,
    bool enabled = true,
    bool multiline = false,
    this.tap,
    this.hold,
    this.liveNote,
  }) : change = null,
       data = {
         'label': label,
         'note': ?liveNote?.value ?? note,
         'enabled': enabled,
         'selected': selected,
         'detail': detail,
         if (icon != null) ...iosGlyph(icon),
         if (hold != null) 'long': true,
         if (multiline) 'multiline': true,
       };

  IosMenuItem.toggle(
    String label,
    bool active,
    ValueChanged<bool> changed, {
    bool enabled = true,
    String? note,
    IconData? icon,
  }) : data = {
         'label': label,
         'toggle': true,
         'enabled': enabled,
         'value': active,
         'note': ?note,
         if (icon != null) ...iosGlyph(icon),
       },
       liveNote = null,
       tap = null,
       hold = null,
       change = ((value, end) {
         if (value is bool) changed(value);
       });

  IosMenuItem.slider(
    String label,
    num value, {
    required num min,
    required num max,
    required num step,
    required ValueChanged<double> changed,
    num? reset,
    int digits = 1,
    String unit = '',
    double factor = 1,
    bool continuous = true,
  }) : data = {
         'label': label,
         'slider': true,
         'value': value,
         'min': min,
         'max': max,
         'step': step,
         'reset': ?reset,
         'digits': digits,
         'unit': unit,
         'factor': factor,
       },
       liveNote = null,
       tap = null,
       hold = null,
       change = ((value, end) {
         if (value is num && (end || continuous)) changed(value.toDouble());
       });

  final ValueNotifier<String?>? liveNote;
  final PlayerFields data;
  final VoidCallback? tap;
  final VoidCallback? hold;
  final void Function(Object? value, bool ended)? change;
}

final class IosMenu {
  IosMenu(this.view);
  final IosPresentation view;
  final _offsets = <String, double>{};
  int _request = 0;
  final _unlisten = <VoidCallback>[];

  void _stopWatching() {
    for (final stop in _unlisten) {
      stop();
    }
    _unlisten.clear();
  }

  List<IosMenuItem>? _active;
  bool get shown => _active != null;
  bool _closed = false;

  void change(Map args) {
    final current = _active;
    final i = args['index'];
    if (_closed ||
        current == null ||
        args['request'] != _request ||
        i is! int ||
        i < 0 ||
        i >= current.length) {
      return;
    }
    if (current[i].data['enabled'] == false) return;
    current[i].change?.call(args['value'], args['ended'] == true);
  }

  Future<bool> show(
    String title,
    List<IosMenuItem> items, {
    String? anchor,
    required Color accent,
    required Color background,
    required Color foreground,
    String? key,
  }) async {
    if (!view.ready || _closed || items.isEmpty) return false;
    final serial = ++_request;
    _stopWatching();
    _active = items;
    for (final (index, item) in items.indexed) {
      final note = item.liveNote;
      if (note == null) continue;
      void sendNote() {
        if (_closed || serial != _request) return;
        view.send('panelNote', {
          'request': serial,
          'index': index,
          'note': note.value ?? '',
        });
      }

      note.addListener(sendNote);
      _unlisten.add(() => note.removeListener(sendNote));
    }
    final offsetKey = key ?? title;
    final result = await view.request<Map>('panel', {
      'request': serial,
      'title': title,
      'popup': anchor != null,
      'anchor': ?anchor,
      'accent': accent.toARGB32(),
      'background': background.toARGB32(),
      'foreground': foreground.toARGB32(),
      if (anchor == null) 'offset': ?_offsets[offsetKey],
      'rows': [for (final item in items) item.data],
    });
    if (_closed || _request != serial) return false;
    _stopWatching();
    _active = null;
    if (result == null) return false;
    if (result['offset'] case final num offset) {
      _offsets[offsetKey] = offset.toDouble();
    }
    final index = result['index'];
    if (index is! int || index < 0 || index >= items.length) return false;
    final row = items[index];
    if (row.data['enabled'] == false) return false;
    if (result['phase'] == 'hold') {
      row.hold?.call();
    } else {
      row.tap?.call();
    }
    return true;
  }

  void close() {
    _request++;
    if (shown) view.send('closePanel');
    _stopWatching();
    _active = null;
  }

  void dispose() {
    close();
    _closed = true;
    _offsets.clear();
  }
}
