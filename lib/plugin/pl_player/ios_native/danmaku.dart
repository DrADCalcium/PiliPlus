import 'dart:async';
import 'dart:collection';

import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/presentation.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/widgets.dart';

typedef DmContent = DanmakuContentItem<DanmakuExtra>;
typedef DmItem = DanmakuItem<DanmakuExtra>;

class IosDanmakuScope extends InheritedWidget {
  const IosDanmakuScope({
    required this.adapter,
    required super.child,
    super.key,
  });
  final IosDanmaku adapter;

  static IosDanmaku? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<IosDanmakuScope>()?.adapter;

  @override
  bool updateShouldNotify(IosDanmakuScope oldWidget) =>
      adapter != oldWidget.adapter;
}

/// Adapter for existing settings, sent comments, account actions and live chat.
/// It never constructs a Canvas, TextPainter, animation or Flutter texture.
final class IosDanmaku {
  IosDanmaku(this.view, this.rate, this.position);

  static final _bound = Expando<IosDanmaku>();
  static IosDanmaku? of(DanmakuController<DanmakuExtra> controller) =>
      _bound[controller];

  final IosPresentation view;
  final double Function() rate;
  final int Function() position;

  int _epoch = 0;
  int _next = 0;
  int _tracks = 0;
  int? _lastSeek;
  int? _lastScan;
  bool _running = false;
  bool _shown = true;
  bool _closed = false;
  double _opacity = 1;
  DanmakuOption _option = const DanmakuOption();
  Map<String, Object>? _style;
  final _sent = HashMap<Object, int>.identity();
  final _items = <int, ({int at, DmContent data})>{};
  final _immediate = <Map<String, Object>>[];
  Timer? _flush;
  VoidCallback? refresh;
  int input = 0;
  int filtered = 0;
  int submitted = 0;

  late final controller = DanmakuController<DanmakuExtra>(
    addDanmaku: add,
    updateOption: updateOption,
    pause: () => running(false),
    resume: () => running(true),
    clear: clear,
    getOption: () => _option,
    isRunning: () => _running,
    findDanmaku: (_) => const [],
    findSingleDanmaku: (_) => null,
    getTrackCount: () => _tracks,
    scrollDanmaku: [[]],
    staticDanmaku: [],
    specialDanmaku: [],
  );

  void attach() {
    _bound[controller] = this;
    clear();
    _publishStyle();
    view.set('running', {'running': _running && _shown});
    refresh?.call();
  }

  void running(bool value) {
    _running = value;
    view.set('running', {'running': _running && _shown});
  }

  void show({required bool enabled, required double opacity}) {
    if (enabled == _shown && opacity == _opacity) return;
    if (enabled != _shown) {
      _shown = enabled;
      clear();
      running(_running);
      if (enabled) scheduleMicrotask(() => refresh?.call());
    }
    _opacity = opacity;
    _publishStyle();
  }

  void updateOption(DanmakuOption value) {
    _option = value;
    _publishStyle();
  }

  static Map<String, Object> encodeStyle(
    DanmakuOption o,
    double playbackRate,
    double opacity,
  ) => {
    'font': o.fontSize,
    'weight': o.fontWeight,
    'stroke': o.strokeWidth,
    'area': o.area,
    'line': o.lineHeight, 'safe': o.safeArea, 'opacity': opacity,
    // Flutter durations are already divided by the current playback speed.
    // The native plane runs in media seconds, so undo that division here.
    'duration': o.duration * playbackRate,
    'still': o.staticDuration * playbackRate,
    'fixed': o.scrollFixedVelocity,
    'massive': o.massiveMode,
    'fallback': o.static2Scroll,
    'hide': [
      for (final type in DanmakuItemType.values)
        if (o.hideWhat(type)) type.name,
    ],
  };

  void _publishStyle() {
    if (_closed) return;
    final value = encodeStyle(
      _option,
      view.live ? 1 : rate(),
      _shown ? _opacity : 0,
    );
    if (_style case final old?
        when (old['hide'] as List).join() == (value['hide'] as List).join()) {
      value['hide'] = old['hide']!;
    }
    _style = value;
    view.set('style', value);
  }

  static Map<String, Object> encode(DmContent content, int id, int at) {
    final special = content is SpecialDanmakuContentItem<DanmakuExtra>
        ? content
        : null;
    final tween = special?.alphaTween;
    return {
      'id': id,
      'text': content.text,
      'at': at,
      'type': content.type.name,
      'color':
          (tween == null ? content.color : content.color.withValues(alpha: 1))
              .toARGB32(),
      'own': content.selfSend,
      'vip': content.isColorful,
      'count': ?content.count,
      if (special != null)
        'motion': {
          'duration': special.duration,
          'font': special.fontSize,
          'stroke': special.hasStroke,
          'alpha': ?tween?.begin,
          'endAlpha': ?tween?.end,
          'delay': special.translationStartDelay,
          'move': special.translationDuration,
          'x': special.translateXTween.begin,
          'y': special.translateYTween.begin,
          'endX': special.translateXTween.end,
          'endY': special.translateYTween.end,
          'angle': special.rotateZ,
          'matrix': ?special.matrix?.storage.toList(),
          'ease': special.easingType == Curves.easeInCubic,
        },
    };
  }

  void clear() {
    _flush?.cancel();
    _flush = null;
    _immediate.clear();
    _sent.clear();
    _items.clear();
    _lastScan = null;
    _clearLists();
    if (!_closed) view.set('clear', {'epoch': ++_epoch});
  }

  void _clearLists() {
    controller.scrollDanmaku.first.clear();
    controller.staticDanmaku.clear();
    controller.specialDanmaku.clear();
  }

  void _purge(int now) {
    final keep = (_option.duration + _option.staticDuration) * rate() * 1000;
    final threshold = now - keep.clamp(30000, 600000);
    _sent.removeWhere((_, t) => t < threshold);
    _items.removeWhere((_, entry) => entry.at < threshold);
  }

  /// Walk each 100 ms bucket in the lookahead even when position updates
  /// are farther apart than that. A completed segment can invalidate a
  /// previously empty bucket without duplicating any already sent item.
  void window<T extends Object>({
    required int now,
    required int seek,
    required List<T>? Function(int) bucket,
    required DmContent? Function(T) content,
    bool force = false,
  }) {
    if (_closed || !_shown || !view.ready) return;
    if (seek != _lastSeek || (_lastScan != null && now + 500 < _lastScan!)) {
      _lastSeek = seek;
      clear();
    }
    if (!force && _lastScan != null && now ~/ 1000 == _lastScan! ~/ 1000) {
      return;
    }
    _lastScan = now;
    _purge(now);
    final batch = <Map<String, Object>>[];
    for (int time = now ~/ 100 * 100; time <= now + 5000; time += 100) {
      final elements = bucket(time);
      if (elements == null) continue;
      for (final value in elements) {
        if (_sent.containsKey(value)) continue;
        _sent[value] = time;
        input++;
        final item = content(value);
        if (item == null) {
          filtered++;
          continue;
        }
        final id = ++_next;
        _items[id] = (at: time, data: item);
        batch.add(encode(item, id, time));
        if (batch.length == 256) {
          _submit(batch);
          batch.clear();
        }
      }
    }
    _submit(batch);
  }

  void _submit(List<Map<String, Object>> batch, {bool immediate = false}) {
    if (batch.isEmpty || !view.ready || _closed) return;
    submitted += batch.length;
    view.send('messages', {
      'epoch': _epoch,
      'batch': batch.toList(growable: false),
      'immediate': immediate,
    });
  }

  bool add(DmContent item) {
    if (_closed || !_shown || !view.ready || (view.live && !_running)) {
      return false;
    }
    final id = ++_next;
    final now = position();
    if (id % 64 == 0) _purge(now);
    _items[id] = (at: now, data: item);
    input++;
    _immediate.add(encode(item, id, now));
    _flush ??= Timer(const Duration(milliseconds: 16), () {
      _flush = null;
      _submit(_immediate, immediate: true);
      _immediate.clear();
    });
    return true;
  }

  DmContent? message(int id) => _items[id]?.data;

  Future<(double, DmItem)?> hit(Offset point) async {
    final epoch = _epoch;
    final hit = await view.request<Map>('hit', {'x': point.dx, 'y': point.dy});
    if (_closed || epoch != _epoch || hit == null) return null;
    final entry = _items[hit['id']];
    if (entry == null || entry.data.extra == null) {
      resumeMessage();
      return null;
    }
    return (
      (hit['y'] as num).toDouble(),
      DmItem(
        content: entry.data,
        height: (hit['h'] as num).toDouble(),
        width: (hit['w'] as num).toDouble(),
        xPosition: (hit['x'] as num).toDouble(),
      ),
    );
  }

  void resumeMessage() => view.send('resumeMessage');

  /// The pool menu reads a snapshot on demand instead of receiving per-frame
  /// geometry or a second unbounded copy of the live stream.
  Future<List<DmContent>> snapshot() async {
    final epoch = _epoch;
    final stats = await view.request<Map>('stats');
    if (_closed || epoch != _epoch || stats == null) return const [];
    _tracks = stats['lanes'] as int? ?? 0;
    _clearLists();
    final result = <DmContent>[];
    for (final id in stats['ids'] as List? ?? const []) {
      final data = _items[id]?.data;
      if (data?.extra == null) continue;
      final item = DmItem(content: data!, height: 0, width: 0);
      result.add(data);
      switch (data.type) {
        case DanmakuItemType.special:
          controller.specialDanmaku.add(item);
        case DanmakuItemType.scroll:
          controller.scrollDanmaku.first.add(item);
        case DanmakuItemType.top:
        case DanmakuItemType.bottom:
          controller.staticDanmaku.add(item);
      }
    }
    return result;
  }

  void dispose() {
    _bound[controller] = null;
    _closed = true;
    refresh = null;
    clear();
  }
}
