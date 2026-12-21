import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/output/subtitle_clock.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart'
    show EagerGestureRecognizer, PointerDownEvent, OneSequenceGestureRecognizer;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit_video/media_kit_video.dart'
    show SubtitleViewConfiguration;

/// Leave edge drags to the enclosing page and its interactive back gesture.
/// The central surface must win before a parent scrollable consumes the pan.
final class IosPlayerGestureArena extends EagerGestureRecognizer {
  IosPlayerGestureArena(this.bounds);
  final Size Function() bounds;
  @override
  bool isPointerAllowed(PointerDownEvent event) {
    final point = event.localPosition;
    final size = bounds();
    return point.dx >= 25 &&
        point.dy >= 25 &&
        point.dx <= size.width - 25 &&
        point.dy <= size.height - 25 &&
        super.isPointerAllowed(event);
  }
}

typedef PresentationAction = FutureOr<Object?> Function(
  String action,
  Map arguments,
);

/// One channel for each platform view. Persistent state is replayed on a
/// remount. Actions, such as a seek, are never replayed.
final class IosPresentation {
  IosPresentation({
    required this.engine,
    required this.viewport,
    required this.live,
    required this.interactive,
    required this.onAction,
  });

  final int engine;
  final int viewport;
  final bool live;
  final bool interactive;
  final PresentationAction onAction;

  MethodChannel? _channel;
  bool _closed = false;
  int _generation = 0;
  final _state = <String, Map<String, Object>>{};
  SubtitleDocument? _document;
  bool _external = false;
  VoidCallback? onAttach;
  Rect? caption;
  bool get ready => !_closed && _channel != null;

  void attach(int id) {
    if (_closed) return;
    _channel?.setMethodCallHandler(null);
    final generation = ++_generation;
    _channel = MethodChannel('piliplus/player-hud/$id')
      ..setMethodCallHandler((call) async {
        if (_closed || generation != _generation) return null;
        final args = call.arguments;
        if (args is! Map) return null;
        if (call.method == 'captionFrame') {
          caption = args['width'] is num
              ? Rect.fromLTWH(
                  (args['left'] as num).toDouble(),
                  (args['top'] as num).toDouble(),
                  (args['width'] as num).toDouble(),
                  (args['height'] as num).toDouble(),
                )
              : null;
          return null;
        }
        return onAction(call.method, args);
      });
    for (final entry in _state.entries) {
      send(entry.key, entry.value);
    }
    onAttach?.call();
  }

  Future<T?> request<T>(
    String method, [
    Map<String, Object> data = const {},
  ]) async {
    final current = _generation;
    if (_closed || _channel == null) return null;
    try {
      final result = await _channel!.invokeMethod<T>(method, data);
      return _closed || current != _generation ? null : result;
    } on PlatformException {
      // Flutter may already have disposed the native view during a route swap.
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  void send(String name, [Map<String, Object> data = const {}]) {
    if (ready) unawaited(request<Object>(name, data));
  }

  void set(String key, Map<String, Object> value) {
    if (_closed || const DeepCollectionEquality().equals(_state[key], value)) {
      return;
    }
    _state[key] = value;
    send(key, value);
  }

  void subtitles({
    required SubtitleDocument? document,
    required bool external,
    required SubtitleViewConfiguration config,
    required bool drag,
    required Duration delay,
  }) {
    final style = config.style;
    set('subtitle', {
      'visible': config.visible,
      'drag': drag,
      'font': (style.fontSize ?? 16) * (config.textScaleFactor ?? 1.0),
      'weight': (style.fontWeight?.value ?? 400) ~/ 100 - 1,
      'background': style.backgroundColor?.toARGB32() ?? 0,
      'stroke': config.strokeStyle?.foreground?.strokeWidth ?? 0.0,
      'margin': config.padding.left,
      'bottom': config.padding.bottom,
      'delay': delay.inMicroseconds / Duration.microsecondsPerSecond,
    });
    if (_external == external &&
        identical(document, _document) &&
        _state.containsKey('cues')) {
      return;
    }
    _document = document;
    _external = external;
    set('cues', {
      'external': external,
      'cues': [
        if (document != null)
          for (final segment in document.segments)
            [
              segment.start.inMicroseconds,
              segment.end.inMicroseconds,
              segment.text,
            ],
      ],
    });
  }

  Size _size = Size.zero;
  Widget buildView({Size size = Size.zero}) {
    _size = size;
    final view = UiKitView(
      key: ObjectKey(this),
      viewType: 'piliplus/player-hud',
      creationParamsCodec: const StandardMessageCodec(),
      creationParams: {
        'engine': engine,
        'viewport': viewport,
        'live': live,
        'controls': interactive,
      },
      gestureRecognizers: {
        // A pre-play poster handles taps only. Its page keeps vertical scrolling.
        if (interactive && engine != 0)
          Factory<OneSequenceGestureRecognizer>(
            () => IosPlayerGestureArena(() => _size),
          ),
      },
      onPlatformViewCreated: attach,
    );
    return interactive ? view : IgnorePointer(child: view);
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _generation++;
    _channel?.setMethodCallHandler(null);
    _channel = null;
    _state.clear();
    _document = null;
    onAttach = null;
  }
}
