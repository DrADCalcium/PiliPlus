import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// One id per surface lifetime. A replacement UIView keeps the same id so a
/// full-screen transition preserves zoom without running another decoder.
final class IosViewport {
  static const _channel = MethodChannel('piliplus/viewport');
  static int _next = 0;
  final int id = ++_next;
  Map<String, Object> get arguments => {'viewport': id};
  Map<String, Object>? _options;
  bool _ready = false;
  bool adjusted = false;

  void attach() {
    _ready = true;
    if (_options case final options?) unawaited(_send('configure', options));
  }

  void configure({
    required String fit,
    required int angle,
    required bool flipX,
    required bool flipY,
    required bool shrink,
    Alignment alignment = Alignment.center,
  }) {
    final next = <String, Object>{
      'fit': fit,
      'angle': angle,
      'flipX': flipX,
      'flipY': flipY,
      'shrink': shrink,
      'x': alignment.x,
      'y': alignment.y,
    };
    if (mapEquals(next, _options)) return;
    _options = next;
    if (_ready) unawaited(_send('configure', next));
  }

  Future<bool> _send(String method, Map<String, Object> args) async {
    try {
      return await _channel.invokeMethod<bool>(method, {
            ...arguments,
            ...args,
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> pinch(double factor, Offset from, Offset to) async =>
      adjusted = await _send('pinch', {
        'factor': factor,
        'px': from.dx,
        'py': from.dy,
        'x': to.dx,
        'y': to.dy,
      });

  void reset() {
    adjusted = false;
    unawaited(_send('reset', const {}));
  }
}
