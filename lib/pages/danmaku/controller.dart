import 'dart:async';
import 'dart:collection';
import 'dart:io' show File;

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/danmaku/bucket_cursor.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/danmaku_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:path/path.dart' as path;

class PlDanmakuController {
  PlDanmakuController(
    this._cid,
    this._plPlayerController,
    this._isFileSource,
  ) : _mergeDanmaku = _plPlayerController.mergeDanmaku;

  final int _cid;
  final PlPlayerController _plPlayerController;
  final bool _mergeDanmaku;
  final bool _isFileSource;

  late final _isLogin = Accounts.main.isLogin;

  final Map<int, List<DanmakuElem>> _dmSegMap = HashMap();
  final Set<int> _loadingSegments = HashSet();
  final Set<int> _loadedSegments = HashSet();
  final Map<int, int> _retryAfterMillis = HashMap();
  final Stopwatch _requestClock = Stopwatch()..start();
  bool _disposed = false;

  void dispose() {
    _disposed = true;
    _dmSegMap.clear();
    _loadingSegments.clear();
    _loadedSegments.clear();
    _retryAfterMillis.clear();
  }

  void queryDanmaku(int segmentIndex) {
    if (_disposed ||
        _isFileSource ||
        _plPlayerController.isVerificationSession) {
      return;
    }
    final retryAfter = _retryAfterMillis[segmentIndex];
    if (_loadedSegments.contains(segmentIndex) ||
        (retryAfter != null &&
            _requestClock.elapsedMilliseconds < retryAfter) ||
        !_loadingSegments.add(segmentIndex)) {
      return;
    }
    _retryAfterMillis.remove(segmentIndex);
    unawaited(_loadSegment(segmentIndex));
  }

  Future<void> _loadSegment(int segmentIndex) async {
    try {
      final res = await DmGrpc.dmSegMobile(
        cid: _cid,
        segmentIndex: segmentIndex + 1,
      );
      if (_disposed) return;

      if (res case Success(:final response)) {
        if (response.state == 1) {
          _plPlayerController.dmState.add(_cid);
        }
        _storeDanmaku(response.elems);
        _loadedSegments.add(segmentIndex);
      }
    } on Exception {
      // Retry when the player next needs this segment.
    } finally {
      _loadingSegments.remove(segmentIndex);
      if (!_disposed && !_loadedSegments.contains(segmentIndex)) {
        _retryAfterMillis[segmentIndex] =
            _requestClock.elapsedMilliseconds + 1000;
      }
    }
  }

  void _storeDanmaku(List<DanmakuElem> elems) {
    if (elems.isEmpty) return;
    final uniques = HashMap<String, DanmakuElem>();

    final filters = _plPlayerController.filters;
    final shouldFilter = filters.count != 0;
    for (final element in elems) {
      if (_isLogin) {
        element.isSelf = element.midHash == _plPlayerController.midHash;
      }

      if (!element.isSelf) {
        if (_mergeDanmaku) {
          final elem = uniques[element.content];
          if (elem == null) {
            uniques[element.content] = element..count = 1;
          } else {
            elem.count++;
            continue;
          }
        }

        if (shouldFilter && filters.remove(element)) {
          continue;
        }
      }

      final pos = element.progress ~/ DanmakuBucketCursor.bucketMillis;
      (_dmSegMap[pos] ??= []).add(element);
    }
  }

  /// Null means pending. An empty list means the bucket has loaded.
  List<DanmakuElem>? getDanmakuBucket(int bucket) {
    if (_isFileSource) {
      initFileDmIfNeeded();
      if (!_fileDmLoaded) return null;
    } else {
      final segmentIndex = DmUtils.calcSegment(
        bucket * DanmakuBucketCursor.bucketMillis,
      );
      if (!_loadedSegments.contains(segmentIndex)) {
        queryDanmaku(segmentIndex);
        return null;
      }
    }
    return _dmSegMap[bucket] ?? const [];
  }

  bool _fileDmStarted = false;
  bool _fileDmLoaded = false;

  void initFileDmIfNeeded() {
    if (_disposed || _fileDmStarted) return;
    _fileDmStarted = true;
    _initFileDm();
  }

  @pragma('vm:notify-debugger-on-exception')
  Future<void> _initFileDm() async {
    try {
      final file = File(
        path.join(
          (_plPlayerController.dataSource as FileSource).dir,
          PathUtils.danmakuName,
        ),
      );
      if (!file.existsSync()) return;
      final bytes = await file.readAsBytes();
      if (_disposed || bytes.isEmpty) return;
      final elem = DmSegMobileReply.fromBuffer(bytes).elems;
      _storeDanmaku(elem);
    } catch (_) {
      if (!_disposed) Utils.reportError('读取本地弹幕失败');
    } finally {
      _fileDmLoaded = true;
    }
  }
}
