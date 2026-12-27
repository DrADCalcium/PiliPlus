import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/ios_native/presentation.dart';
import 'package:flutter/material.dart';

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

/// A visible chip can be handled only once. Replacing any set of chips
/// invalidates all touches that began against the earlier set.
class IosInlineActions {
  int _revision = 0;
  final _entries = <int, ({VoidCallback tap, VoidCallback? dismiss})>{};
  int begin() {
    _entries.clear();
    return ++_revision;
  }

  PlayerFields add(String text, VoidCallback tap, {VoidCallback? dismiss}) {
    final id = _entries.length;
    _entries[id] = (tap: tap, dismiss: dismiss);
    return {'label': text, 'index': id, 'dismiss': dismiss != null};
  }

  void handle(Map data) {
    final id = data['index'];
    if (data['revision'] != _revision || id is! int) return;
    final action = _entries[id];
    if (action == null) return;
    if (data['dismiss'] == true) {
      if (action.dismiss == null) return;
      _entries.remove(id);
      action.dismiss!();
    } else {
      _entries.remove(id);
      action.tap();
    }
  }
}

/// Row actions are deliberately kept on the business side. The native view
/// only receives an index, never a login, a media URL or a token.
enum IosMenuPlacement { header, footer, sliderAction, titleInfo, countdown }

enum IosMenuLayout {
  standard,
  settings,
  sliders,
  choices,
  schedule,
  tracks,
  radio,
  diagnostics,
  gain,
}

List<IosMenuItem> iosLiveMenu({
  required double gain,
  required VoidCallback routes,
  required VoidCallback diagnostics,
  required VoidCallback volume,
}) => [
  IosMenuItem('切换路线', icon: Icons.alt_route, tap: routes),
  IosMenuItem('播放信息', icon: Icons.info_outline, tap: diagnostics),
  IosMenuItem(
    '播放器音量: ${gain.toStringAsFixed(0)}%',
    icon: Icons.volume_up,
    tap: volume,
  ),
];

final class IosMenuItem {
  IosMenuItem(
    String label, {
    String? note,
    String? trailing,
    bool allowReselect = false,
    bool keepOpen = false,
    bool selectable = false,
    IconData? icon,
    bool detail = false,
    bool selected = false,
    bool enabled = true,
    bool multiline = false,
    this.tap,
    this.hold,
    this.liveNote,
    this.buttons = const [],
    Color? dot,
    IosMenuPlacement? placement,
  }) : change = null,
       data = {
         if (buttons.isNotEmpty)
           'buttons': [for (final action in buttons) action.data],
         if (buttons.isNotEmpty) 'tappable': tap != null,
         if (dot != null) 'dot': dot.toARGB32(),
         if (placement != null) 'placement': placement.name,
         'label': label,
         'note': ?liveNote?.value ?? note,
         'trailing': ?trailing,
         if (allowReselect) 'allowReselect': true,
         if (keepOpen) 'keepOpen': true,
         if (selectable) 'selectable': true,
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
    bool checkbox = false,
    String? chipGroup,
    String? note,
    IconData? icon,
  }) : data = {
         'label': label,
         'toggle': true,
         'chipGroup': ?chipGroup,
         if (checkbox) ...{
           'check': iosGlyph(Icons.check_box_outlined, size: 22),
           'empty': iosGlyph(
             enabled
                 ? Icons.check_box_outline_blank
                 : Icons.indeterminate_check_box_outlined,
             size: 22,
           ),
         },
         'enabled': enabled,
         'value': active,
         'note': ?note,
         if (icon != null) ...iosGlyph(icon),
       },
       buttons = const [],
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
    String suffix = '',
    String? indicatorUnit,
    bool discrete = true,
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
         if (suffix.isNotEmpty) 'suffix': suffix,
         'indicatorUnit': ?indicatorUnit,
         if (!discrete) 'discrete': false,
       },
       buttons = const [],
       liveNote = null,
       tap = null,
       hold = null,
       change = ((value, end) {
         if (value is num && (end || continuous)) changed(value.toDouble());
       });

  final List<IosMenuItem> buttons;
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
  IosMenuLayout _layout = .standard;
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
    if (_layout == .gain || current[i].data['enabled'] == false) return;
    if (args['phase'] == 'invoke') {
      if (current[i].data['keepOpen'] == true) current[i].tap?.call();
      return;
    }
    current[i].change?.call(args['value'], args['ended'] == true);
  }

  Future<bool> show(
    String title,
    List<IosMenuItem> items, {
    String? anchor,
    required Color accent,
    required Color background,
    required Color foreground,
    IosMenuLayout layout = IosMenuLayout.standard,
    PlayerFields? theme,
    String? key,
  }) async {
    if (!view.ready || _closed || items.isEmpty) return false;
    final serial = ++_request;
    _stopWatching();
    _active = items;
    _layout = layout;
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
      'layout': layout.name,
      'theme': ?theme,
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
    if (layout == IosMenuLayout.gain) {
      final value = result['value'];
      if (result['phase'] != 'confirm' ||
          row.data['slider'] != true ||
          value is! num ||
          !value.isFinite ||
          value < (row.data['min'] as num) ||
          value > (row.data['max'] as num)) {
        return false;
      }
      row.change?.call(value, true);
    } else if (result['phase'] == 'button') {
      final id = result['button'];
      if (id is! int || id < 0 || id >= row.buttons.length) return false;
      final button = row.buttons[id];
      if (button.data['enabled'] == false) return false;
      button.tap?.call();
    } else if (result['phase'] == 'hold') {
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
