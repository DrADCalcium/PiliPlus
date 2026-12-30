import 'package:PiliPlus/pages/common/reply/reply_controller.dart';
import 'package:get/get.dart';

class MainReplyController extends MainReplyListController {
  @override
  late final int oid;
  @override
  late final int replyType;

  @override
  int get sourceId => oid;

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments;
    oid = args['oid'];
    replyType = args['replyType'];

    queryData();
  }
}
