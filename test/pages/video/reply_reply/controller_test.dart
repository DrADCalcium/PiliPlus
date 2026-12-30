import 'dart:async';
import 'dart:typed_data';

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/video/reply_reply/controller.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _Replies extends VideoReplyReplyController {
  _Replies({super.id, super.dialog})
    : super(hasRoot: false, oid: 42, rpid: 55, replyType: 1) {
    mode = Mode.MAIN_LIST_TIME;
  }

  final pages = <FutureOr<LoadingState>>[];
  final offsets = <String?>[];
  final jumps = <int>[];
  Iterable<int> get ids => loadingState.value.data!.map((r) => r.id.toInt());

  @override
  Future<LoadingState> customGetData([String? offset]) async {
    offsets.add(offset);
    return pages.removeAt(0);
  }

  @override
  void jumpToItem(int index) => jumps.add(index);
}

List<ReplyInfo> _replies(List<int> ids) => [
  for (final id in ids)
    ReplyInfo(
      id: Int64(id),
      root: Int64(55),
      parent: Int64(55),
      dialog: Int64(id),
    ),
];

Success<DetailListReply> _detail(List<int> ids, String next) => Success(
  DetailListReply(
    root: ReplyInfo(id: Int64(55), count: Int64(10), replies: _replies(ids)),
  )..ensurePaginationReply().nextOffset = next,
);

Success<DialogListReply> _dialog(List<int> ids, String next) => Success(
  DialogListReply(replies: _replies(ids))
    ..ensurePaginationReply().nextOffset = next,
);

void main() {
  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
  });
  tearDownAll(Hive.close);

  test(
    'detail locates the visible reply and keeps its own IDs apart from dialog',
    () async {
      final detail = _Replies(id: 2);
      final dialog = _Replies(dialog: 1);
      addTearDown(detail.onClose);
      addTearDown(dialog.onClose);
      detail.pages.addAll([
        _detail([1, 1, 2], 'A'),
        _detail([2, 3], ''),
      ]);
      dialog.pages.addAll([
        _dialog([2, 2, 1], 'A'),
        _dialog([1, 3], ''),
      ]);
      await Future.wait([detail.queryData(), dialog.queryData()]);
      expect(detail.jumps, [1]);
      expect(detail.index.value, 1);
      expect(detail.firstFloor.value!.id, Int64(55));
      await Future.wait([detail.onLoadMore(), dialog.onLoadMore()]);
      expect(detail.ids, [1, 2, 3]);
      expect(dialog.ids, [2, 1, 3]);
      expect(detail.jumps, [1]);
      expect(dialog.jumps, isEmpty);
      expect(detail.progress.value, 1);
    },
  );

  testWidgets(
    'a repeated cursor stops fetching and builds one node per reply',
    (tester) async {
      final c = _Replies();
      addTearDown(c.onClose);
      c.pages.addAll([
        _detail([1, 2], 'A'),
        _detail([2, 3], 'A'),
      ]);
      await c.queryData();
      c.nextReplyRound();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(c.offsets, [null, 'A']);
      expect(c.replyTree.value!.map((node) => node.reply.id.toInt()), [
        1,
        2,
        3,
      ]);
      expect(c.inFetchReply, isFalse);
    },
  );

  testWidgets('a refreshed detail does not restart the old tree request', (
    tester,
  ) async {
    final c = _Replies();
    addTearDown(c.onClose);
    final stale = Completer<LoadingState>();
    c.pages.addAll([
      _detail([1], 'A'),
      stale.future,
      _detail([2], 'B'),
    ]);
    await c.queryData();
    c.nextReplyRound();
    await c.onRefresh();
    stale.complete(_detail([3], 'C'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(c.offsets, [null, 'A', null]);
    expect(c.ids, [2]);
    expect(c.inFetchReply, isFalse);
    expect(c.replyTree.value, isNull);
  });

  testWidgets('threaded loading pauses after three empty pages', (
    tester,
  ) async {
    final c = _Replies();
    addTearDown(c.onClose);
    c.pages.addAll([
      _detail([1], 'A'),
      _detail([1], 'B'),
      _detail([], 'C'),
      _detail([1], 'D'),
      _detail([2], ''),
    ]);
    await c.queryData();
    c.nextReplyRound();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(c.offsets, [null, 'A', 'B', 'C']);
    expect(c.needsContinuation, isTrue);
    expect(c.inFetchReply, isFalse);
    await c.onLoadMore();
    expect(c.ids, [1, 2]);
    expect(c.isEnd, isTrue);
    expect(c.showReplyTree, isTrue);
    expect(c.replyTree.value!.map((node) => node.reply.id.toInt()), [1, 2]);
  });

  test(
    'building the tree does not remove unidentifiable rows from the list',
    () async {
      final c = _Replies();
      addTearDown(c.onClose);
      c.pages.add(_detail([1, 0, 0, 2], ''));
      await c.queryData();
      c.buildTree();
      expect(c.ids, [1, 0, 0, 2]);
      expect(c.replyTree.value!.map((node) => node.reply.id.toInt()), [1, 2]);
    },
  );
}
