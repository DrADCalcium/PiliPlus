import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/dynamics/up.dart';

enum _Phase { portal, uplist, followings, completed }

/// One instance owns one refresh snapshot. Only the initial batch is sorted.
class UpPager {
  UpPager({
    required this.showAll,
    required this.portal,
    required this.uplist,
    required this.followings,
    this.prefetchBudget = const Duration(milliseconds: 800),
  });

  final bool showAll;
  final Future<LoadingState<FollowUpModel>> Function() portal;
  final Future<LoadingState<FollowUpModel>> Function(String) uplist;
  final Future<LoadingState<FollowUpModel>> Function(int) followings;
  final Duration prefetchBudget;

  final _items = <int, UpItem>{};
  final _readMids = <int>{};
  final _seenCursors = <String>{};
  LiveUsers? _liveUsers;
  String? _offset;
  int _followingsPage = 1;
  _Phase _phase = _Phase.portal;
  bool _disposed = false;
  Completer<void>? _stop;

  bool get isEnd => _phase == _Phase.completed;

  Future<LoadingState<FollowUpModel>> refresh() async {
    if (_disposed) return const Error(null);
    final first = await _request(portal);
    if (_disposed || !first.isSuccess) return first;
    _liveUsers = first.data.liveUsers;
    _applyDynamicPage(first.data);

    // Only extra pages spend the budget. A failed prefetch leaves its cursor
    // available to the next scroll, and cannot discard a successful portal.
    final watch = Stopwatch()..start();
    for (var i = 0; i < 2 && _phase == _Phase.uplist && !_disposed; i++) {
      final remaining = prefetchBudget - watch.elapsed;
      if (remaining <= Duration.zero) break;
      final next = await _request(() => uplist(_offset!), timeout: remaining);
      if (_disposed || !next.isSuccess) break;
      _applyDynamicPage(next.data);
    }

    final sorted = [
      ..._items.values.where((item) => item.hasUpdate == true),
      ..._items.values.where((item) => item.hasUpdate != true),
    ];
    _items
      ..clear()
      ..addEntries(sorted.map((item) => MapEntry(item.mid, item)));
    return _snapshot();
  }

  Future<LoadingState<FollowUpModel>> loadMore() async {
    if (_disposed) return const Error(null);
    if (_phase == _Phase.portal) return refresh();
    final initialLength = _items.length;
    // Entire followings pages can overlap portal/uplist. Skip a bounded
    // number per gesture without treating duplicates as the end of the list.
    for (var i = 0; i < 3 && !isEnd && !_disposed; i++) {
      final dynamicPage = _phase == _Phase.uplist;
      final result = await _request(
        () => dynamicPage ? uplist(_offset!) : followings(_followingsPage),
      );
      if (_disposed || !result.isSuccess) {
        return i == 0 ? result : _snapshot();
      }
      if (dynamicPage) {
        _applyDynamicPage(result.data);
      } else {
        final list = result.data.upList;
        if (list == null || list.isEmpty) {
          _phase = _Phase.completed;
        } else {
          _merge(list);
          _followingsPage++;
        }
      }
      if (_items.length > initialLength) break;
    }
    return _snapshot();
  }

  void _applyDynamicPage(FollowUpModel page) {
    _merge(page.upList);
    final next = page.offset;
    if (page.hasMore != false &&
        next != null &&
        next.isNotEmpty &&
        _seenCursors.add(next)) {
      _phase = _Phase.uplist;
      _offset = next;
    } else {
      _offset = null;
      _phase = showAll ? _Phase.followings : _Phase.completed;
    }
  }

  void _merge(List<UpItem>? list) {
    if (list == null) return;
    for (final item in list) {
      if (item.mid <= 0) continue;
      final existing = _items.putIfAbsent(item.mid, () => UpItem(mid: item.mid))
        ..face ??= item.face
        ..uname ??= item.uname;
      if (_readMids.contains(item.mid)) {
        existing.hasUpdate = false;
      } else if (item.hasUpdate == true || existing.hasUpdate == null) {
        existing.hasUpdate = item.hasUpdate;
      }
    }
  }

  void markRead(int mid) {
    _readMids.add(mid);
    _items[mid]?.hasUpdate = false;
  }

  Success<FollowUpModel> _snapshot() => Success(
    FollowUpModel.fromUpList(null)
      ..liveUsers = _liveUsers
      ..upList = _items.values.toList()
      ..hasMore = !isEnd
      ..offset = _offset,
  );

  // Stop waiting locally without cancelling Dio GETs through the shared
  // error interceptor. A superseded request never advances this snapshot.
  void stopLoading() {
    _stop?.complete();
    _stop = null;
  }

  void dispose() {
    _disposed = true;
    stopLoading();
  }

  Future<LoadingState<FollowUpModel>> _request(
    Future<LoadingState<FollowUpModel>> Function() fetch, {
    Duration? timeout,
  }) async {
    final stop = _stop = Completer<void>();
    try {
      final request = fetch();
      return await Future.any<LoadingState<FollowUpModel>>([
        timeout == null ? request : request.timeout(timeout),
        stop.future.then((_) => const Error(null)),
      ]);
    } catch (e) {
      return Error(e.toString());
    } finally {
      if (identical(_stop, stop)) _stop = null;
    }
  }
}
