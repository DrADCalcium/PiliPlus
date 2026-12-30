import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show MainListReply, VoteCard, ReplyInfo;
import 'package:PiliPlus/pages/common/reply/reply_controller.dart';

mixin ReplyVoteMixin on MainReplyListController {
  VoteCard? voteCard;

  @override
  void onReplyPage(
    MainListReply data,
    List<ReplyInfo> replies, {
    required bool refresh,
  }) {
    if (refresh) {
      voteCard = data.hasVoteCard() ? data.voteCard : null;
    }
    super.onReplyPage(data, replies, refresh: refresh);
  }
}
