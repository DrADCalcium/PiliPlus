import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/common/common_controller.dart';
import 'package:PiliPlus/pages/dynamics/controller.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:flutter/widgets.dart' show ScrollController;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

typedef DynamicsFeedFetch = Future<LoadingState<DynamicsDataModel>> Function({
  int? hostMid,
  String? offset,
  Set<int>? tempBannedList,
  required DynamicsTabType type,
});

class DynamicsTabController extends GetxController
    with ScrollOrRefreshMixin, AccountMixin, RefreshImplMixin {
  DynamicsTabController({
    required this.dynamicsType,
    this.fetch = DynamicsHttp.followDynamic,
  });
  final DynamicsTabType dynamicsType;
  final DynamicsFeedFetch fetch;

  @override
  final scrollController = ScrollController();
  final loadingState = LoadingState<List<DynamicItemModel>?>.loading().obs;
  bool isEnd = false;
  bool get isLoading => _refreshFuture != null || _moreFuture != null;
  String? offset;

  late final mainController = Get.find<MainController>();
  final dynamicsController = Get.find<DynamicsController>();

  @override
  void onInit() {
    super.onInit();
    onRefresh();
  }

  int _generation = 0;
  (int, int, int)? _target;
  Future<void>? _refreshFuture;
  Future<void>? _moreFuture;
  final _seenOffsets = <String>{};
  final needsContinuation = false.obs;

  (int, int, int) get _currentTarget => (
    dynamicsController.accountMid,
    dynamicsType == .up ? dynamicsController.hostMid : 0,
    dynamicsType == .up ? dynamicsController.selectionVersion : 0,
  );

  bool _valid(int generation, (int, int, int) target) =>
      !isClosed && generation == _generation && target == _currentTarget;

  @override
  Future<void> onRefresh() {
    final target = _currentTarget;
    if (_refreshFuture != null && _target == target) {
      return _refreshFuture!;
    }
    final generation = ++_generation;
    _moreFuture = null;
    if (_target != target) {
      _target = target;
      offset = null;
      isEnd = false;
      _seenOffsets.clear();
      needsContinuation.value = false;
      loadingState.value = LoadingState<List<DynamicItemModel>?>.loading();
    }
    return _refreshFuture = _load(generation, target, true).whenComplete(() {
      if (generation == _generation) _refreshFuture = null;
    });
  }

  Future<void> onLoadMore() {
    final target = _currentTarget;
    if (_target != target) return onRefresh();
    if (_refreshFuture != null) return _refreshFuture!;
    if (_moreFuture != null) return _moreFuture!;
    if (isEnd || offset == null || offset!.isEmpty) return Future.value();
    final generation = _generation;
    return _moreFuture = _load(generation, target, false).whenComplete(() {
      if (generation == _generation) _moreFuture = null;
    });
  }

  void _handleFailure(Error error, bool refresh) {
    if (!loadingState.value.isSuccess) {
      loadingState.value = error;
    } else if (!refresh) {
      needsContinuation.value = true;
    }
  }

  Future<void> _load(
    int generation,
    (int, int, int) target,
    bool refresh,
  ) async {
    final (accountMid, requestedMid, selectionVersion) = target;
    if (dynamicsType == .up && requestedMid <= 0) {
      if (_valid(generation, target)) {
        offset = null;
        isEnd = true;
        loadingState.value = const Success([]);
      }
      return;
    }
    var requestOffset = refresh ? null : offset;
    final cursors = <String>{};
    var skipped = 0;
    try {
      while (true) {
        final result = await fetch(
          offset: requestOffset,
          type: dynamicsType,
          hostMid: requestedMid,
          tempBannedList: Set.of(dynamicsController.tempBannedList),
        );
        if (!_valid(generation, target)) return;
        if (result is Error) {
          _handleFailure(result, refresh);
          return;
        }
        final data = result.data;
        final next = data.offset;
        final canContinue =
            data.hasMore == true &&
            next != null &&
            next.isNotEmpty &&
            (refresh || !_seenOffsets.contains(next)) &&
            cursors.add(next);
        if (data.loadNext == true && canContinue && ++skipped < 3) {
          requestOffset = data.offset;
          continue;
        }
        offset = next;
        if (refresh) _seenOffsets.clear();
        _seenOffsets.addAll(cursors);
        isEnd = !canContinue;
        final items = data.items ?? <DynamicItemModel>[];
        needsContinuation.value = !isEnd && items.isEmpty;
        final firstVisiblePage =
            refresh || loadingState.value.dataOrNull?.isEmpty == true;
        if (refresh) {
          loadingState.value = Success(items);
          if (dynamicsType == .all) mainController.setDynCount();
        } else if (loadingState.value case Success(:final response?)
            when items.isNotEmpty) {
          response.addAll(items);
          loadingState.refresh();
        } else if (items.isEmpty) {
          loadingState.refresh();
        }
        if (firstVisiblePage &&
            dynamicsType == .up &&
            items.any((item) => item.visible != false)) {
          dynamicsController.confirmUpRead(
            requestedMid,
            accountMid,
            selectionVersion,
          );
        }
        return;
      }
    } catch (error) {
      if (_valid(generation, target)) {
        _handleFailure(Error(error.toString()), refresh);
      }
    }
  }

  Future<void> onRemove(int index, dynamic dynamicId) async {
    final res = await MsgHttp.removeDynamic(dynIdStr: dynamicId);
    if (res.isSuccess) {
      loadingState
        ..value.data!.removeAt(index)
        ..refresh();
      SmartDialog.showToast('删除成功');
    } else {
      res.toast();
    }
  }

  Future<void> onReload() {
    scrollController.jumpToTop();
    return onRefresh();
  }

  void onBlock(int index) {
    if (dynamicsType != .up) {
      loadingState
        ..value.data!.removeAt(index)
        ..refresh();
    }
  }

  void onUnfold(DynamicItemModel item, int index) {
    try {
      final list = loadingState.value.data!;
      final ids = item.modules.moduleFold!.ids!;
      final flag = index + ids.length + 1;
      for (int i = index + 1; i < flag; i++) {
        list[i].visible = true;
      }
      item.modules.moduleFold = null;
      loadingState.refresh();
    } catch (_) {}
  }

  @override
  void onChangeAccount(bool isLogin) {
    ++_generation;
    _target = null;
    _refreshFuture = null;
    _moreFuture = null;
    offset = null;
    isEnd = false;
    _seenOffsets.clear();
    needsContinuation.value = false;
    if (dynamicsType == .up) {
      isEnd = true;
      loadingState.value = const Success([]);
      return;
    }
    loadingState.value = LoadingState<List<DynamicItemModel>?>.loading();
    onReload();
  }

  @override
  void onClose() {
    ++_generation;
    scrollController.dispose();
    super.onClose();
  }
}
