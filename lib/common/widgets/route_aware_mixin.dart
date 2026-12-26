import 'package:flutter/widgets.dart';
import 'package:get/get_core/src/get_main.dart';
import 'package:get/get_navigation/src/extension_navigation.dart';
import 'package:get/get_navigation/src/routes/default_route.dart'
    show GetPageRoute;

final routeObserver = AppRouteObserver();

final class AppRouteObserver extends RouteObserver<GetPageRoute> {
  Future<dynamic>? _exiting;

  /// Available during didPopNext. The page actually exiting can differ from
  /// the page that was pushed, for example after a redirect to an episode.
  Future<dynamic>? get exitingTransition => _exiting;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final previous = _exiting;
    _exiting = route is GetPageRoute ? route.completed : null;
    try {
      super.didPop(route, previousRoute);
    } finally {
      _exiting = previous;
    }
  }
}

mixin RouteAwareMixin<T extends StatefulWidget> on State<T>, RouteAware {
  @override
  void initState() {
    super.initState();
    routeObserver.subscribe(this, Get.routing.route as GetPageRoute);
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    super.dispose();
  }
}
