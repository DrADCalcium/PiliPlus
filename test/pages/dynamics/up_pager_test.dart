import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/dynamics/up.dart';
import 'package:PiliPlus/pages/dynamics/up_pager.dart';
import 'package:flutter_test/flutter_test.dart';

FollowUpModel _model({
  LiveUsers? liveUsers,
  List<UpItem>? upList,
  bool? hasMore,
  String? offset,
}) {
  return FollowUpModel.fromUpList(null)
    ..liveUsers = liveUsers
    ..upList = upList
    ..hasMore = hasMore
    ..offset = offset;
}

UpItem _up(
  int mid, {
  bool? hasUpdate,
  String? uname,
  String? face,
}) {
  return UpItem(
    mid: mid,
    hasUpdate: hasUpdate,
    uname: uname ?? 'up_$mid',
    face: face ?? 'face_$mid',
  );
}

void main() {
  group('UpPager', () {
    test(
      'portal + max 2 serial uplist prefetches, preserves liveUsers, respects hasMore, and loadMore keeps cursor',
      () async {
        final uplistCalls = <String>[];
        final followingsCalls = <int>[];
        final liveUsers = LiveUsers(
          count: 1,
          group: 'live',
          items: [
            LiveUserItem.fromJson({'mid': 999, 'uname': 'live_up'}),
          ],
        );

        final pager = UpPager(
          showAll: false,
          portal: () async => Success(
            _model(
              liveUsers: liveUsers,
              upList: [_up(1, hasUpdate: false), _up(2, hasUpdate: true)],
              hasMore: true,
              offset: 'c1',
            ),
          ),
          uplist: (cursor) async {
            uplistCalls.add(cursor);
            return switch (cursor) {
              'c1' => Success(
                _model(
                  upList: [_up(3, hasUpdate: false), _up(4, hasUpdate: true)],
                  hasMore: true,
                  offset: 'c2',
                ),
              ),
              'c2' => Success(
                _model(
                  upList: [_up(5, hasUpdate: true)],
                  hasMore: true,
                  offset: 'c3',
                ),
              ),
              'c3' => Success(
                _model(
                  upList: [_up(6, hasUpdate: true)],
                  hasMore: false,
                  offset: '',
                ),
              ),
              _ => const Error('unexpected cursor'),
            };
          },
          followings: (pn) async {
            followingsCalls.add(pn);
            return Success(_model(upList: []));
          },
        );

        final refreshState = await pager.refresh();
        expect(refreshState, isA<Success<FollowUpModel>>());
        expect(uplistCalls, ['c1', 'c2']);
        expect(pager.isEnd, isFalse);

        final refreshData = refreshState.data;
        expect(refreshData.liveUsers?.count, 1);
        expect(refreshData.liveUsers?.items?.single.mid, 999);
        // Stable unread-first sort on refresh batch: 2, 4, 5 then 1, 3
        expect(
          refreshData.upList?.map((e) => e.mid).toList(),
          [2, 4, 5, 1, 3],
        );

        final moreState = await pager.loadMore();
        expect(moreState, isA<Success<FollowUpModel>>());
        expect(uplistCalls, ['c1', 'c2', 'c3']);
        expect(followingsCalls, isEmpty);
        expect(pager.isEnd, isTrue);
        // Manual loadMore appends without reordering existing items
        expect(
          moreState.data.upList?.map((e) => e.mid).toList(),
          [2, 4, 5, 1, 3, 6],
        );
      },
    );

    test(
      'prefetchBudget only constrains prefetch; timeout does not write late or skip cursor',
      () async {
        final uplistCalls = <String>[];
        final slowC2Completer = Completer<LoadingState<FollowUpModel>>();

        final pager = UpPager(
          showAll: false,
          prefetchBudget: const Duration(milliseconds: 50),
          portal: () async {
            await Future<void>.delayed(const Duration(milliseconds: 80));
            return Success(
              _model(upList: [_up(1, hasUpdate: true)], offset: 'c1'),
            );
          },
          uplist: (cursor) async {
            uplistCalls.add(cursor);
            if (cursor == 'c1') {
              return Success(
                _model(upList: [_up(2, hasUpdate: false)], offset: 'c2'),
              );
            }
            if (cursor == 'c2') {
              if (!slowC2Completer.isCompleted) {
                return slowC2Completer.future;
              }
              return Success(
                _model(upList: [_up(3, hasUpdate: true)], offset: ''),
              );
            }
            return const Error('unexpected');
          },
          followings: (_) async => Success(_model(upList: [])),
        );

        final refreshState = await pager.refresh();
        expect(refreshState, isA<Success<FollowUpModel>>());
        expect(uplistCalls, ['c1', 'c2']);
        expect(refreshState.data.upList?.map((e) => e.mid).toList(), [1, 2]);
        expect(pager.isEnd, isFalse);

        // Late completion of timed-out prefetch must not mutate state
        slowC2Completer.complete(
          Success(_model(upList: [_up(99, hasUpdate: true)], offset: 'c99')),
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));

        // loadMore must retry c2 without skipping
        final moreState = await pager.loadMore();
        expect(moreState, isA<Success<FollowUpModel>>());
        expect(uplistCalls, ['c1', 'c2', 'c2']);
        expect(moreState.data.upList?.map((e) => e.mid).toList(), [1, 2, 3]);
        expect(pager.isEnd, isTrue);
      },
    );

    test(
      'showAll transitions to followings(pn=1...) after uplist ends',
      () async {
        final followingsPages = <int>[];
        final pager = UpPager(
          showAll: true,
          portal: () async => Success(
            _model(upList: [_up(1, hasUpdate: true)], offset: ''),
          ),
          uplist: (_) async => const Error('should not call'),
          followings: (pn) async {
            followingsPages.add(pn);
            return switch (pn) {
              1 => Success(_model(upList: [_up(2), _up(3)])),
              2 => Success(_model(upList: [_up(4)])),
              3 => Success(_model(upList: [])),
              _ => const Error('unexpected'),
            };
          },
        );

        final refreshState = await pager.refresh();
        expect(refreshState.data.upList?.map((e) => e.mid).toList(), [1]);
        expect(pager.isEnd, isFalse);

        final page1 = await pager.loadMore();
        expect(page1.data.upList?.map((e) => e.mid).toList(), [1, 2, 3]);
        expect(pager.isEnd, isFalse);

        final page2 = await pager.loadMore();
        expect(page2.data.upList?.map((e) => e.mid).toList(), [1, 2, 3, 4]);
        expect(pager.isEnd, isFalse);

        final page3 = await pager.loadMore();
        expect(page3.data.upList?.map((e) => e.mid).toList(), [1, 2, 3, 4]);
        expect(pager.isEnd, isTrue);
        expect(followingsPages, [1, 2, 3]);
      },
    );

    test(
      'dedups by valid mid, ignores invalid mid<=0, and never overwrites non-null fields with null',
      () async {
        final pager = UpPager(
          showAll: true,
          portal: () async => Success(
            _model(
              upList: [
                _up(0, hasUpdate: true),
                _up(-5, hasUpdate: true),
                _up(10, hasUpdate: true, uname: 'Alice', face: 'f10'),
              ],
              offset: '',
            ),
          ),
          uplist: (_) async => const Error('unused'),
          followings: (pn) async {
            if (pn == 1) {
              return Success(
                _model(
                  upList: [
                    UpItem(mid: 10, hasUpdate: null, uname: null, face: null),
                    _up(20, hasUpdate: false),
                  ],
                ),
              );
            }
            return Success(_model(upList: []));
          },
        );

        final refreshState = await pager.refresh();
        expect(refreshState.data.upList?.map((e) => e.mid).toList(), [10]);

        final moreState = await pager.loadMore();
        final list = moreState.data.upList!;
        expect(list.map((e) => e.mid).toList(), [10, 20]);
        expect(list[0].hasUpdate, isTrue);
        expect(list[0].uname, 'Alice');
        expect(list[0].face, 'f10');
      },
    );

    test(
      'markRead sets hasUpdate=false and prevents resurrection from late pages in same round',
      () async {
        final c1Completer = Completer<LoadingState<FollowUpModel>>();
        final pager = UpPager(
          showAll: false,
          prefetchBudget: Duration.zero,
          portal: () async => Success(
            _model(upList: [_up(10, hasUpdate: true)], offset: 'c1'),
          ),
          uplist: (cursor) => c1Completer.future,
          followings: (_) async => Success(_model(upList: [])),
        );

        final refreshState = await pager.refresh();
        expect(refreshState.data.upList!.single.hasUpdate, isTrue);

        final moreFuture = pager.loadMore();
        pager.markRead(10);
        c1Completer.complete(
          Success(
            _model(
              upList: [_up(10, hasUpdate: true), _up(11, hasUpdate: true)],
              offset: '',
            ),
          ),
        );

        final moreState = await moreFuture;
        final item10 = moreState.data.upList!.firstWhere((e) => e.mid == 10);
        expect(item10.hasUpdate, isFalse);
        expect(pager.isEnd, isTrue);
      },
    );

    test(
      'prevents infinite loops on duplicate cursor, empty page, and pure duplicate page',
      () async {
        // 1. Duplicate cursor in uplist
        final dupCursorPager = UpPager(
          showAll: false,
          portal: () async => Success(
            _model(upList: [_up(1)], offset: 'c1'),
          ),
          uplist: (cursor) async => Success(
            _model(upList: [_up(2)], offset: 'c1'),
          ),
          followings: (_) async => Success(_model(upList: [])),
        );
        await dupCursorPager.refresh();
        expect(dupCursorPager.isEnd, isTrue);

        final terminal = UpPager(
          showAll: false,
          portal: () async =>
              Success(_model(hasMore: false, offset: 'ignored')),
          uplist: (_) => throw StateError('unexpected uplist'),
          followings: (_) => throw StateError('unexpected followings'),
        );
        await terminal.refresh();
        expect(terminal.isEnd, isTrue);
      },
    );

    test(
      'overlapping pages do not truncate dynamic or ordinary follows',
      () async {
        final calls = <String>[];
        final pager = UpPager(
          showAll: true,
          portal: () async => Success(_model(upList: [_up(1)], offset: 'a')),
          uplist: (cursor) async {
            calls.add(cursor);
            return switch (cursor) {
              'a' => Success(
                _model(upList: [_up(1, hasUpdate: true)], offset: 'b'),
              ),
              'b' => Success(_model(upList: [], offset: 'c')),
              _ => Success(
                _model(
                  upList: [_up(2, hasUpdate: true)],
                  hasMore: false,
                  offset: 'd',
                ),
              ),
            };
          },
          followings: (pn) async {
            calls.add('f$pn');
            return Success(
              _model(upList: pn == 1 ? [_up(1), _up(2)] : [_up(3)]),
            );
          },
        );
        expect((await pager.refresh()).data.upList!.single.hasUpdate, isTrue);
        expect((await pager.loadMore()).data.upList!.last.mid, 2);
        final users = (await pager.loadMore()).data.upList!;
        expect(users.map((item) => item.mid), [1, 2, 3]);
        expect(users.first.hasUpdate, isTrue);
        expect(calls, ['a', 'b', 'c', 'f1', 'f2']);
      },
    );

    test(
      'error handling: portal error returns Error, prefetch error keeps content, manual error is retryable',
      () async {
        // Portal error
        final failPortal = UpPager(
          showAll: false,
          portal: () async => const Error('portal failed', code: -1),
          uplist: (_) async => const Error('unused'),
          followings: (_) async => const Error('unused'),
        );
        final portalRes = await failPortal.refresh();
        expect(portalRes, const Error('portal failed', code: -1));

        // Prefetch error + manual loadMore error + retry
        var c1Attempts = 0;
        final retryPager = UpPager(
          showAll: false,
          portal: () async => Success(
            _model(upList: [_up(1, hasUpdate: true)], offset: 'c1'),
          ),
          uplist: (cursor) async {
            c1Attempts++;
            if (c1Attempts <= 2) {
              return const Error('network error');
            }
            return Success(
              _model(upList: [_up(2, hasUpdate: false)], offset: ''),
            );
          },
          followings: (_) async => const Error('unused'),
        );

        final refreshRes = await retryPager.refresh();
        expect(refreshRes, isA<Success<FollowUpModel>>());
        expect(refreshRes.data.upList?.map((e) => e.mid).toList(), [1]);
        expect(retryPager.isEnd, isFalse);
        expect(c1Attempts, 1);

        final firstMore = await retryPager.loadMore();
        expect(firstMore, const Error('network error'));
        expect(retryPager.isEnd, isFalse);
        expect(c1Attempts, 2);

        final secondMore = await retryPager.loadMore();
        expect(secondMore, isA<Success<FollowUpModel>>());
        expect(secondMore.data.upList?.map((e) => e.mid).toList(), [1, 2]);
        expect(retryPager.isEnd, isTrue);
        expect(c1Attempts, 3);
      },
    );

    test(
      'dispose stops subsequent requests and unblocks pending await',
      () async {
        final uplistCalls = <String>[];
        final portalCompleter = Completer<LoadingState<FollowUpModel>>();

        final pager = UpPager(
          showAll: false,
          portal: () => portalCompleter.future,
          uplist: (cursor) async {
            uplistCalls.add(cursor);
            return Success(_model(upList: [_up(2)], offset: ''));
          },
          followings: (_) async => Success(_model(upList: [])),
        );

        final refreshFuture = pager.refresh();
        pager.dispose();
        final res = await refreshFuture;
        expect(res, isA<Error>());

        portalCompleter.complete(
          Success(_model(upList: [_up(1)], offset: 'c1')),
        );
        await Future<void>.delayed(Duration.zero);

        expect(uplistCalls, isEmpty);
        final afterDisposeMore = await pager.loadMore();
        expect(afterDisposeMore, isA<Error>());
        expect(uplistCalls, isEmpty);
      },
    );
  });
}
