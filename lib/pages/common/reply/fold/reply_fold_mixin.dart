import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show FoldCard, FoldListResp;
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/common/reply/reply_list_controller.dart';
import 'package:flutter/foundation.dart' show protected;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

mixin ReplyFoldMixin<R> on ReplyListController<R> {
  @protected
  Future<LoadingState<FoldListResp>> fetchFoldList(FoldCard card) =>
      ReplyGrpc.foldList(
        oid: oid,
        type: replyType,
        pagination: card.foldPagination,
      );

  Future<void> loadFoldList({bool toast = true}) {
    final card = foldCard;
    if (card == null || isLoading || isClosed) return Future.value();
    return runReplyRequest((generation) async {
      try {
        final res = await fetchFoldList(card);
        if (!isCurrentRequest(generation)) return;
        if (res case Success(:final response)) {
          foldCard = null;
          final replies = response.replies.where(rememberReply).toList();
          if (count.value >= 0) count.value += replies.length;
          loadingState
            ..value.data!.addAll(replies)
            ..refresh();
          if (toast && response.hasTitle()) {
            SmartDialog.showToast(response.title);
          }
        } else if (toast) {
          res.toast();
        }
      } catch (e) {
        if (toast && isCurrentRequest(generation)) {
          SmartDialog.showToast(e.toString());
        }
      }
    });
  }
}
