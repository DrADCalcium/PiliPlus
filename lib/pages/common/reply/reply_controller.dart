import 'package:PiliPlus/common/widgets/colored_box_transition.dart';
import 'package:PiliPlus/common/widgets/flutter/text_field/controller.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show MainListReply, ReplyInfo, SubjectControl, Mode;
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/models_new/dynamic/dyn_mention/item.dart';
import 'package:PiliPlus/pages/common/publish/publish_route.dart';
import 'package:PiliPlus/pages/common/reply/fold/reply_fold_mixin.dart';
import 'package:PiliPlus/pages/common/reply/reply_list_controller.dart';
import 'package:PiliPlus/pages/video/reply_new/view.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/reply_scheme_helper.dart';
import 'package:PiliPlus/utils/reply_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:collection/collection.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

mixin MainReplyLocateMixin on ReplyLocateMixin<MainListReply> {
  final Map args = Get.arguments ?? const {};

  Int64? targetRootRpId; // highlight
  void clearTargetRootRpId() {
    if (args.containsKey(rootRpIdKey)) args.remove(rootRpIdKey);
    rootRpId = null;
    targetRootRpId = null;
  }

  @override
  void onInit() {
    if (args[rootRpIdKey] case final int rpid) {
      rootRpId = Int64(rpid);
    }
    super.onInit();
  }

  @override
  void onReplyPage(
    MainListReply data,
    List<ReplyInfo> replies, {
    required bool refresh,
  }) {
    super.onReplyPage(data, replies, refresh: refresh);
    if (refresh && rootRpId != null && args.containsKey(rootRpIdKey)) {
      final rootReply = replies.firstWhereOrNull((e) => e.id == rootRpId);
      if (rootReply != null) {
        onAnimRootReply(rootReply);
      }
    }
  }

  void onAnimRootReply(ReplyInfo rootReply) {
    targetRootRpId = rootRpId;
    final generation = requestGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!isCurrentRequest(generation)) return;
      colorAnimController.forward(from: 0).whenComplete(clearTargetRootRpId);
    });
  }
}

mixin ReplyLocateMixin<T>
    on ReplyController<T>, GetSingleTickerProviderStateMixin {
  AnimationController? _animController;
  bool get hasAnimController => _animController != null;
  AnimationController get colorAnimController =>
      _animController ??= AnimationController(
        duration: const Duration(milliseconds: 1000),
        vsync: this,
      );

  Animation<Color?>? _colorAnim;
  Animation<Color?> colorAnim(ColorScheme colorScheme) =>
      _colorAnim ??= colorAnimController.drive(
        ColorTween(
          begin: colorScheme.onInverseSurface,
          end: colorScheme.surface,
        ).chain(CurveTween(curve: const Interval(0.8, 1.0))),
      );

  Widget colorAnimWrapper(ColorScheme colorScheme, Widget child) =>
      ColoredBoxTransition(color: colorAnim(colorScheme), child: child);

  @override
  void didChangeDependencies(BuildContext context) {
    super.didChangeDependencies(context);
    _colorAnim = null;
  }

  @override
  void onClose() {
    _colorAnim = null;
    _animController?.dispose();
    _animController = null;
    super.onClose();
  }
}

abstract class ReplyController<R> extends ReplyListController<R>
    with ReplyFoldMixin<R> {
  ReplyController({super.count});

  Int64? rootRpId;

  late final Rx<ReplySortType> sortType;

  final savedReplies = <Object, List<RichTextItem>?>{};

  Int64? upMid;
  SubjectControl? subjectControl;
  bool hasUpTop = false;

  // comment antifraud
  late final _enableCommAntifraud = Pref.enableCommAntifraud;
  late final _biliSendCommAntifraud = Pref.biliSendCommAntifraud;
  bool get enableCommAntifraud =>
      _enableCommAntifraud || _biliSendCommAntifraud;
  dynamic get sourceId;

  ReplySortType get prefSortType => Pref.replySortType;

  @override
  void onInit() {
    super.onInit();
    final cacheSortType = prefSortType;
    sortType = cacheSortType.obs;
    mode = cacheSortType == .time ? Mode.MAIN_LIST_TIME : Mode.MAIN_LIST_HOT;
  }

  void handleSubjectControl(SubjectControl control) {
    subjectControl = control;
    upMid = control.upMid;
  }

  // 排序搜索评论
  void queryBySort() {
    switch (sortType.value) {
      case ReplySortType.time:
        sortType.value = ReplySortType.hot;
        mode = Mode.MAIN_LIST_HOT;
        break;
      case ReplySortType.hot:
        sortType.value = ReplySortType.time;
        mode = Mode.MAIN_LIST_TIME;
        break;
      case ReplySortType.select:
        return;
    }
    feedBack();
    onReload();
  }

  (bool inputDisable, String? hint) get replyHint {
    String? hint;
    bool inputDisable = false;
    try {
      if (subjectControl case final subjectControl?) {
        inputDisable = subjectControl.inputDisable;
        if (subjectControl.hasRootText()) {
          final rootText = subjectControl.rootText;
          if (inputDisable) {
            SmartDialog.showToast(rootText);
          }
          if (rootText.contains('可发') || rootText.contains('可见')) {
            hint = rootText;
          }
        }
      }
    } catch (_) {}
    return (inputDisable, hint);
  }

  void onReply(
    ReplyInfo? replyItem, {
    int? oid,
    int? replyType,
    MentionItem? mentionItem,
  }) {
    if (loadingState.value case Error(:final errMsg, :final code)) {
      if (errMsg != null && (code == 12061 || code == 12002)) {
        SmartDialog.showToast(errMsg);
        return;
      }
    }

    assert(replyItem != null || (oid != null && replyType != null));

    final (bool inputDisable, String? hint) = replyHint;
    if (inputDisable) {
      return;
    }

    final target = (this.oid, this.replyType);
    final key = oid ?? replyItem!.oid + replyItem.id;
    Get.key.currentState!
        .push(
          PublishRoute(
            pageBuilder: (buildContext, animation, secondaryAnimation) {
              return ReplyPage(
                hint: hint,
                oid: oid ?? replyItem!.oid.toInt(),
                root: oid != null ? 0 : replyItem!.id.toInt(),
                parent: oid != null ? 0 : replyItem!.id.toInt(),
                replyType: replyItem?.type.toInt() ?? replyType!,
                replyItem: replyItem,
                mentionItem: mentionItem,
                items: savedReplies[key],

                /// hd api deprecated
                // canUploadPic: canUploadPic,
                onSave: (reply) {
                  if (reply.isEmpty) {
                    savedReplies.remove(key);
                  } else {
                    savedReplies[key] = reply.toList();
                  }
                },
              );
            },
            settings: RouteSettings(arguments: Get.arguments),
          ),
        )
        .then(
          (replyInfo) {
            if (replyInfo is ReplyInfo) {
              savedReplies.remove(key);
              if (isClosed || target != (this.oid, this.replyType)) return;
              final parent = oid == null ? replyItem : null;
              if (!addPostedReply(replyInfo, parent: parent)) return;

              // check reply
              if (enableCommAntifraud) {
                onCheckReply(replyInfo, isManual: false);
              }
            }
          },
        );
  }

  @protected
  bool addPostedReply(ReplyInfo reply, {ReplyInfo? parent}) {
    final list = loadingState.value.dataOrNull;
    if (parent == null) {
      if (!rememberReply(reply)) return false;
      if (list == null) {
        loadingState.value = Success([reply]);
      } else {
        list.insert(hasUpTop && list.isNotEmpty ? 1 : 0, reply);
        loadingState.refresh();
      }
    } else {
      final current = list?.firstWhereOrNull((item) => item.id == parent.id);
      if (current == null ||
          (reply.id > Int64.ZERO &&
              current.replies.any((r) => r.id == reply.id))) {
        return false;
      }
      current
        ..count += 1
        ..replies.add(reply);
      loadingState.refresh();
    }
    count.value += 1;
    return true;
  }

  void onRemove(int index, ReplyInfo item, int? subIndex) {
    final list = loadingState.value.dataOrNull;
    if (list == null || isClosed) return;
    if (index < 0 || index >= list.length || !identical(list[index], item)) {
      index = list.indexWhere((e) => identical(e, item));
      if (index == -1) return;
    }
    if (subIndex == null) {
      if (index == 0) hasUpTop = false;
      forgetReply(list.removeAt(index));
    } else {
      if (subIndex < 0 || subIndex >= item.replies.length) return;
      item
        ..count -= 1
        ..replies.removeAt(subIndex);
    }
    count.value -= 1;
    loadingState.refresh();
  }

  void onCheckReply(ReplyInfo replyInfo, {bool isManual = true}) {
    ReplyUtils.onCheckReply(
      replyInfo: replyInfo,
      biliSendCommAntifraud: _biliSendCommAntifraud,
      sourceId: sourceId,
      isManual: isManual,
    );
  }

  Future<void> onToggleTop(
    ReplyInfo item,
    int index,
    oid,
    int type,
  ) async {
    bool isUpTop = item.replyControl.isUpTop;
    final res = await ReplyHttp.replyTop(
      oid: oid,
      type: type,
      rpid: item.id,
      isUpTop: isUpTop,
    );
    if (isClosed) return;
    if (res.isSuccess) {
      final list = loadingState.value.dataOrNull;
      if (list == null) return;
      index = list.indexWhere((e) => identical(e, item));
      if (index == -1) return;
      hasUpTop = !isUpTop;
      item.replyControl.isUpTop = !isUpTop;
      if (!isUpTop && index != 0) {
        list
          ..first.replyControl.isUpTop = false
          ..insert(0, list.removeAt(index));
      }
      loadingState.refresh();
      SmartDialog.showToast('${isUpTop ? '取消' : ''}置顶成功');
    } else {
      res.toast();
    }
  }

  @override
  void onClose() {
    savedReplies.clear();
    super.onClose();
  }
}

abstract class MainReplyListController extends ReplyController<MainListReply> {
  MainReplyListController({super.count});

  late final _filterIntro = Pref.filterIntro;
  String? intro;

  @override
  Future<LoadingState<MainListReply>> customGetData([String? offset]) =>
      ReplyGrpc.mainList(
        type: replyType,
        oid: oid,
        rpid: offset == null ? rootRpId : null,
        mode: mode,
        offset: offset,
      );

  @override
  ReplyListPage readPage(MainListReply data, {required bool firstPage}) {
    Iterable<ReplyInfo> replies = data.replies;
    if (firstPage && data.hasUpTop()) {
      replies = [data.upTop, ...replies];
    }
    final intro = this.intro;
    if (intro != null && intro.isNotEmpty && _filterIntro) {
      replies = replies.where((i) => i.content.message.trim() != intro);
    }
    return (
      replies: replies,
      cards: data.mixedCards,
      next: data.paginationReply.nextOffset,
      end: data.cursor.isEnd,
    );
  }

  @override
  void onReplyPage(
    MainListReply data,
    List<ReplyInfo> replies, {
    required bool refresh,
  }) {
    if (data.subjectControl.hasCount()) {
      count.value = data.subjectControl.count.toInt();
    }
    if (refresh) {
      handleSubjectControl(data.subjectControl);
      hasUpTop = data.hasUpTop() && identical(replies.firstOrNull, data.upTop);
      if (subjectControl?.title == ReplySortType.select.desc) {
        sortType.value = .select;
      } else if (sortType.value == .select) {
        sortType.value = mode == Mode.MAIN_LIST_TIME ? .time : .hot;
      }
    }
  }
}
