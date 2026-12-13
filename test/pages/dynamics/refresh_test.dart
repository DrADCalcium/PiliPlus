import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart'
    show refreshIndicator;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/models/dynamics/up.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/pages/dynamics/controller.dart';
import 'package:PiliPlus/pages/dynamics/up_pager.dart';
import 'package:PiliPlus/pages/dynamics_tab/controller.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;

Success<FollowUpModel> _portal(int mid) => Success(
  FollowUpModel.fromUpList({
    'items': [
      {'mid': mid, 'has_update': true},
    ],
    'has_more': true,
    'offset': 'next',
  }),
);

class _Panel extends DynamicsController {
  final firstPages = <Completer<LoadingState<FollowUpModel>>>[];
  final morePages = <Completer<LoadingState<FollowUpModel>>>[];
  bool visible = true;
  @override
  int accountMid = 1;

  @override
  bool get isUpPageVisible => visible;

  @override
  UpPager createPager(int mid) => UpPager(
    showAll: false,
    prefetchBudget: Duration.zero,
    portal: () {
      final request = Completer<LoadingState<FollowUpModel>>();
      firstPages.add(request);
      return request.future;
    },
    uplist: (_) {
      final request = Completer<LoadingState<FollowUpModel>>();
      morePages.add(request);
      return request.future;
    },
    followings: (_) => throw StateError('unexpected followings'),
  );
}

void main() {
  late Directory temp;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('piliplus-refresh-');
    Hive.init(temp.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.userInfo = await Hive.openBox<UserInfoData>('userInfo');
  });
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  _Panel createPanel() {
    Get.testMode = true;
    Get.put(AccountService());
    final panel = _Panel();
    Get.put<DynamicsController>(panel);
    return panel;
  }

  tearDown(() {
    Get
      ..delete<DynamicsTabController>(tag: DynamicsTabType.up.name)
      ..delete<DynamicsController>()
      ..reset();
  });

  testWidgets(
    'failed refresh preserves the old cursor, late pages cannot append',
    (tester) async {
      final panel = createPanel();
      final initial = panel.refreshUpPanel();
      expect(panel.firstPages, hasLength(1));
      panel.firstPages.single.complete(_portal(10));
      await initial;
      panel.refreshIfStale(hasUnread: false);
      expect(panel.firstPages, hasLength(1));
      final more = panel.onLoadMore();
      panel.refreshIfStale(hasUnread: true);
      final retry = panel.refreshUpPanel();
      expect(panel.firstPages, hasLength(2));
      panel.firstPages.last.complete(const Error('offline'));
      await retry;
      panel.morePages.single.complete(_portal(99));
      await more;
      expect(panel.loadingState.value.data.upList!.single.mid, 10);
      final next = panel.onLoadMore();
      panel.morePages.last.complete(_portal(11));
      await next;
      expect(panel.loadingState.value.data.upList!.map((u) => u.mid), [10, 11]);
      final refresh = panel.refreshUpPanel();
      panel.firstPages.last.complete(_portal(20));
      await refresh;
      expect(panel.loadingState.value.data.upList!.single.mid, 20);
    },
  );

  testWidgets('account change drops pending portal and resets selected UP', (
    tester,
  ) async {
    final panel = createPanel()
      ..onSelectUp(10)
      ..accountMid = 2
      ..onChangeAccount(true);
    expect(panel.currentMid, -1);
    expect(panel.hostMid, -1);
    final refresh = panel.refreshUpPanel();
    panel.firstPages.last.complete(_portal(20));
    await refresh;
    panel.firstPages.first.complete(_portal(10));
    await tester.pump();
    expect(panel.loadingState.value.data.upList!.single.mid, 20);
  });

  testWidgets(
    'programmatic refresh requests each source once and waits for both',
    (tester) async {
      final panel = createPanel();
      panel.firstPages.single.complete(_portal(10));
      await panel.refreshUpPanel();
      panel.onSelectUp(10);
      final feeds = <Completer<LoadingState<DynamicsDataModel>>>[];
      final tab = Get.put(
        DynamicsTabController(
          dynamicsType: .up,
          fetch: ({hostMid, offset, tempBannedList, required type}) {
            final request = Completer<LoadingState<DynamicsDataModel>>();
            feeds.add(request);
            return request.future;
          },
        ),
        tag: DynamicsTabType.up.name,
      );
      feeds.single.complete(const Error('offline'));
      await tester.pumpWidget(
        MaterialApp(
          home: refreshIndicator(
            key: tab.refreshKey,
            onRefresh: () => panel.refreshDynamics(tab),
            child: ListView(),
          ),
        ),
      );
      var done = false;
      final refresh = panel.showRefresh().then((_) => done = true);
      expect(panel.firstPages, hasLength(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(panel.firstPages, hasLength(2));
      expect(feeds, hasLength(2));
      feeds.last.complete(
        Success(DynamicsDataModel.fromJson({'has_more': false})),
      );
      await tester.pump();
      expect(done, isFalse);
      panel.firstPages.last.complete(_portal(20));
      await tester.pumpAndSettle();
      await refresh;
      expect(done, isTrue);
      expect(panel.loadingState.value.data.upList!.single.mid, 20);
    },
  );

  for (final leave in ['stay', 'tab', 'route', 'failed']) {
    testWidgets(
      'lazy UP tab acknowledges only visible, successful content ($leave)',
      (tester) async {
        final panel = createPanel();
        panel.firstPages.single.complete(_portal(10));
        await panel.refreshUpPanel();
        await tester.pumpWidget(
          Obx(() {
            final unread =
                panel.loadingState.value.data.upList!.single.hasUpdate;
            return Text('$unread', textDirection: TextDirection.ltr);
          }),
        );
        panel.onSelectUp(10);
        expect(panel.currentMid, 10);
        final feed = Completer<LoadingState<DynamicsDataModel>>();
        Get.put(
          DynamicsTabController(
            dynamicsType: .up,
            fetch: ({hostMid, offset, tempBannedList, required type}) {
              expect(hostMid, 10);
              return feed.future;
            },
          ),
          tag: DynamicsTabType.up.name,
        );
        await tester.pump();
        expect(find.text('true'), findsOneWidget);
        if (leave == 'tab') {
          panel.tabController.index = DynamicsTabType.video.index;
          expect(panel.currentMid, -1);
        }
        if (leave == 'route') panel.visible = false;
        feed.complete(
          leave == 'failed'
              ? const Error('offline')
              : Success(
                  DynamicsDataModel.fromJson({'has_more': false})
                    ..items = [
                      DynamicItemModel.fromJson({'id_str': '123'}),
                    ],
                ),
        );
        await tester.pumpAndSettle();
        expect(
          panel.loadingState.value.data.upList!.single.hasUpdate,
          leave != 'stay',
        );
        expect(find.text(leave == 'stay' ? 'false' : 'true'), findsOneWidget);
      },
    );
  }
}
