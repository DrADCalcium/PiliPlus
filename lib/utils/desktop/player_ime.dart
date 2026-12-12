import 'dart:ui' show ViewFocusEvent, ViewFocusState;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class DanmakuRouteSettings extends RouteSettings {
  const DanmakuRouteSettings();
}

class PlayerImeObserver extends NavigatorObserver with WidgetsBindingObserver {
  PlayerImeObserver(this.enabled);

  final bool Function() enabled;
  static const _channel = OptionalMethodChannel('piliplus/player_ime');
  bool _listening = false;
  bool _viewFocused = true;
  Route<dynamic>? _route;
  String? _mode = 'restore';
  int _request = 0;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    final settings = topRoute.settings;
    final player = settings.name == '/videoV' || settings.name == '/liveRoom';
    final active = (player || settings is DanmakuRouteSettings) && enabled();
    if (!active) {
      if (!_listening) return;
      _route = null;
      _sync();
      return;
    }
    if (!_listening) {
      _listening = true;
      WidgetsBinding.instance.addObserver(this);
      FocusManager.instance.addListener(_sync);
    }
    _route = topRoute;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_route == topRoute) _sync();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync(force: true);
  }

  @override
  void didChangeViewFocus(ViewFocusEvent event) {
    if (WidgetsBinding.instance.lifecycleState != null) return;
    _viewFocused = event.state == ViewFocusState.focused;
    if (_viewFocused) _sync(force: true);
  }

  void _sync({bool force = false}) {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null ? !_viewFocused : state != AppLifecycleState.resumed) {
      return;
    }
    final route = _route;
    if (route == null) {
      FocusManager.instance.removeListener(_sync);
      WidgetsBinding.instance.removeObserver(this);
      _listening = false;
      _viewFocused = true;
      _setMode('restore');
      return;
    }
    if (!route.isCurrent) return;
    final context = FocusManager.instance.primaryFocus?.context;
    var editing = false;
    if (context != null && context.mounted) {
      context.visitAncestorElements((element) {
        editing =
            element is StatefulElement && element.state is TextInputClient;
        return !editing;
      });
      if (editing && ModalRoute.of(context) != route) return;
    }
    if (route.settings is DanmakuRouteSettings) {
      if (editing) _setMode('chinese', force: force);
    } else {
      _setMode(editing ? 'restore' : 'english', force: force);
    }
  }

  Future<void> _setMode(String mode, {bool force = false}) async {
    if (_mode == mode && !force) return;
    final request = ++_request;
    _mode = mode;
    final applied = await _channel.invokeMethod<bool>(mode);
    if (request == _request && applied != true) _mode = null;
  }
}
