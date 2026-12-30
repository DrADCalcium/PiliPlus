import 'dart:async';

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/pages/common/reply/reply_controller.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show Rx;

typedef _Result = LoadingState<MainListReply>;

class _Controller extends MainReplyListController {
  _Controller() {
    sortType = Rx(ReplySortType.hot);
    mode = Mode.MAIN_LIST_HOT;
  }

  @override
  int oid = 1;
  @override
  int get replyType => 1;
  @override
  int get sourceId => oid;

  final pages = <FutureOr<_Result>>[];
  final folds = <FutureOr<LoadingState<FoldListResp>>>[];
  final offsets = <String?>[];
  Iterable<int> get ids => loadingState.value.data!.map((r) => r.id.toInt());
  bool post(ReplyInfo reply, {ReplyInfo? parent}) =>
      addPostedReply(reply, parent: parent);

  @override
  Future<_Result> customGetData([String? offset]) async {
    offsets.add(offset);
    return pages.removeAt(0);
  }

  @override
  Future<LoadingState<FoldListResp>> fetchFoldList(FoldCard card) async =>
      folds.removeAt(0);
}

_Result _page(
  List<int> ids,
  String next, {
  int? pinned,
  bool end = false,
  bool folded = false,
  int count = 100,
}) => Success(
  MainListReply(
    replies: [
      for (final id in ids)
        ReplyInfo(
          id: Int64(id),
          content: Content(message: 'same text'),
        ),
    ],
    upTop: pinned == null
        ? null
        : ReplyInfo(
            id: Int64(pinned),
            content: Content(message: 'pinned'),
          ),
    cursor: CursorReply(isEnd: end),
    mixedCards: [
      if (folded)
        MixedCard(
          type: .FOLD,
          fold: FoldCard(bottomText: '展开'),
        ),
    ],
    subjectControl: SubjectControl(count: Int64(count)),
  )..ensurePaginationReply().nextOffset = next,
);

LoadingState<FoldListResp> _fold(List<int> ids) => Success(
  FoldListResp(replies: [for (final id in ids) ReplyInfo(id: Int64(id))]),
);

void main() {
  late _Controller c;
  setUp(() {
    c = _Controller();
    addTearDown(c.onClose);
  });

  test('deduplicates by ID, keeping pins and new final replies', () async {
    c.pages.addAll([
      _page([1, 2, 1, 3], 'A', pinned: 2),
      _page([3, 2, 4, 4], 'B', end: true),
    ]);
    await c.queryData();
    expect(c.ids, [2, 1, 3]);
    expect(c.loadingState.value.data!.first.content.message, 'pinned');
    await c.onLoadMore();
    expect(c.ids, [2, 1, 3, 4]);
    expect(c.isEnd, isTrue);
    await c.onLoadMore();
    expect(c.offsets, [null, 'A']);
  });

  test('stops at A → B → A even when the last page has new replies', () async {
    c.pages.addAll([
      _page([1], 'A'),
      _page([2], 'B'),
      _page([3], 'A'),
    ]);
    await c.queryData();
    await c.onLoadMore();
    await c.onLoadMore();
    expect(c.ids, [1, 2, 3]);
    expect(c.isEnd, isTrue);
    await c.onLoadMore();
    expect(c.offsets, [null, 'A', 'B']);
  });

  test('a stalled cursor keeps new replies, including missing IDs', () async {
    c.pages.addAll([
      _page([1, 0, 0, -1], 'A', count: 1),
      _page([1, 2, 0, -1], 'A'),
    ]);
    await c.queryData();
    expect(c.isEnd, isFalse);
    await c.onLoadMore();
    expect(c.ids, [1, 0, 0, -1, 2, 0, -1]);
    expect(c.isEnd, isTrue);
    await c.onLoadMore();
    expect(c.offsets, [null, 'A']);
  });

  test(
    'an overlapping page can be skipped without losing the next page',
    () async {
      c.pages.addAll([
        _page([1], 'A'),
        _page([1, 1], 'B'),
        _page([1, 2], ''),
      ]);
      await c.queryData();
      await c.onLoadMore();
      expect(c.ids, [1, 2]);
      expect(c.offsets, [null, 'A', 'B']);
      expect(c.isEnd, isTrue);
    },
  );

  test('pauses after three no-growth pages and resumes manually', () async {
    c.pages.addAll([
      _page([1], 'A'),
      _page([1], 'B'),
      _page([], 'C'),
      _page([1], 'D'),
      _page([2], 'E'),
    ]);
    await c.queryData();
    await c.onLoadMore();
    expect(c.offsets, [null, 'A', 'B', 'C']);
    expect(c.ids, [1]);
    expect(c.needsContinuation, isTrue);
    expect(c.isEnd, isFalse);
    expect(c.isLoading, isFalse);
    await c.onLoadMore();
    expect(c.offsets.last, 'D');
    expect(c.ids, [1, 2]);
    expect(c.needsContinuation, isFalse);
  });

  test('overlapping load-more triggers share a single request', () async {
    final pending = Completer<_Result>();
    c.pages.addAll([
      _page([1], 'A'),
      pending.future,
    ]);
    await c.queryData();
    final first = c.onLoadMore();
    final second = c.onLoadMore();
    pending.complete(_page([2], 'B'));
    await Future.wait([first, second]);
    expect(c.offsets, [null, 'A']);
    expect(c.ids, [1, 2]);
    expect(c.isLoading, isFalse);
  });

  test(
    'a failed skip retries the original cursor and releases the request',
    () async {
      final error = Completer<_Result>();
      c.pages.addAll([
        _page([1], 'A'),
        _page([1], 'B'),
        error.future,
        _page([1], 'B'),
        _page([2], ''),
      ]);
      await c.queryData();
      final failed = c.onLoadMore();
      await Future<void>.delayed(Duration.zero);
      error.completeError(StateError('offline'));
      await failed;
      expect(c.ids, [1]);
      expect(c.nextOffset, 'A');
      expect(c.needsContinuation, isTrue);
      expect(c.isLoading, isFalse);
      await c.onLoadMore();
      expect(c.offsets, [null, 'A', 'B', 'A', 'B']);
      expect(c.ids, [1, 2]);
      expect(c.needsContinuation, isFalse);
    },
  );

  test(
    'folded replies share the visible ID set and only count additions',
    () async {
      c.pages.addAll([
        _page([1], 'A', folded: true, count: 7),
        _page([2, 3], ''),
      ]);
      c.folds.add(_fold([1, 2, 2]));
      await c.queryData();
      await c.onLoadMore();
      expect(c.offsets, [null]);
      await c.loadFoldList(toast: false);
      expect(c.ids, [1, 2]);
      expect(c.count.value, 8);
      expect(c.foldCard, isNull);
      await c.onLoadMore();
      expect(c.ids, [1, 2, 3]);
    },
  );

  test(
    'a local post stays below the pin and deletion updates the ID set',
    () async {
      c.pages.addAll([
        _page([1], 'A', pinned: 2),
        _page([3, 4], 'B'),
        _page([3, 5], ''),
      ]);
      await c.queryData();
      final posted = ReplyInfo(id: Int64(3));
      expect(c.post(posted), isTrue);
      expect(c.post(posted), isFalse);
      expect(c.ids, [2, 3, 1]);
      expect(c.count.value, 101);
      await c.onLoadMore();
      expect(c.ids, [2, 3, 1, 4]);
      c.onRemove(0, posted, null);
      expect(c.ids, [2, 1, 4]);
      expect(c.hasUpTop, isTrue);
      await c.onLoadMore();
      expect(c.ids, [2, 1, 4, 3, 5]);
    },
  );

  test('a duplicate preview reply does not inflate its parent count', () async {
    c.pages.add(_page([1], ''));
    await c.queryData();
    final parent = c.loadingState.value.data!.single;
    final reply = ReplyInfo(id: Int64(2));
    expect(c.post(reply, parent: parent), isTrue);
    expect(c.post(reply, parent: parent), isFalse);
    expect(parent.count, Int64.ONE);
    expect(parent.replies, [reply]);
    c.onRemove(0, parent, 0);
    expect(parent.count, Int64.ZERO);
    expect(c.count.value, 100);
  });

  test(
    'late folded replies cannot overwrite a refreshed list or fold card',
    () async {
      final stale = Completer<LoadingState<FoldListResp>>();
      c.pages.addAll([
        _page([1], '', folded: true),
        _page([2], '', folded: true, count: 3),
      ]);
      c.folds.addAll([
        stale.future,
        _fold([2, 3]),
      ]);
      await c.queryData();
      final old = c.loadFoldList(toast: false);
      await c.onRefresh();
      stale.complete(_fold([3, 4]));
      await old;
      expect(c.ids, [2]);
      expect(c.count.value, 3);
      expect(c.foldCard, isNotNull);
      await c.loadFoldList(toast: false);
      expect(c.ids, [2, 3]);
      expect(c.count.value, 4);
    },
  );

  test(
    'changing sort twice rejects old results even back in the same mode',
    () async {
      final pending = Completer<_Result>();
      final stale = Completer<_Result>();
      c.pages.addAll([
        _page([1], 'A'),
        pending.future,
        stale.future,
        _page([1], 'A'),
        _page([1, 2], ''),
      ]);
      await c.queryData();
      final more = c.onLoadMore();
      c.mode = Mode.MAIN_LIST_TIME;
      final latest = c.onReload();
      c.mode = Mode.MAIN_LIST_HOT;
      await c.onReload();
      pending.complete(_page([3], 'B'));
      stale.complete(_page([4], 'C'));
      await Future.wait([more, latest]);
      await c.onLoadMore();
      expect(c.ids, [1, 2]);
      expect(c.offsets, [null, 'A', null, null, 'A']);
    },
  );

  test('failed refresh keeps the cursor and invalidates old pages', () async {
    final stale = Completer<_Result>();
    final retry = Completer<_Result>();
    c.pages.addAll([
      _page([1], 'A'),
      stale.future,
      const Error('offline'),
      retry.future,
    ]);
    await c.queryData();
    final old = c.onLoadMore();
    await c.onRefresh();
    expect(c.offsets, [null, 'A', null]);
    expect(c.ids, [1]);
    expect(c.nextOffset, 'A');

    final more = c.onLoadMore();
    stale.complete(_page([99], '', end: true, count: 999));
    await old;
    expect(c.isLoading, isTrue);
    expect(c.isEnd, isFalse);
    expect(c.count.value, 100);
    expect(c.ids, [1]);
    retry.complete(_page([2], 'B'));
    await more;
    expect(c.offsets.last, 'A');
    expect(c.ids, [1, 2]);
    expect(c.nextOffset, 'B');
  });

  test('changing oid invalidates a response even before a refresh', () async {
    final stale = Completer<_Result>();
    c.pages.add(stale.future);
    final old = c.queryData();
    c.oid = 2;
    stale.complete(_page([1], 'A', count: 10));
    await old;
    expect(c.loadingState.value.dataOrNull, anyOf(isNull, isEmpty));
    expect(c.nextOffset, isNull);
    expect(c.isLoading, isFalse);
  });

  test('a late first page cannot overwrite a refreshed oid', () async {
    final stale = Completer<_Result>();
    c.pages.addAll([
      stale.future,
      _page([2], 'B', count: 20),
    ]);
    final old = c.queryData();
    c.oid = 2;
    await c.onRefresh();
    stale.complete(_page([1], '', end: true, count: 10));
    await old;
    expect(c.offsets, [null, null]);
    expect(c.ids, [2]);
    expect(c.count.value, 20);
    expect(c.nextOffset, 'B');
    expect(c.isEnd, isFalse);
    expect(c.isLoading, isFalse);
  });
}
