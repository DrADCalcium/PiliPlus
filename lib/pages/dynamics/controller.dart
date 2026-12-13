import 'dart:async';

import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/dynamics/up.dart';
import 'package:PiliPlus/pages/common/common_controller.dart';
import 'package:PiliPlus/pages/dynamics/up_pager.dart';
import 'package:PiliPlus/pages/dynamics_tab/controller.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' show TabController;

class DynamicsController extends GetxController
    with ScrollOrRefreshMixin, GetSingleTickerProviderStateMixin, AccountMixin {
  late final TabController tabController;
  @override
  final scrollController = ScrollController();
  @override
  late final AccountService accountService = Get.find<AccountService>();
  final loadingState = LoadingState<FollowUpModel>.loading().obs;
  final Set<int> tempBannedList = <int>{};
  late final upPanelPosition = Pref.upPanelPosition;
  late bool showLiveUp = Pref.expandDynLivePanel;
  late final _showAllUp = Pref.dynamicsShowAllFollowedUp;

  int hostMid = -1;
  int currentMid = -1;
  int _selectionVersion = 0;
  int get selectionVersion => _selectionVersion;
  int get accountMid => Accounts.main.mid;

  UpPager? _pager;
  UpPager? _pendingPager;
  Future<void>? _refresh;
  Future<void>? _more;
  DateTime? _lastSuccess;
  int _generation = 0;

  DynamicsTabController? _tab(DynamicsTabType type) =>
      Get.isRegistered<DynamicsTabController>(tag: type.name)
      ? Get.find<DynamicsTabController>(tag: type.name)
      : null;

  DynamicsTabController? get controller =>
      _tab(DynamicsTabType.values[tabController.index]);

  @override
  void onInit() {
    super.onInit();
    tabController = TabController(
      vsync: this,
      length: DynamicsTabType.values.length,
      initialIndex: Pref.defaultDynamicTypeIndex,
    )..addListener(_syncSelection);
    refreshUpPanel();
  }

  void _syncSelection() {
    final mid = tabController.index == DynamicsTabType.up.index ? hostMid : -1;
    if (currentMid == mid) return;
    currentMid = mid;
    loadingState.refresh();
  }

  void onSelectUp(int mid) {
    if (mid == -1) {
      final alreadyAll = tabController.index == DynamicsTabType.all.index;
      tabController.index = DynamicsTabType.all.index;
      if (alreadyAll) {
        controller?.scrollController.jumpToTop();
        onRefresh();
      }
      return;
    }
    if (mid <= 0) return;
    // A lazy UP tab starts its own first request in onInit.
    final up = _tab(DynamicsTabType.up);
    if (hostMid != mid) {
      hostMid = mid;
      _selectionVersion++;
    }
    tabController.index = DynamicsTabType.up.index;
    _syncSelection();
    up?.onReload();
  }

  void confirmUpRead(int mid, int accountMid, int version) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isClosed ||
          version != _selectionVersion ||
          accountMid != this.accountMid ||
          mid != currentMid ||
          tabController.index != DynamicsTabType.up.index ||
          !isUpPageVisible) {
        return;
      }
      _pager?.markRead(mid);
      _pendingPager?.markRead(mid);
      loadingState.refresh();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool get isUpPageVisible {
    final main = Get.find<MainController>();
    final context = controller?.refreshKey.currentContext;
    return main.navigationBars[main.selectedIndex.value] == .dynamics &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        context != null &&
        ModalRoute.of(context)?.isCurrent == true;
  }

  UpPager createPager(int mid) => UpPager(
    showAll: _showAllUp,
    portal: DynamicsHttp.followUp,
    uplist: DynamicsHttp.dynUpList,
    followings: (page) => DynamicsHttp.followings(
      vmid: mid,
      pn: page,
      orderType: 'attention',
      ps: 50,
    ),
  );

  void refreshIfStale({required bool hasUnread}) {
    final last = _lastSuccess;
    if (hasUnread ||
        last == null ||
        DateTime.now().difference(last) >= const Duration(minutes: 5)) {
      refreshUpPanel();
    }
  }

  Future<void> refreshUpPanel() => _refresh ??= _loadPanel(true);

  Future<void> onLoadMore() {
    if (_refresh != null || _pager?.isEnd != false) return Future.value();
    return _more ??= _loadPanel(false);
  }

  Future<void> _loadPanel(bool refresh) async {
    final account = accountMid;
    final generation = refresh ? ++_generation : _generation;
    final pager = refresh ? createPager(account) : _pager!;
    if (refresh) {
      _pager?.stopLoading();
      _pendingPager = pager;
      _more = null;
    }
    bool valid() =>
        !isClosed && generation == _generation && account == accountMid;
    try {
      final result = await (refresh ? pager.refresh() : pager.loadMore());
      if (!valid()) return;
      if (result.isSuccess) {
        if (refresh) {
          _pager?.dispose();
          _pager = pager;
          _lastSuccess = DateTime.now();
        }
        loadingState.value = result;
      } else if (_pager == null) {
        loadingState.value = result;
      }
    } catch (e) {
      if (valid() && _pager == null) loadingState.value = Error(e.toString());
    } finally {
      if (refresh && pager != _pager) pager.dispose();
      if (generation == _generation) {
        if (refresh) {
          _pendingPager = null;
          _refresh = null;
        } else {
          _more = null;
        }
      }
    }
  }

  Future<void> refreshDynamics(DynamicsTabController? tab) async {
    await Future.wait([refreshUpPanel(), if (tab != null) tab.onRefresh()]);
  }

  @override
  Future<void> onRefresh() => refreshDynamics(controller);

  @override
  Future<void> showRefresh() =>
      controller?.refreshKey.currentState?.show() ?? onRefresh();

  @override
  void animateToTop() {
    controller?.animateToTop();
    scrollController.animToTop();
  }

  @override
  void toTopOrRefresh() {
    final ctr = controller;
    if (ctr?.scrollController.hasClients == true) {
      if (ctr!.scrollController.position.pixels == 0) {
        if (scrollController.hasClients &&
            scrollController.position.pixels != 0) {
          scrollController.animToTop();
        }
        EasyThrottle.throttle(
          'topOrRefresh',
          const Duration(milliseconds: 500),
          showRefresh,
        );
      } else {
        animateToTop();
      }
    } else {
      super.toTopOrRefresh();
    }
  }

  void _resetPanel() {
    _generation++;
    _selectionVersion++;
    _pendingPager?.dispose();
    _pager?.dispose();
    _pendingPager = _pager = null;
    _refresh = _more = null;
    _lastSuccess = null;
  }

  @override
  void onChangeAccount(bool isLogin) {
    _resetPanel();
    hostMid = currentMid = -1;
    tempBannedList.clear();
    if (tabController.index == DynamicsTabType.up.index) {
      tabController.index = DynamicsTabType.all.index;
    }
    loadingState.value = LoadingState.loading();
    refreshUpPanel();
  }

  @override
  void onClose() {
    _resetPanel();
    tabController.dispose();
    scrollController.dispose();
    super.onClose();
  }
}
