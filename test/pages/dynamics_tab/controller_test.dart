import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/dynamics/controller.dart';
import 'package:PiliPlus/pages/dynamics_tab/controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

class FakeDynamicsController extends GetxController
    implements DynamicsController {
  @override
  int hostMid = -1;

  @override
  int accountMid = 1;

  @override
  final tempBannedList = <int>{};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  int selectionVersion = 0;

  final List<(int, int, int)> confirmed = [];
  @override
  void confirmUpRead(int mid, int accountMid, int version) {
    confirmed.add((mid, accountMid, version));
  }
}

DynamicsDataModel page(
  String? offset, {
  bool more = true,
  bool filtered = false,
  String? id,
}) {
  final result = DynamicsDataModel.fromJson({
    'has_more': more,
    'offset': offset,
  })..loadNext = filtered;
  if (id != null) {
    result.items = [
      DynamicItemModel.fromJson({'id_str': id}),
    ];
  }
  return result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeDynamicsController dynamics;
  late DynamicsTabController controller;
  late List<Completer<LoadingState<DynamicsDataModel>>> pending;
  late List<String?> offsets;

  setUp(() {
    Get.testMode = true;
    dynamics = FakeDynamicsController()..hostMid = 10;
    Get.put<DynamicsController>(dynamics);
    pending = [];
    offsets = [];
    controller = DynamicsTabController(
      dynamicsType: DynamicsTabType.up,
      fetch: ({hostMid, offset, tempBannedList, required type}) {
        offsets.add(offset);
        final completer = Completer<LoadingState<DynamicsDataModel>>();
        pending.add(completer);
        return completer.future;
      },
    );
  });

  tearDown(() {
    controller.onClose();
    Get.reset();
  });

  test(
    'same refresh shares its future and stale A-B-A results are ignored',
    () async {
      final a = controller.onRefresh();
      expect(identical(a, controller.onRefresh()), isTrue);
      dynamics.hostMid = 20;
      dynamics.selectionVersion++;
      final b = controller.onRefresh();
      dynamics.hostMid = 10;
      dynamics.selectionVersion++;
      final newest = controller.onRefresh();
      pending[2].complete(Success(page('n', id: 'new')));
      await newest;
      pending[0].complete(Success(page('old', id: 'old')));
      pending[1].completeError(StateError('stale'));
      await Future.wait([a, b]);
      expect(controller.loadingState.value.data!.single.idStr, 'new');
      expect(controller.offset, 'n');
      expect(dynamics.confirmed.length, 1);
      expect(dynamics.confirmed.single.$3, 2);
    },
  );

  test(
    'refresh preempts pagination and failed refresh preserves cursor',
    () async {
      final first = controller.onRefresh();
      pending[0].complete(Success(page('one', id: 'one')));
      await first;
      final more = controller.onLoadMore();
      final refresh = controller.onRefresh();
      pending[2].complete(const Error('failure'));
      await refresh;
      pending[1].complete(Success(page('two', id: 'stale')));
      await more;
      expect(controller.offset, 'one');
      expect(controller.loadingState.value.data!.single.idStr, 'one');
      final retry = controller.onLoadMore();
      expect(offsets.last, 'one');
      pending.last.complete(Success(page('two', id: 'two')));
      await retry;
      expect(controller.loadingState.value.data!.length, 2);
    },
  );

  test('filtered pages stop after three and can explicitly continue', () async {
    final refresh = controller.onRefresh();
    for (var i = 0; i < 3; i++) {
      pending[i].complete(Success(page('cursor$i', filtered: true)));
      await Future<void>.delayed(Duration.zero);
    }
    await refresh;
    expect(offsets, [null, 'cursor0', 'cursor1']);
    expect(controller.isEnd, isFalse);
    expect(controller.needsContinuation.value, isTrue);
    final more = controller.onLoadMore();
    expect(offsets.last, 'cursor2');
    pending.last.complete(Success(page('cursor3', id: 'visible')));
    await more;
    expect(controller.loadingState.value.data!.single.idStr, 'visible');
    expect(controller.needsContinuation.value, isFalse);
    expect(dynamics.confirmed, hasLength(1));
  });

  test(
    'an exception releases the request and a terminal page cannot reload',
    () async {
      final initial = controller.onRefresh();
      pending.single.completeError(StateError('bad response'));
      await initial;
      expect(controller.loadingState.value, isA<Error>());
      expect(controller.isLoading, isFalse);
      expect(dynamics.confirmed, isEmpty);
      final retry = controller.onRefresh();
      pending.last.complete(Success(page('nonempty', more: false, id: '1')));
      await retry;
      await controller.onLoadMore();
      expect(offsets, [null, null]);
      expect(controller.isEnd, isTrue);
    },
  );

  test(
    'old account cannot continue filtered requests or clear new dots',
    () async {
      final old = controller.onRefresh();
      dynamics.accountMid = 2;
      controller.onChangeAccount(true);
      pending.single.complete(Success(page('old', filtered: true)));
      await old;
      expect(pending, hasLength(1));
      expect(controller.loadingState.value.data, isEmpty);
      expect(dynamics.confirmed, isEmpty);
    },
  );

  test('duplicate cursor ends paging and missing UP never requests', () async {
    dynamics.hostMid = -1;
    await controller.onRefresh();
    expect(pending, isEmpty);
    dynamics.hostMid = 10;
    dynamics.selectionVersion++;
    final refresh = controller.onRefresh();
    pending[0].complete(Success(page('x', filtered: true)));
    await Future<void>.delayed(Duration.zero);
    pending[1].complete(Success(page('x', filtered: true)));
    await refresh;
    expect(controller.isEnd, isTrue);
    await controller.onLoadMore();
    expect(pending.length, 2);
  });
}
