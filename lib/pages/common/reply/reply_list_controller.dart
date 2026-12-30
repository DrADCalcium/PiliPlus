import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show FoldCard, MixedCard, Mode, ReplyInfo;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:collection/collection.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter/foundation.dart' show protected;
import 'package:get/get.dart' show RxInt;

typedef ReplyListPage = ({
  Iterable<ReplyInfo> replies,
  List<MixedCard> cards,
  String next,
  bool end,
});

/// 评论列表使用服务端游标。过滤、去重后无新增的页面也可能有下一页。
abstract class ReplyListController<R>
    extends CommonListController<R, ReplyInfo> {
  ReplyListController({int count = -1}) : count = RxInt(count);

  int get oid;
  int get replyType;
  late Mode mode;
  final RxInt count;

  String? nextOffset;
  FoldCard? foldCard;
  bool needsContinuation = false;
  bool get hasMoreReplies => foldCard != null || (!isEnd && nextOffset != null);
  bool get hasRequestedReplies => _target != null;
  final _seenOffsets = <String>{};
  Set<Int64> _replyIds = {};

  int _generation = 0;
  (int, int, Mode)? _target;
  (int, int, Mode) get _currentTarget => (oid, replyType, mode);
  Future<void>? _request;
  bool _refreshing = false;

  @override
  Future<LoadingState<R>> customGetData([String? offset]);

  @protected
  ReplyListPage readPage(R data, {required bool firstPage});

  /// 首个响应提供标题、置顶等信息，定位和展示使用去重后的实际列表。
  @protected
  void onReplyPage(R data, List<ReplyInfo> replies, {required bool refresh});

  @protected
  void onRequestStarted() {}

  @protected
  int get requestGeneration => _generation;

  @protected
  bool rememberReply(ReplyInfo item) => _remember(_replyIds, item);

  static bool _remember(Set<Int64> ids, ReplyInfo item) =>
      item.id <= Int64.ZERO || ids.add(item.id);

  @protected
  void forgetReply(ReplyInfo item) => _replyIds.remove(item.id);

  @protected
  bool isCurrentRequest(int generation) =>
      !isClosed && generation == _generation && _target == _currentTarget;

  @override
  Future<void> onRefresh() => queryData();

  @override
  Future<void> onReload() {
    if (!loadingState.value.isSuccess) {
      loadingState.value = LoadingState<List<ReplyInfo>?>.loading();
    }
    return onRefresh();
  }

  @override
  Future<void> queryData([bool isRefresh = true]) {
    if (isClosed) return Future.value();
    final target = _currentTarget;
    if (_target != target) {
      if (_target != null) {
        _resetPagination();
        loadingState.value = LoadingState<List<ReplyInfo>?>.loading();
      }
      _target = target;
      isRefresh = true;
    } else if (_request != null && (!isRefresh || _refreshing)) {
      return _request!;
    }
    if (!isRefresh && (isEnd || nextOffset == null || foldCard != null)) {
      return Future.value();
    }
    return runReplyRequest(
      (generation) => _load(generation, isRefresh),
      refresh: isRefresh,
    );
  }

  // 折叠评论和普通翻页共用请求状态，刷新可以使两者同时失效。
  @protected
  Future<void> runReplyRequest(
    Future<void> Function(int generation) load, {
    bool refresh = false,
  }) {
    if (refresh) ++_generation;
    final generation = _generation;
    isLoading = true;
    _refreshing = refresh;
    return _request = load(generation).whenComplete(() {
      if (generation == _generation) {
        _request = null;
        isLoading = false;
        _refreshing = false;
      }
    });
  }

  void _resetPagination() {
    page = 1;
    isEnd = false;
    nextOffset = null;
    foldCard = null;
    needsContinuation = false;
    _replyIds.clear();
    _seenOffsets.clear();
  }

  Future<void> _load(int generation, bool refresh) async {
    var offset = refresh ? null : nextOffset;
    final offsets = <String>{};
    final ids = refresh ? <Int64>{} : _replyIds;
    Success<R>? first;
    const maxPages = 3;
    onRequestStarted();
    for (var i = 1; i <= maxPages; i++) {
      final LoadingState<R> result;
      try {
        result = await customGetData(offset);
      } catch (e) {
        if (isCurrentRequest(generation)) {
          _onFailure(Error(e.toString()), refresh);
        }
        return;
      }
      if (!isCurrentRequest(generation)) return;
      if (result is! Success<R>) {
        if (result is Error) _onFailure(result, refresh);
        return;
      }
      first ??= result;
      final data = readPage(result.response, firstPage: offset == null);
      final fold = data.cards.firstWhereOrNull((c) => c.type == .FOLD)?.fold;
      final end =
          data.end ||
          data.next.isEmpty ||
          (!refresh && _seenOffsets.contains(data.next)) ||
          !offsets.add(data.next);
      final replies = data.replies
          .where((item) => _remember(ids, item))
          .toList();
      if (replies.isEmpty && !end && fold == null && i < maxPages) {
        offset = data.next;
        continue;
      }

      // 仅在整次加载成功后替换旧数据，失败时仍可从原游标重试。
      if (refresh) {
        page = 1;
        _seenOffsets.clear();
        _replyIds = ids;
      }
      _seenOffsets.addAll(offsets);
      nextOffset = data.next;
      isEnd = end;
      foldCard = fold;
      needsContinuation = replies.isEmpty && !end && fold == null;
      page += i;
      onReplyPage(
        refresh ? first.response : result.response,
        replies,
        refresh: refresh,
      );
      if (refresh) {
        loadingState.value = Success(replies);
      } else {
        loadingState.value.data!.addAll(replies);
        loadingState.refresh();
      }
      return;
    }
  }

  void _onFailure(Error error, bool refresh) {
    if (!loadingState.value.isSuccess) {
      loadingState.value = error;
    } else if (!refresh) {
      needsContinuation = true;
      loadingState.refresh();
    }
  }

  @override
  void onClose() {
    ++_generation;
    _request = null;
    isLoading = false;
    super.onClose();
  }
}
