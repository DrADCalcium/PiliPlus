import 'dart:typed_data';

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show Content, MainListReply, MainListReq, Mode, ReplyInfo, SubjectControl;
import 'package:PiliPlus/grpc/grpc_req.dart';
import 'package:PiliPlus/grpc/url.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/pages/video/reply/controller.dart';
import 'package:PiliPlus/pages/video/reply/view.dart';
import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _VideoReplies extends VideoReplyController {
  _VideoReplies() : super(heroTag: 'reply-test');

  @override
  int oid = 42;
  @override
  int get replyType => 1;

  final requests = <MainListReq>[];
  Iterable<String?> get offsets =>
      requests.map((r) => r.hasPagination() ? r.pagination.offset : null);
  final pages = <MainListReply>[];
}

MainListReply _page(Iterable<int> ids, String offset) => MainListReply(
  subjectControl: SubjectControl(count: Int64(100)),
  replies: [
    for (final id in ids)
      ReplyInfo(
        id: Int64(id),
        content: Content(message: 'reply $id'),
      ),
  ],
)..ensurePaginationReply().nextOffset = offset;

void main() {
  late _VideoReplies controller;
  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
    Request();
    Request.dio.interceptors
      ..clear()
      ..add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.uri.path == '/x/frontend/finger/spi') {
              handler.resolve(
                Response(
                  requestOptions: options,
                  data: {'code': -1},
                ),
              );
              return;
            }
            expectSync(options.uri.path, GrpcUrl.mainList);
            controller.requests.add(
              MainListReq.fromBuffer(
                GrpcReq.decompressProtobuf(options.data as Uint8List),
              ),
            );
            handler.resolve(
              Response(
                requestOptions: options,
                headers: Headers()..set('Grpc-Status', '0'),
                data: GrpcReq.compressProtobuf(
                  controller.pages.removeAt(0).writeToBuffer(),
                ),
              ),
            );
          },
        ),
      );
  });
  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
  });

  setUp(() {
    Get.testMode = true;
    controller = _VideoReplies();
    Get.put<VideoReplyController>(controller, tag: controller.heroTag);
  });
  tearDown(() {
    Get
      ..delete<VideoReplyController>(tag: controller.heroTag)
      ..reset();
  });

  Future<void> showPanel(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VideoReplyPanel(heroTag: controller.heroTag, isNested: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('scrolling across an overlapping page renders each reply once', (
    tester,
  ) async {
    controller.rootRpId = Int64(1);
    controller.pages.addAll([
      _page(List.generate(20, (i) => i + 1), 'more'),
      _page([19, 20, 21, 21, 22], ''),
    ]);
    await showPanel(tester);
    expect(controller.offsets, [null]);
    await tester.scrollUntilVisible(find.text('没有更多了'), 420);
    await tester.pumpAndSettle();
    final visible = tester.widgetList<ReplyItemGrpc>(
      find.byType(ReplyItemGrpc),
    );
    final ids = visible.map((item) => item.replyItem.id.toInt()).toList();
    expect(ids, containsAllInOrder([19, 20, 21, 22]));
    expect(ids.toSet(), hasLength(ids.length));
    expect(controller.offsets, [null, 'more']);
    expect(controller.requests.first.rpid, Int64.ONE);
    expect(controller.requests.last.hasRpid(), isFalse);
  });

  testWidgets('sorting restarts from the first page and reuses IDs safely', (
    tester,
  ) async {
    controller.pages.addAll([
      _page(List.generate(20, (i) => i + 1), 'more'),
      _page(List.generate(20, (i) => 20 - i), 'more'),
      _page([2, 1, 21, 21], ''),
    ]);
    await showPanel(tester);
    await tester.tap(find.byIcon(Icons.sort));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('没有更多了'), 420);
    await tester.pumpAndSettle();
    expect(controller.offsets, [null, null, 'more']);
    expect(controller.requests.map((r) => r.mode), [
      Mode.MAIN_LIST_HOT,
      Mode.MAIN_LIST_TIME,
      Mode.MAIN_LIST_TIME,
    ]);
    expect(controller.loadingState.value.data!.map((r) => r.id.toInt()), [
      ...List.generate(20, (i) => 20 - i),
      21,
    ]);
  });

  testWidgets(
    'changing video clears the old target and preserves lazy loading',
    (tester) async {
      controller
        ..oid = 43
        ..onVideoChanged();
      expect(controller.requests, isEmpty);
      controller.pages.addAll([
        _page([1], ''),
        _page([1, 2], ''),
      ]);
      controller.rootRpId = Int64.ONE;
      await showPanel(tester);
      controller
        ..oid = 44
        ..intro = 'previous description'
        ..onVideoChanged();
      await tester.pumpAndSettle();
      expect(controller.intro, isNull);
      expect(controller.requests.map((r) => r.oid.toInt()), [43, 44]);
      expect(controller.requests.last.hasRpid(), isFalse);
      expect(controller.offsets, [null, null]);
      expect(find.byType(ReplyItemGrpc), findsNWidgets(2));
    },
  );

  testWidgets('filtered pages pause until the user taps continue', (
    tester,
  ) async {
    GlobalData().blackMids.add(1234);
    addTearDown(() => GlobalData().blackMids.remove(1234));
    controller.pages.addAll([
      for (final offset in ['A', 'B', 'C'])
        _page([9], offset)..replies.single.mid = Int64(1234),
      _page([1], ''),
    ]);
    await showPanel(tester);
    expect(controller.offsets, [null, 'A', 'B']);
    expect(find.text('还没有评论'), findsNothing);
    await tester.tap(find.text('继续加载'));
    await tester.pumpAndSettle();
    expect(controller.offsets, [null, 'A', 'B', 'C']);
    expect(find.byType(ReplyItemGrpc), findsOneWidget);
    expect(find.text('没有更多了'), findsOneWidget);
  });
}
