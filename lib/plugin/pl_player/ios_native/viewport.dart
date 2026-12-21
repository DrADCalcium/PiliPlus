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
  Map<String, Object> get arguments => {
    'viewport': id,
    'startup': ?_startup,
  };
  Map<String, Object>? _startup;
  Map<String, Object>? _options;
  bool _ready = false;
  bool adjusted = false;

  void attach() {
    _ready = true;
    if (_options case final options?) unawaited(_send('configure', options));
    if (_startup case final startup?) unawaited(_send('startup', startup));
  }

  /// Applied before the underlying video view is first visible. A new view
  /// inherits the current state even when Dart hides the mask during creation.
  void startup({
    required bool visible,
    bool edr = false,
    bool probe = false,
    int? seconds,
    double font = 12,
  }) {
    if (!visible && _startup == null) return;
    final next = <String, Object>{
      'visible': visible,
      if (visible) ...{
        'edr': edr,
        'probe': probe,
        'seconds': ?seconds,
        'font': font,
      },
    };
    if (mapEquals(_startup, next)) return;
    _startup = next;
    if (_ready) unawaited(_send('startup', next));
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
            'viewport': id,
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
