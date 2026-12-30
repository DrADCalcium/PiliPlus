import 'dart:async';
import 'dart:collection';

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo, DetailListReply, DialogListReply;
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/models_new/dynamic/dyn_mention/item.dart';
import 'package:PiliPlus/pages/common/publish/publish_route.dart';
import 'package:PiliPlus/pages/common/reply/reply_controller.dart';
import 'package:PiliPlus/pages/common/reply/reply_list_controller.dart';
import 'package:PiliPlus/pages/video/reply_new/view.dart';
import 'package:PiliPlus/pages/video/reply_reply/tree.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:extended_nested_scroll_view/extended_nested_scroll_view.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/scheduler.dart';
import 'package:get/get.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

class VideoReplyReplyController extends ReplyController
    with GetSingleTickerProviderStateMixin, ReplyLocateMixin {
  VideoReplyReplyController({
    required this.hasRoot,
    required this.id,
    required this.oid,
    required this.rpid,
    required this.dialog,
    required this.replyType,
  });
  final int? dialog;
  int? id;
  // 视频aid 请求时使用的oid
  @override
  final int oid;
  // rpid 请求楼中楼回复
  final int rpid;
  @override
  final int replyType;

  bool hasRoot = false;
  final firstFloor = Rxn<ReplyInfo>();

  final index = RxnInt();

  final listController = ListController();

  late final horizontalPreview = Pref.horizontalPreview;

  @override
  dynamic get sourceId => replyType == 1 ? IdUtils.av2bv(oid) : oid;

  @override
  ReplySortType get prefSortType => Pref.reply2SortType;

  late final removedReply = HashMap<Int64, ReplyInfo>();
  late Map<Int64, ReplyInfo> _pendingRemoved;

  @override
  void onInit() {
    super.onInit();
    queryData();
  }

  @override
  void onRequestStarted() {
    // 过期请求仍可能执行过滤，不能让它写入当前评论树的屏蔽记录。
    _pendingRemoved = {};
  }

  @override
  ReplyListPage readPage(data, {required bool firstPage}) {
    if (data is DetailListReply) {
      return (
        replies: data.root.replies,
        cards: data.mixedCards,
        next: data.paginationReply.nextOffset,
        end: data.cursor.isEnd,
      );
    }
    data as DialogListReply;
    return (
      replies: data.replies,
      cards: const [],
      next: data.paginationReply.nextOffset,
      end: data.cursor.isEnd,
    );
  }

  @override
  void onReplyPage(data, List<ReplyInfo> replies, {required bool refresh}) {
    if (refresh) {
      handleSubjectControl(data.subjectControl);
      index.value = null;
      replyTree.value = null;
      removedReply.clear();
    }

    // reply2Reply // isDialogue.not
    if (data is DetailListReply) {
      count.value = data.root.count.toInt();
      if (refresh && !hasRoot) {
        firstFloor.value = data.root;
      }
      if (id != null) {
        setIndexById(Int64(id!), replies);
        id = null;
      }

      removedReply.addAll(_pendingRemoved);
    }
  }

  Iterable<ReplyInfo> getParentChain(int index, ReplyInfo? firstFloor) {
    final data = loadingState.value.data!;
    final item = data[index];
    final replies = [item];
    for (var i = index - 1, parent = item.parent; i >= 0; i--) {
      final item = data[i];
      if (item.id == parent) {
        replies.add(item);
        parent = item.parent;
      }
    }
    if (firstFloor != null && firstFloor.id != replies.last.id) {
      replies.add(firstFloor);
    }
    return replies.reversed;
  }

  bool setIndexById(Int64 id64, [List<ReplyInfo>? replies]) {
    final index = (replies ?? loadingState.value.data!).indexWhere(
      (item) => item.id == id64,
    );
    if (index != -1) {
      this.index.value = index;
      jumpToItem(index);
      return true;
    }
    return false;
  }

  ExtendedNestedScrollController? nestedController;

  @pragma('vm:notify-debugger-on-exception')
  void jumpToItem(int index) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (isClosed || this.index.value != index) return;
      colorAnimController.forward(from: 0);
      try {
        // ignore: invalid_use_of_visible_for_testing_member
        final offset = listController.getOffsetToReveal(index, 0.25);
        if (offset.isFinite) {
          if (nestedController case final nestedController?) {
            nestedController.nestedPositions.last.localJumpTo(offset);
          } else {
            scrollController.jumpTo(offset);
          }
        }
      } catch (_) {}
    });
  }

  @override
  Future<LoadingState> customGetData([String? offset]) => dialog != null
      ? ReplyGrpc.dialogList(
          type: replyType,
          oid: oid,
          root: rpid,
          dialog: dialog!,
          offset: offset,
        )
      : ReplyGrpc.detailList(
          type: replyType,
          oid: oid,
          root: rpid,
          rpid: offset == null ? id ?? 0 : 0,
          mode: mode,
          offset: offset,
          removed: _pendingRemoved,
        );

  Future<ReplyInfo?> _sendReply(ReplyInfo replyItem) async {
    final (bool inputDisable, String? hint) = replyHint;
    if (inputDisable) return null;

    final oid = replyItem.oid.toInt();
    final root = replyItem.id.toInt();
    final key = oid + root;

    final replyInfo = await Get.key.currentState!.push(
      PublishRoute<ReplyInfo>(
        pageBuilder: (context, _, _) {
          return ReplyPage(
            hint: hint,
            oid: oid,
            root: root,
            parent: root,
            replyType: replyType,
            replyItem: replyItem,
            items: savedReplies[key],
            onSave: (reply) {
              if (reply.isEmpty) {
                savedReplies.remove(key);
              } else {
                savedReplies[key] = reply.toList();
              }
            },
          );
        },
      ),
    );

    if (replyInfo != null) {
      savedReplies.remove(key);
      if (isClosed || !rememberReply(replyInfo)) return null;
      count.value += 1;
      if (enableCommAntifraud) {
        onCheckReply(replyInfo, isManual: false);
      }
    }
    return replyInfo;
  }

  @override
  Future<void> onReply(
    covariant ReplyInfo replyItem, {
    int? oid,
    int? replyType,
    covariant int index = -1,
    MentionItem? mentionItem,
  }) async {
    assert(index != -1 || replyItem.root == replyItem.id);

    if (await _sendReply(replyItem) case final replyInfo?) {
      final data = loadingState.value.dataOrNull;
      if (data == null) return;
      if (index != -1) {
        index = data.indexWhere((e) => e.id == replyItem.id);
      }
      loadingState
        ..value.data!.insert(index + 1, replyInfo)
        ..refresh();
    }
  }

  Timer? _replyTimer;
  Future<void>? _inflightReply;
  bool _treePaused = false;
  final progress = RxDouble(0);

  bool get inFetchReply => _replyTimer != null || _inflightReply != null;

  void _cancelReplyTimer() {
    _replyTimer?.cancel();
    _replyTimer = null;
  }

  void nextReplyRound() {
    _replyTimer = null;
    _inflightReply = _fetchNextReply();
  }

  void _createReplyTimer() {
    _replyTimer = Timer(const Duration(milliseconds: 300), nextReplyRound);
  }

  Future<void> _fetchNextReply() async {
    _treePaused = false;
    final generation = requestGeneration;
    try {
      if (foldCard != null) {
        await loadFoldList(toast: false);
        if (foldCard != null) return;
      } else {
        await queryData(false);
      }
    } finally {
      if (generation == requestGeneration) _inflightReply = null;
    }
    if (!isCurrentRequest(generation) || !loadingState.value.isSuccess) return;
    if (needsContinuation) {
      _treePaused = true;
    } else if (isEnd && foldCard == null) {
      buildTree();
    } else {
      _createReplyTimer();
    }
  }

  @override
  Future<void> queryData([bool isRefresh = true]) async {
    final request = super.queryData(isRefresh);
    final generation = requestGeneration;
    await request;
    if (!isCurrentRequest(generation)) return;
    if (isEnd) {
      progress.value = 1;
    } else if (count.rawValue > 0) {
      progress.value =
          ((loadingState.rawValue.dataOrNull?.length ?? 0) / count.rawValue)
              .clamp(0.0, 1.0);
    }
  }

  @override
  Future<void> onLoadMore() {
    if (_replyTimer != null || _treePaused) {
      assert(_inflightReply == null);
      _cancelReplyTimer();
      return _inflightReply = _fetchNextReply();
    } else if (_inflightReply case final future?) {
      return future;
    }
    return super.onLoadMore();
  }

  @override
  void queryBySort() {
    if (showReplyTree) return;
    super.queryBySort();
  }

  @override
  Future<void> onRefresh() {
    if (showReplyTree) return Future.syncValue(null);
    _cancelReplyTimer();
    _treePaused = false;
    _inflightReply = null;
    return super.onRefresh();
  }

  @override
  void onClose() {
    _cancelReplyTimer();
    super.onClose();
  }

  bool showReplyTree = false;
  final replyTree = Rxn<ReplyTree>();

  void buildTree() {
    // 评论树需要可用的节点 ID，构建时保留平铺列表的原始内容。
    final seen = HashSet<Int64>();
    final data = loadingState.rawValue.data!
        .where((item) => item.id > Int64.ZERO && seen.add(item.id))
        .toList();
    if (data.isEmpty) return;
    showReplyTree = true;
    replyTree.value = ReplyTree.build(
      data: data,
      seen: seen,
      rootId: firstFloor.rawValue?.id ?? data.first.root,
      removed: removedReply,
      foldDepth: Pref.foldDepth,
    );
  }

  void toggleCollapseTree(int index) {
    replyTree
      ..rawValue!.toggleCollapse(index)
      ..refresh();
  }

  bool setIndexByTreeNode(int end, ReplyTreeNode? node) {
    if (node != null) {
      final index = replyTree.rawValue!.reverseIdentityIndexOf(node, end);
      if (index != -1) {
        this.index.value = index;
        jumpToItem(index);
        return true;
      }
    }
    return false;
  }

  Future<void> onReplyByTreeNode(int index, ReplyInfo replyItem) async {
    if (await _sendReply(replyItem) case final replyInfo?) {
      replyTree
        ..rawValue!.appendLeaf(replyInfo, index)
        ..refresh();

      final data = loadingState.rawValue.dataOrNull;
      if (data != null) {
        final index = data.reverseIdentityIndexOf(replyItem);
        data.insert(index + 1, replyInfo);
      }
    }
  }

  void onRemoveByTreeNode(int index, ReplyInfo replyItem) {
    replyTree
      ..rawValue!.remove(index)
      ..refresh();

    final data = loadingState.rawValue.dataOrNull;
    if (data != null) {
      final index = data.reverseIdentityIndexOf(replyItem);
      onRemove(index, replyItem, null);
    }
  }
}
