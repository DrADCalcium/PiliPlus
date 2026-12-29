import 'dart:async' show Timer, StreamSubscription;
import 'dart:convert' show jsonDecode;
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/dialog/report.dart';
import 'package:PiliPlus/common/widgets/flutter/text_field/controller.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/live.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/super_chat_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models_new/live/live_danmaku/danmaku_msg.dart';
import 'package:PiliPlus/models_new/live/live_danmaku/live_emote.dart';
import 'package:PiliPlus/models_new/live/live_dm_info/data.dart';
import 'package:PiliPlus/models_new/live/live_info_by_user/medal.dart';
import 'package:PiliPlus/models_new/live/live_medal_wall/uinfo_medal.dart';
import 'package:PiliPlus/models_new/live/live_room_info_h5/data.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/codec.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/stream.dart';
import 'package:PiliPlus/models_new/live/live_superchat/item.dart';
import 'package:PiliPlus/models_new/live/live_trace/data.dart';
import 'package:PiliPlus/pages/common/publish/publish_route.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/fans_medal/controller.dart';
import 'package:PiliPlus/pages/live_room/live_hls.dart';
import 'package:PiliPlus/pages/live_room/send_danmaku/view.dart';
import 'package:PiliPlus/pages/video/widgets/header_control.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/options.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/utils/danmaku_options.dart';
import 'package:PiliPlus/services/logger.dart' show logger;
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/tcp/live.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/danmaku_utils.dart';
import 'package:PiliPlus/utils/desktop/player_ime.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/extension/iterable_ext.dart';
import 'package:PiliPlus/utils/extension/rx_ext.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:collection/collection.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kReleaseMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

part 'package:PiliPlus/pages/live_room/controller_mixin/block.dart';
part 'package:PiliPlus/pages/live_room/controller_mixin/data.dart';
part 'package:PiliPlus/pages/live_room/controller_mixin/dm.dart';
part 'package:PiliPlus/pages/live_room/controller_mixin/dm_stream.dart';
part 'package:PiliPlus/pages/live_room/controller_mixin/dm_trim.dart';
part 'package:PiliPlus/pages/live_room/controller_mixin/like.dart';
part 'package:PiliPlus/pages/live_room/controller_mixin/medal.dart';
part 'package:PiliPlus/pages/live_room/controller_mixin/sc.dart';
part 'package:PiliPlus/pages/live_room/controller_mixin/size.dart';
part 'package:PiliPlus/pages/live_room/controller_mixin/time.dart';
part 'package:PiliPlus/pages/live_room/controller_mixin/trace.dart';

const int _kMaxChatCount = 500;
const int _kTrimCount = _kMaxChatCount + 50;
const int _kSafeTrimIndex = 200;

class LiveRoomController extends GetxController
    with
        _LiveDataMixin,
        _LiveSCMixin,
        _LiveTimeMixin,
        _LiveTraceMixin,
        _LiveMedalMixin,
        _LiveBlockMixin,
        _LiveDMMixin,
        _LiveDMTrimMixin,
        _LiveDMStreamMixin,
        _LiveSizeMixin,
        _LiveLikeMixin {
  LiveRoomController(this.heroTag);
  final String heroTag;

  @override
  int roomId = Get.arguments;
  @override
  final plPlayerController = PlPlayerController.getInstance(isLive: true);
  final playbackError = RxnString();
  bool _hidden = false;

  final isReconnecting = false.obs;
  StreamSubscription<dynamic>? _liveCompletedSub;
  StreamSubscription<dynamic>? _livePlayingSub;
  Timer? _liveReconnectTimer;
  Timer? _liveReconnectStableTimer;
  int _liveReconnectGeneration = 0;
  int _liveQueryGeneration = 0;
  int _liveOpenToken = 0;
  int _liveReconnectAttempts = 0;
  bool _liveReconnectPending = false;
  bool _liveReconnectFailureDuringPending = false;
  bool _liveReconnectExhaustedNotified = false;
  bool _streamReady = false;
  String? _liveHlsHost;

  bool get _ownsLivePlayer =>
      !avPlayerOnly || PlPlayerController.playOwner?.tag == heroTag;

  bool _isLiveQueryValid(int token) =>
      !isClosed && !_hidden && token == _liveQueryGeneration;

  bool _isLiveOpenValid(int openToken, int queryToken) =>
      _isLiveQueryValid(queryToken) &&
      openToken == _liveOpenToken &&
      _ownsLivePlayer;

  void hideLivePlayer() {
    if (!avPlayerOnly || _hidden) return;
    _hidden = true;
    _cancelLiveReconnect();
    _stopSizeSub();
    plPlayerController
      ..clearIosPipHandlers(videoOwner)
      ..cancelOpening(videoOwner);
  }

  Future<void> restoreLivePlayer() {
    if (isClosed) return Future.value();
    _hidden = false;
    return queryLiveUrl(autoplay: isPlaying ?? true);
  }

  void startService({bool startDM = true}) {
    _startLiveTimeTimer();
    _startLiveTraceTimer();
    if (startDM) startLiveMsgStream();
  }

  void stopService({bool stopDM = true}) {
    _stopLiveTimeTimer();
    _stopLiveTraceTimer();
    if (stopDM) stopLiveMsgStream();
  }

  @override
  void onInit() {
    super.onInit();
    Future.wait(
      [queryLiveUrl(autoFullScreenFlag: true), queryLiveInfoH5()],
    ).whenComplete(_initLiveTraceIfNeeded);
    if (heartbeat.isLogin && !Pref.historyPause) {
      VideoHttp.roomEntryAction(roomId: roomId);
    }
  }

  Future<void>? playerInit({
    bool autoplay = true,
    bool autoFullScreenFlag = false,
  }) {
    if (isClosed || videoUrl == null) {
      return null;
    }
    _cancelLiveReconnect();
    final queryToken = _liveQueryGeneration;
    final result = _openLivePlayer(
      autoplay: autoplay,
      autoFullScreenFlag: autoFullScreenFlag,
      queryToken: queryToken,
    );
    return result?.then<void>((_) {});
  }

  Future<bool>? _openLivePlayer({
    required bool autoplay,
    required bool autoFullScreenFlag,
    required int queryToken,
  }) {
    final url = videoUrl;
    if (!_isLiveQueryValid(queryToken) || !_ownsLivePlayer || url == null) {
      return null;
    }
    final openToken = ++_liveOpenToken;
    var initialized = false;
    if (avPlayerOnly) {
      playbackError.value = null;
      _startSizeSub();
    }
    final future = plPlayerController.setDataSource(
      NetworkSource(
        videoSource: url,
        audioSource: null,
        onRecoveryFailure: (_, _) {
          if (!_isLiveOpenValid(openToken, queryToken)) return;
          _scheduleLiveReconnect();
        },
      ),
      videoOwner: avPlayerOnly ? videoOwner : null,
      isLive: true,
      autoplay: autoplay,
      isVertical: isPortrait.value,
      autoFullScreenFlag: autoFullScreenFlag,
      onInit: () {
        if (!_isLiveOpenValid(openToken, queryToken)) return;
        initialized = true;
      },
    );
    return future.then<bool>(
      (_) {
        if (!_isLiveOpenValid(openToken, queryToken) || !initialized) {
          return false;
        }
        if (!avPlayerOnly) _startSizeSub();
        _watchLiveRecovery(openToken, queryToken);
        return true;
      },
      onError: (Object _, StackTrace _) {
        if (avPlayerOnly && _isLiveOpenValid(openToken, queryToken)) {
          _scheduleLiveReconnect();
        }
        return false;
      },
    );
  }

  Future<void> queryLiveUrl({
    bool autoFullScreenFlag = false,
    bool? autoplay,
  }) async {
    if (isClosed || _hidden) return;
    _cancelLiveReconnect();
    if (avPlayerOnly) playbackError.value = null;
    final queryToken = _liveQueryGeneration;
    if (currentQn.value == null) {
      final isWifi = await ConnectivityUtils.isWiFi;
      if (!_isLiveQueryValid(queryToken)) return;
      currentQn.value = .fromCode(
        isWifi ? Pref.liveQuality : Pref.liveQualityCellular,
      );
    }
    if (!_isLiveQueryValid(queryToken)) return;
    try {
      await _fetchLiveUrl(
        silent: false,
        autoplay: autoplay,
        autoFullScreenFlag: autoFullScreenFlag,
        queryToken: queryToken,
      );
    } catch (_) {
      if (_isLiveQueryValid(queryToken)) {
        _liveError('获取直播信息失败，请稍后重试');
      }
    }
  }

  Future<bool> _fetchLiveUrl({
    required bool silent,
    bool? autoplay,
    required bool autoFullScreenFlag,
    required int queryToken,
  }) async {
    if (!_isLiveQueryValid(queryToken)) return false;
    final requested = currentQn.value!;
    final res = await LiveHttp.liveRoomInfo(
      roomId: roomId,
      qn: requested.code,
      onlyAudio: plPlayerController.onlyPlayAudio.value,
      hlsOnly: avPlayerOnly,
    );
    if (!_isLiveQueryValid(queryToken) || !_ownsLivePlayer) return false;
    if (res case Success(:final response)) {
      if (response.liveStatus != 1) {
        if (!silent || avPlayerOnly) _liveError('当前直播间未开播');
        return false;
      }
      final playurl = response.playurlInfo?.playurl;
      if (playurl == null) {
        if (!silent || avPlayerOnly) _liveError('无法获取播放地址');
        return false;
      }
      final available = avPlayerOnly
          ? liveHlsStreams(
              playurl.stream,
              requested: requested,
              cdn: _liveHlsHost ?? VideoUtils.liveCdnUrl,
            )
          : playurl.stream;
      if (avPlayerOnly && available.isEmpty) {
        _liveError('当前直播间没有可用的 HTTPS HLS 播放地址');
        return false;
      }

      // uid
      ruid = response.uid;

      // roomId
      if (response.roomId case final roomId?) {
        this.roomId = roomId;
      }

      // live time
      liveTime.value = response.liveTime;
      _startLiveTimeTimer();

      ({String? protocol, String? format, String? codec, int urlIndex})?
      previous;
      if (_streamReady) {
        try {
          final s = stream.getOrFirst(streamIndex);
          final f = s.format.getOrFirst(formatIndex);
          final c = f.codec.getOrFirst(codecIndex);
          previous = (
            protocol: s.protocolName,
            format: f.formatName,
            codec: c.codecName,
            // HLS addresses can be reordered on renewal. The matching
            // signed host was already moved to the front above.
            urlIndex: avPlayerOnly ? 0 : liveUrlIndex,
          );
        } catch (_) {}
      }
      isPortrait.value = response.isPortrait ?? false;
      stream = available;
      _streamReady = true;
      _initStreamIndex(preferred: previous);
      if (avPlayerOnly) {
        final actual =
            stream[streamIndex].format[formatIndex].codec[codecIndex].currentQn;
        if (actual != requested) {
          if (silent) {
            _liveError('当前 HLS 线路无法恢复${requested.desc}画质');
            return false;
          }
          SmartDialog.showToast('当前 HLS 线路返回的画质为${actual.desc}');
        }
      }
      var opened = false;
      final openFuture = _openLiveUrl(
        autoplay: autoplay,
        streamIndex: streamIndex,
        formatIndex: formatIndex,
        codecIndex: codecIndex,
        liveUrlIndex: liveUrlIndex,
        autoFullScreenFlag: autoFullScreenFlag,
        queryToken: queryToken,
      );
      await Future.wait<void>([
        if (openFuture != null)
          openFuture.then<void>((value) {
            opened = value;
          }),
        if (!isLoaded.value && isMainLogin) _fetchBlockRules(),
      ]);
      if (!_isLiveQueryValid(queryToken)) return false;
      isLoaded.value = true;
      return opened;
    } else {
      if (!silent) _liveError('获取直播信息失败，请稍后重试');
      return false;
    }
  }

  late List<Stream> stream;
  int streamIndex = 0;
  int formatIndex = 0;
  int codecIndex = 0;
  int liveUrlIndex = 0;

  bool _selectStreamIndex(
    String? protocolName,
    String? formatName,
    String? codecName, {
    int urlIndex = 0,
  }) {
    if (protocolName == null || formatName == null || codecName == null) {
      return false;
    }
    for (var (i, s) in stream.indexed) {
      if (s.protocolName == protocolName) {
        for (var (j, f) in s.format.indexed) {
          if (f.formatName == formatName) {
            for (var (k, c) in f.codec.indexed) {
              if (c.codecName == codecName) {
                streamIndex = i;
                formatIndex = j;
                codecIndex = k;
                final maxUrlIndex = c.urlInfo.isEmpty
                    ? 0
                    : c.urlInfo.length - 1;
                liveUrlIndex = urlIndex.clamp(0, maxUrlIndex);
                return true;
              }
            }
          }
        }
      }
    }
    return false;
  }

  void _initStreamIndex({
    ({String? protocol, String? format, String? codec, int urlIndex})?
    preferred,
  }) {
    streamIndex = 0;
    formatIndex = 0;
    codecIndex = 0;
    liveUrlIndex = 0;
    if (preferred != null &&
        _selectStreamIndex(
          preferred.protocol,
          preferred.format,
          preferred.codec,
          urlIndex: preferred.urlIndex,
        )) {
      return;
    }
    final pref = Pref.liveStream;
    if (pref != null) {
      try {
        _selectStreamIndex(pref[0], pref[1], pref[2]);
      } catch (_) {}
    }
  }

  Future<void>? initLiveUrl({
    int streamIndex = 0,
    int formatIndex = 0,
    int codecIndex = 0,
    int liveUrlIndex = 0,
    bool fromReconnect = false,
  }) {
    if (isClosed) return null;
    if (!fromReconnect) {
      _cancelLiveReconnect();
    }
    final queryToken = _liveQueryGeneration;
    final result = _openLiveUrl(
      streamIndex: streamIndex,
      formatIndex: formatIndex,
      codecIndex: codecIndex,
      liveUrlIndex: liveUrlIndex,
      autoFullScreenFlag: false,
      queryToken: queryToken,
    );
    return result?.then<void>((_) {});
  }

  Future<bool>? _openLiveUrl({
    bool? autoplay,
    required int streamIndex,
    required int formatIndex,
    required int codecIndex,
    required int liveUrlIndex,
    required bool autoFullScreenFlag,
    required int queryToken,
  }) {
    if (!_isLiveQueryValid(queryToken)) return null;
    this.streamIndex = streamIndex;
    this.formatIndex = formatIndex;
    this.codecIndex = codecIndex;
    this.liveUrlIndex = liveUrlIndex;

    final CodecItem item = stream
        .getOrFirst(streamIndex)
        .format
        .getOrFirst(formatIndex)
        .codec
        .getOrFirst(codecIndex);
    acceptQnList = item.acceptQn;
    // 以服务端返回的码率为准
    currentQn.value = item.currentQn;
    if (avPlayerOnly) {
      final route = item.urlInfo.getOrFirst(liveUrlIndex);
      _liveHlsHost = route.host;
      videoUrl = liveHlsUrl(item, route);
    } else {
      videoUrl = VideoUtils.getLiveCdnUrl(item, index: liveUrlIndex);
    }
    // Resolve after fetching the new URL. A pause during a manual quality
    // switch or the reconnect timer must take precedence over the old state.
    return _openLivePlayer(
      autoplay: autoplay ?? plPlayerController.iosPlaybackIntentFor(videoOwner) ?? true,
      autoFullScreenFlag: autoFullScreenFlag,
      queryToken: queryToken,
    );
  }

  void _watchLiveRecovery(int openToken, int queryToken) {
    _stopLiveRecoveryWatch();
    if (!_isLiveOpenValid(openToken, queryToken)) return;
    final system = plPlayerController.systemFor(videoOwner);
    final player = avPlayerOnly
        ? null
        : plPlayerController.videoPlayerController;
    bool active() =>
        _isLiveOpenValid(openToken, queryToken) &&
        (avPlayerOnly
            ? system != null &&
                  !system.released &&
                  identical(system, plPlayerController.systemFor(videoOwner))
            : identical(player, plPlayerController.videoPlayerController));
    void armStableTimer() {
      if (_liveReconnectStableTimer != null || !active()) return;
      _liveReconnectStableTimer = Timer(const Duration(seconds: 8), () {
        _liveReconnectStableTimer = null;
        if (!active() || _liveReconnectPending) return;
        _liveReconnectAttempts = 0;
        _liveReconnectExhaustedNotified = false;
      });
    }

    void cancelStableTimer() {
      _liveReconnectStableTimer?.cancel();
      _liveReconnectStableTimer = null;
    }

    void onPlaying(bool playing) {
      if (!active()) return;
      if (playing) {
        armStableTimer();
      } else {
        cancelStableTimer();
      }
    }

    if (avPlayerOnly) {
      if (system == null || !active()) return;
      // The controller releases the failed session before delivering
      // onRecoveryFailure. Do not issue a second retry on the error event.
      _livePlayingSub = system.changes.listen((event) {
        if (!active()) return;
        if (event == 'completed') {
          _scheduleLiveReconnect();
        } else if (event == 'playing' || event == 'buffering') {
          onPlaying(system.state.playing && !system.state.buffering);
        }
      });
      if (system.state.completed) {
        _scheduleLiveReconnect();
      } else {
        onPlaying(system.state.playing && !system.state.buffering);
      }
      return;
    }
    if (player == null) return;
    _liveCompletedSub = player.stream.completed.listen((completed) {
      if (completed && active()) _scheduleLiveReconnect();
    });
    _livePlayingSub = player.stream.playing.listen(onPlaying);
    onPlaying(player.state.playing);
  }

  void _stopLiveRecoveryWatch() {
    _liveCompletedSub?.cancel();
    _liveCompletedSub = null;
    _livePlayingSub?.cancel();
    _livePlayingSub = null;
    _liveReconnectStableTimer?.cancel();
    _liveReconnectStableTimer = null;
  }

  void _cancelLiveReconnect() {
    ++_liveReconnectGeneration;
    ++_liveQueryGeneration;
    _liveReconnectTimer?.cancel();
    _liveReconnectTimer = null;
    _liveReconnectPending = false;
    _liveReconnectFailureDuringPending = false;
    _liveReconnectExhaustedNotified = false;
    if (avPlayerOnly) _liveReconnectAttempts = 0;
    _stopLiveRecoveryWatch();
    if (!isClosed) isReconnecting.value = false;
  }

  void _notifyLiveReconnectExhausted() {
    if (isClosed) return;
    ++_liveQueryGeneration;
    _liveReconnectTimer?.cancel();
    _liveReconnectTimer = null;
    _liveReconnectPending = false;
    _liveReconnectFailureDuringPending = false;
    isReconnecting.value = false;
    _stopLiveRecoveryWatch();
    if (_liveReconnectExhaustedNotified) return;
    _liveReconnectExhaustedNotified = true;
    if (avPlayerOnly) {
      _liveError(playbackError.value ?? '直播连接中断，自动重连失败');
      return;
    }
    SmartDialog.showToast('直播连接中断，自动重连已达到上限，请手动刷新');
  }

  void _scheduleLiveReconnect() {
    if (isClosed) return;
    if (_liveReconnectPending) {
      _liveReconnectFailureDuringPending = true;
      _stopLiveRecoveryWatch();
      return;
    }
    if (_liveReconnectAttempts >= 1) {
      _notifyLiveReconnectExhausted();
      return;
    }
    _liveReconnectPending = true;
    _liveReconnectFailureDuringPending = false;
    _stopLiveRecoveryWatch();
    isReconnecting.value = true;
    final generation = ++_liveReconnectGeneration;
    final queryToken = ++_liveQueryGeneration;
    _liveReconnectTimer?.cancel();
    _liveReconnectTimer = Timer(const Duration(milliseconds: 600), () async {
      _liveReconnectTimer = null;
      if (isClosed || generation != _liveReconnectGeneration) return;
      _liveReconnectAttempts++;
      var ok = false;
      try {
        ok = await _fetchLiveUrl(
          silent: true,
          autoFullScreenFlag: false,
          queryToken: queryToken,
        );
      } catch (_) {
        ok = false;
      }
      if (isClosed ||
          generation != _liveReconnectGeneration ||
          !_isLiveQueryValid(queryToken)) {
        return;
      }
      final failedDuringPending = _liveReconnectFailureDuringPending;
      _liveReconnectFailureDuringPending = false;
      _liveReconnectPending = false;
      isReconnecting.value = false;
      if (!ok || failedDuringPending) {
        _notifyLiveReconnectExhausted();
      }
    });
  }

  Future<void> queryLiveInfoH5() async {
    final res = await LiveHttp.liveRoomInfoH5(roomId: roomId);
    if (isClosed) return;
    if (res case Success(:final response)) {
      roomInfoH5.value = response;
      title.value = response.roomInfo?.title ?? '';
      watchedShow.value = response.watchedShow?.textLarge;
      if (!_hidden && _ownsLivePlayer) {
        videoPlayerServiceHandler?.onVideoDetailChange(
          response,
          roomId,
          heroTag,
        );
      }
    } else {
      SmartDialog.showToast('获取直播间信息失败，请稍后重试');
    }
  }

  void _liveError(String title) {
    if (avPlayerOnly) {
      playbackError.value = title;
      plPlayerController.cancelOpening(videoOwner);
      return;
    }
    showDialog(
      context: Get.context!,
      builder: (_) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: Get.back,
            child: Text(
              '关闭',
              style: TextStyle(color: ThemeUtils.theme.colorScheme.outline),
            ),
          ),
          TextButton(
            onPressed: () {
              if (plPlayerController.isDesktopPip) {
                plPlayerController.exitDesktopPip();
              }
              Get
                ..back()
                ..back();
            },
            child: const Text('退出'),
          ),
        ],
      ),
    );
  }

  @override
  void onClose() {
    hideLivePlayer();
    _cancelLiveReconnect();
    stopService();
    _stopLiveRecoveryWatch();
    super.onClose();
  }

  // 修改画质
  Future<void>? changeQn(LiveQuality qn) {
    if (currentQn.value == qn) {
      return null;
    }
    currentQn.value = qn;
    return queryLiveUrl();
  }

  void toastNotLogin() {
    SmartDialog.showToast('账号未登录');
  }

  Future<void> Function(bool fromEmote)? iosCompose;

  void onSendDanmaku([bool fromEmote = false, bool fromPlayer = false]) {
    if (kReleaseMode && !isMainLogin) {
      toastNotLogin();
      return;
    }
    getUserMedal();
    if (iosCompose case final compose?
        when fromPlayer || plPlayerController.isFullScreen.value) {
      compose(fromEmote);
      return;
    }
    Get.key.currentState!.push(
      PublishRoute(
        settings: const DanmakuRouteSettings(),
        barrierColor: Colors.transparent,
        pageBuilder: (context, animation, secondaryAnimation) {
          return Theme(
            data: ThemeUtils.darkTheme,
            child: LiveSendDmPanel(
              liveRoomController: this,
              items: savedDanmaku,
              autofocus: !fromEmote,
              panelType: fromEmote ? .emoji : .none,
              onSave: (msg) {
                if (msg.isEmpty) {
                  savedDanmaku?.clear();
                  savedDanmaku = null;
                } else {
                  savedDanmaku = msg.toList();
                }
              },
            ),
          );
        },
        transitionDuration: fromEmote
            ? const Duration(milliseconds: 400)
            : PlatformUtils.isDesktop
            ? const Duration(milliseconds: 350)
            : const Duration(milliseconds: 400),
      ),
    );
  }

  void onAtUser(DanmakuMsg item) {
    savedDanmaku = [
      RichTextItem.fromStart(
        '@${item.name} ',
        rawText: item.extra.mid.toString(),
        type: .at,
        id: item.extra.id.toString(),
      ),
    ];
    onSendDanmaku();
  }

  void reportSC(
    SuperChatItem item, {
    Future<void> Function(OnReport send)? present,
  }) {
    if (!isMainLogin) {
      toastNotLogin();
      return;
    }
    Future<LoadingState> send(int reason, String? description, bool ban) =>
        LiveHttp.superChatReport(
          id: item.id,
          roomId: roomId,
          uid: item.uid,
          msg: item.message,
          reason: ReportOptions.liveDanmakuReport['']![reason]!,
          ts: item.ts,
          token: item.token,
        );

    if (present != null) {
      present(send);
      return;
    }
    autoWrapReportDialog(
      Get.context!,
      ReportOptions.liveDanmakuReport,
      send,
      withContent: ReportOptions.liveDanmakuReportCheck,
      contentRequired: ReportOptions.liveDanmakuReportCheck,
    );
  }

  void toggleDanmaku() {
    final newVal = !plPlayerController.enableShowLiveDanmaku.rawValue;
    plPlayerController.enableShowLiveDanmaku.value = newVal;
    if (!plPlayerController.tempPlayerConf) {
      GStorage.setting.put(
        SettingBoxKey.enableShowLiveDanmaku,
        newVal,
      );
    }
  }
}
