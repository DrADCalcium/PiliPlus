import 'dart:async';
import 'dart:convert' show utf8, jsonDecode;
import 'dart:io' show Platform, File;
import 'dart:math' show min;
import 'dart:ui';

import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/common/widgets/scaffold/mini_scaffold.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pbenum.dart'
    show PlaylistSource;
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/download/bili_download_media_file_info.dart';
import 'package:PiliPlus/models_new/download/offline_media_probe.dart';
import 'package:PiliPlus/models_new/media_list/media_list.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart' as ugc;
import 'package:PiliPlus/models_new/video/video_pbp/data.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/models_new/video/video_stein_edgeinfo/choice.dart';
import 'package:PiliPlus/models_new/video/video_stein_edgeinfo/data.dart';
import 'package:PiliPlus/models_new/video/video_shot/data.dart';
import 'package:PiliPlus/pages/audio/view.dart';
import 'package:PiliPlus/pages/common/publish/publish_route.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/pages/video/post_panel/preview.dart';
import 'package:PiliPlus/pages/video/download_panel/view.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/medialist/view.dart';
import 'package:PiliPlus/pages/video/note/view.dart';
import 'package:PiliPlus/pages/video/post_panel/view.dart';
import 'package:PiliPlus/pages/video/send_danmaku/view.dart';
import 'package:PiliPlus/pages/video/widgets/header_control.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/backend_feature_bounds.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/diagnostics_sanitizer.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dv_probe.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dynamic_range_mode.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_report.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/recovery_ledger.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/system_hdr.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/options.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/verification_matrix.dart';
import 'package:PiliPlus/plugin/pl_player/models/dash_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_system_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/subtitle_clock.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_player.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/desktop/player_ime.dart';
import 'package:PiliPlus/utils/extension/nested_scroll_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/reply_scheme_helper.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart' show Options;
import 'package:extended_nested_scroll_view/extended_nested_scroll_view.dart'
    show ExtendedNestedScrollViewState;
import 'package:flutter/foundation.dart'
    show ValueChanged, kDebugMode, compute;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' hide Subtitle;
import 'package:path/path.dart' as path;

typedef SubtitleData = ({bool isData, String id});

class _TrackStateSnapshot {
  const _TrackStateSnapshot({
    required this.playbackId,
    required this.currentVideoQa,
    required this.cacheVideoQa,
    required this.requestedVideoQa,
    required this.playedVideoQa,
    required this.manualVideoQa,
    required this.selection,
    required this.selectionCapabilities,
    required this.firstVideo,
    required this.videoUrl,
    required this.audioUrl,
    required this.audioQa,
    required this.decodeFormats,
    required this.hdr125Attempted,
    required this.hdrFallbackLatched,
    required this.hdrFallback125Tried,
    required this.hdrFallbackSdrTried,
    required this.hdrRecoveryUsed,
    required this.hdrRecovering,
    required this.playbackIntent,
    required this.playbackStarted,
    required this.autoPlay,
    required this.videoState,
    required this.playedTime,
    required this.defaultST,
  });

  final int playbackId;
  final VideoQuality? currentVideoQa;
  final int? cacheVideoQa;
  final int? requestedVideoQa;
  final VideoQuality? playedVideoQa;
  final bool manualVideoQa;
  final TrackSelection? selection;
  final PlaybackCapabilities? selectionCapabilities;
  final VideoItem firstVideo;
  final String? videoUrl;
  final String? audioUrl;
  final AudioQuality? audioQa;
  final VideoDecodeFormatType decodeFormats;
  final bool hdr125Attempted;
  final bool hdrFallbackLatched;
  final bool hdrFallback125Tried;
  final bool hdrFallbackSdrTried;
  final bool hdrRecoveryUsed;
  final bool hdrRecovering;
  final bool playbackIntent;
  final bool playbackStarted;
  final bool autoPlay;
  final bool videoState;
  final Duration? playedTime;
  final Duration? defaultST;
}

class _IosRecoveryAttempt {
  const _IosRecoveryAttempt({
    required this.selection,
    required this.playback,
    required this.videoSource,
    required this.audioSource,
    required this.dash,
    required this.colorProcessing,
    required this.label,
    this.audioTrack,
    this.backupUrls = const [],
    this.addressIndex = 0,
  });

  final TrackSelection selection;
  final PlaybackCandidate playback;
  final String videoSource;
  final String? audioSource;
  final DashSource? dash;
  final String colorProcessing;
  final String label;

  /// 原音轨组合快照，用于严格核对刷新结果，避免沿用已过期或混入其他音轨。
  final DashTrackSource? audioTrack;

  /// 同轨备用地址，索引 0 表示当前主地址；只用于 mpv 直接取流失败时的
  /// 一次备用切换，系统路线继续复用 [DashTransport] 自己的预算。
  final List<String> backupUrls;
  final int addressIndex;

  bool get isSystemRoute =>
      playback.output == VideoOutputKind.avPlayerLayer;

  bool get hasNextBackup =>
      !isSystemRoute && addressIndex < backupUrls.length;

  _IosRecoveryAttempt withAddress({
    required String videoSource,
    required String? audioSource,
    required int addressIndex,
    List<String>? backupUrls,
  }) => _IosRecoveryAttempt(
    selection: selection,
    playback: playback,
    videoSource: videoSource,
    audioSource: audioSource,
    dash: dash,
    colorProcessing: colorProcessing,
    label: label,
    audioTrack: audioTrack,
    backupUrls: backupUrls ?? this.backupUrls,
    addressIndex: addressIndex,
  );
}

class _DashRenewedTracks {
  const _DashRenewedTracks({required this.video, required this.audio});

  final DashTrackSource video;
  final DashTrackSource audio;
}

class _DashRenewalState {
  Future<_DashRenewedTracks>? future;
  _DashRenewedTracks? result;
}

class _IosRecoveryContext {
  _IosRecoveryContext({
    required this.cid,
    required this.aid,
    required this.bvid,
    required this.epId,
    required this.seasonId,
    required this.requested,
    required this.manual,
    required this.attempts,
    required this.audioTrackId,
    required this.audioCodec,
    required this.playbackId,
    required this.position,
    required this.wasPlaying,
    required this.runId,
    required this.onAttemptInit,
  }) : report = PlaybackReportContext(
         sessionId: playbackId,
         requestedQuality: requested,
       );

  final int cid;
  final int aid;
  final String bvid;
  final int? epId;
  final int? seasonId;
  final int requested;
  final bool manual;
  final List<_IosRecoveryAttempt> attempts;
  final String audioTrackId;
  final String audioCodec;
  final int playbackId;
  Duration? position;
  bool wasPlaying;
  int runId;
  final VoidCallback onAttemptInit;

  /// 同一在线恢复上下文共享的报告状态：尝试编号、失败轨迹与单次打开耗时。
  final PlaybackReportContext report;
}

class _IosAttemptResult {
  const _IosAttemptResult._({
    required this.success,
    required this.cancelled,
    this.reason,
    this.failure,
    this.stage,
  });

  static const successResult = _IosAttemptResult._(
    success: true,
    cancelled: false,
  );
  static const cancelledResult = _IosAttemptResult._(
    success: false,
    cancelled: true,
  );
  static _IosAttemptResult failed(
    String reason,
    RecoveryFailure failure, {
    PlaybackAttemptStage stage = PlaybackAttemptStage.startup,
  }) => _IosAttemptResult._(
    success: false,
    cancelled: false,
    reason: reason,
    failure: failure,
    stage: stage,
  );

  final bool success;
  final bool cancelled;
  final String? reason;
  final RecoveryFailure? failure;
  final PlaybackAttemptStage? stage;
}

class _IosActiveRecovery {
  const _IosActiveRecovery({
    required this.ctx,
    required this.run,
    required this.attemptSeq,
    required this.baseTicket,
    required this.ticket,
  });

  final _IosRecoveryContext ctx;
  final int run;
  final int attemptSeq;

  /// 本次尝试的初始化凭据，用于确认活动记录仍属于同一次尝试。
  final RecoveryTicket baseTicket;

  /// markStable 签发的运行期凭据，只允许取消这一张。
  final RecoveryTicket ticket;
}

class _IosNextAttempt {
  const _IosNextAttempt({this.ticket, this.attempt});

  final RecoveryTicket? ticket;
  final _IosRecoveryAttempt? attempt;
}

/// 一次本地系统播放验证请求的页面、选集和请求身份。
class LocalVerificationRequest {
  LocalVerificationRequest._(
    this._controller,
    this._id,
    this.cid,
    this.aid,
    this.bvid,
    this.epId,
    this.seasonId,
  );

  final VideoDetailController _controller;
  final int _id;
  final int cid;
  final int aid;
  final String bvid;
  final int? epId;
  final int? seasonId;

  bool get isCurrent => _controller._isLocalVerificationRequestCurrent(this);
}

class _LocalVerificationState {
  const _LocalVerificationState({
    required this.session,
    required this.cid,
    required this.aid,
    required this.bvid,
    required this.epId,
    required this.seasonId,
    required this.position,
    required this.wasPlaying,
    required this.autoPlay,
    required this.videoState,
    required this.canRestore,
    required this.videoShot,
    required this.playbackId,
    required this.playbackSpeed,
    required this.lastPlaybackSpeed,
    required this.videoFit,
  });

  final int session;
  final int cid;
  final int aid;
  final String bvid;
  final int? epId;
  final int? seasonId;
  final Duration? position;
  final bool wasPlaying;
  final bool autoPlay;
  final bool videoState;
  final bool canRestore;
  final LoadingState<VideoShotData>? videoShot;
  final int playbackId;
  final double playbackSpeed;
  final double lastPlaybackSpeed;
  final VideoFitType videoFit;

  _LocalVerificationState withSession(int session, {required int playbackId}) =>
      _LocalVerificationState(
        session: session,
        cid: cid,
        aid: aid,
        bvid: bvid,
        epId: epId,
        seasonId: seasonId,
        position: position,
        wasPlaying: wasPlaying,
        autoPlay: autoPlay,
        videoState: videoState,
        canRestore: canRestore,
        videoShot: videoShot,
        playbackId: playbackId,
        playbackSpeed: playbackSpeed,
        lastPlaybackSpeed: lastPlaybackSpeed,
        videoFit: videoFit,
      );
}

class VideoDetailController extends GetxController
    with GetTickerProviderStateMixin, BlockMixin {
  /// 路由传参
  late final Map args;
  late String bvid;
  late int aid;
  late final RxInt cid;
  int? epId;
  int? seasonId;
  int? pgcType;
  late final String heroTag;
  late final RxString cover;

  // 视频类型 默认投稿视频
  late final VideoType videoType;
  @override
  late final isUgc = videoType == VideoType.ugc;
  VideoType? _actualVideoType;
  late final ugcIntroCtr = Get.find<UgcIntroController>(tag: heroTag);
  late final pgcIntroCtr = Get.find<PgcIntroController>(tag: heroTag);

  // 页面来源 稍后再看 收藏夹
  late bool isPlayAll;
  late SourceType sourceType;
  late BiliDownloadEntryInfo entry;
  @override
  late bool isFileSource;
  late bool _mediaDesc = false;
  late final RxList<MediaListItemModel> mediaList = <MediaListItemModel>[].obs;
  late String watchLaterTitle;

  /// tabs相关配置
  late TabController tabCtr;

  // 请求返回的视频信息
  late PlayUrlModel data;
  final RxBool videoState = false.obs;

  /// 播放器配置 画质 音质 解码格式
  final Rxn<VideoQuality> currentVideoQa = Rxn<VideoQuality>();
  AudioQuality? currentAudioQa;
  late VideoDecodeFormatType currentDecodeFormats;

  // 是否开始自动播放 存在多p的情况下，第二p需要为true
  final RxBool _autoPlay = Pref.autoPlayEnable.obs;

  final videoPlayerKey = GlobalKey();
  final childKey = GlobalKey<MiniScaffoldState>();

  final plPlayerController = PlPlayerController.getInstance()
    ..brightness.value = -1;

  /// 验证矩阵入口，默认空矩阵；与播放器共享同一份可注入实例。
  VerificationMatrix get verificationMatrix => plPlayerController.verificationMatrix;
  set verificationMatrix(VerificationMatrix value) {
    plPlayerController.verificationMatrix = value;
  }
  bool get setSystemBrightness => plPlayerController.setSystemBrightness;
  bool get removeSafeArea => plPlayerController.removeSafeArea;
  double get uiScale => plPlayerController.uiScale;

  late VideoItem firstVideo;
  String? videoUrl;
  String? audioUrl;
  (int, String)? _offlineUnsupportedShowing;
  int _offlineFailurePlayback = -1;
  Duration? defaultST;
  Duration? playedTime;
  String playedTimePos(bool hasParams) {
    final pos = playedTime?.inMilliseconds;
    if (pos != null && pos > 0) {
      return '${hasParams ? '&' : '?'}t=${pos / 1000}';
    }
    return '';
  }

  // 亮度
  double? brightness;

  int? _rotate =
      PlatformUtils.isDesktop || IosPlayerOptions.current.nativeGeometry
      ? 0
      : null;
  int calcRotate(int value) => (_rotate! + value) % 360;
  set rotate(int value) {
    if (_rotate == value) return;
    final bounds = plPlayerController.backendBounds;
    final blocked = bounds.rotationBlockedReason;
    if (blocked != null) {
      SmartDialog.showToast(blocked);
      return;
    }
    if (plPlayerController.iosViewport != null) {
      _rotate = value;
      plPlayerController.iosRotation.value = value;
      return;
    }
    final player = plPlayerController.videoPlayerController;
    if (player == null) {
      SmartDialog.showToast('当前没有可用的视频画面');
      return;
    }
    _rotate = value;
    player.setProperty('video-rotate', _rotate.toString());
  }

  late final headerCtrKey = GlobalKey<TimeBatteryMixin>();

  Box setting = GStorage.setting;

  // 预设的解码格式
  late List<VideoDecodeFormatType> preferCodecs = Pref.preferCodecs;

  bool get showReply => isFileSource
      ? false
      : isUgc
      ? plPlayerController.showVideoReply
      : plPlayerController.showBangumiReply;

  bool get showRelatedVideo =>
      isFileSource ? false : plPlayerController.showRelatedVideo;

  ScrollController? introScrollCtr;
  ScrollController get effectiveIntroScrollCtr =>
      introScrollCtr ??= ScrollController();

  PlayerStatus? playerStatus;

  late final scrollKey = GlobalKey<ExtendedNestedScrollViewState>();
  late final RxBool isVertical;
  late final RxDouble scrollRatio = 0.0.obs;

  ScrollController? _scrollCtr;
  ScrollController get scrollCtr => _scrollCtr ??= ScrollController();

  late bool isExpanding = false;
  late bool isCollapsing = false;

  late double minVideoHeight;
  late double maxVideoHeight;
  late double videoHeight;
  late double animHeight;

  AnimationController? animController;
  AnimationController get animationController =>
      animController ??= (AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 200),
      )..addListener(_animListener));

  void refreshPage() {
    scrollKey.currentState?.refresh();
  }

  void _animListener() {
    if (animationController.isForwardOrCompleted) {
      _calcAnimHeight();
      refreshPage();
    }
  }

  void _calcAnimHeight() {
    if (isExpanding) {
      animHeight = clampDouble(
        videoHeight * animationController.value,
        kToolbarHeight,
        videoHeight,
      );
    } else if (isCollapsing) {
      animHeight = clampDouble(
        maxVideoHeight -
            (maxVideoHeight - minVideoHeight) * animationController.value,
        minVideoHeight,
        maxVideoHeight,
      );
    }
  }

  void animToTop() {
    scrollKey.currentState?.animToTop();
  }

  bool _needAnimOnDimensionChanged(bool isVertical) {
    if (isFullScreen) {
      if (PlatformUtils.isMobile) {
        plPlayerController.changeOrientation(isVertical: isVertical);
      }
      return false;
    }
    return true;
  }

  @pragma('vm:notify-debugger-on-exception')
  void _setVideoHeight() {
    try {
      var width = firstVideo.width;
      var height = firstVideo.height;
      if (width == null || height == null) {
        if (isUgc && !isFileSource) {
          final cid = this.cid.value;
          final part = ugcIntroCtr.videoDetail.value.pages?.firstWhereOrNull(
            (e) => e.cid == cid,
          );
          if (part != null) {
            final dimension = part.dimension!;
            width = dimension.width!;
            height = dimension.height!;
          } else {
            return;
          }
        } else {
          return;
        }
      }
      final isVertical = height > width;
      if (_scrollCtr?.hasClients != true) {
        videoHeight = isVertical ? maxVideoHeight : minVideoHeight;
        if (this.isVertical.value != isVertical) {
          this.isVertical.value = isVertical;
          _needAnimOnDimensionChanged(isVertical);
        }
        return;
      }
      if (this.isVertical.value != isVertical) {
        this.isVertical.value = isVertical;
        double videoHeight = isVertical ? maxVideoHeight : minVideoHeight;
        if (this.videoHeight != videoHeight) {
          if (videoHeight > this.videoHeight) {
            // current minVideoHeight
            if (_needAnimOnDimensionChanged(isVertical)) {
              isExpanding = true;
              animationController.forward(
                from: (minVideoHeight - scrollCtr.offset) / maxVideoHeight,
              );
            }
            this.videoHeight = maxVideoHeight;
          } else {
            // current maxVideoHeight
            final currentHeight = (maxVideoHeight - scrollCtr.offset)
                .toPrecision(2);
            double minVideoHeightPrecise = minVideoHeight.toPrecision(2);
            if (currentHeight == minVideoHeightPrecise) {
              this.videoHeight = minVideoHeight;
              if (_needAnimOnDimensionChanged(isVertical)) {
                isExpanding = true;
                animationController.forward(from: 1);
              }
            } else if (currentHeight < minVideoHeightPrecise) {
              // expand
              if (_needAnimOnDimensionChanged(isVertical)) {
                isExpanding = true;
                animationController.forward(
                  from: currentHeight / minVideoHeight,
                );
              }
              this.videoHeight = minVideoHeight;
            } else {
              // collapse
              if (_needAnimOnDimensionChanged(isVertical)) {
                isCollapsing = true;
                animationController.forward(
                  from: scrollCtr.offset / (maxVideoHeight - minVideoHeight),
                );
              }
              this.videoHeight = minVideoHeight;
            }
          }
        }
      } else {
        if (scrollCtr.offset != 0) {
          isExpanding = true;
          animationController.forward(from: 1 - scrollCtr.offset / videoHeight);
        }
      }
    } catch (_) {}
  }

  final isLoginVideo = Accounts.get(AccountType.video).isLogin;

  late final watchProgress = GStorage.watchProgress;
  void cacheLocalProgress() {
    if (_isControlledVerification) {
      return;
    }
    if (plPlayerController.playerStatus.isCompleted) {
      watchProgress.put(cid.value.toString(), entry.totalTimeMilli);
    } else if (playedTime case final playedTime?) {
      watchProgress.put(cid.value.toString(), playedTime.inMilliseconds);
    }
  }

  void _initLocalSkipIfNeeded() {
    if (plPlayerController.enableBlock) {
      resetBlock();
      if (entry.segments case final list? when list.isNotEmpty) {
        handleSBData(list);
      }
    }
  }

  void initFileSource(BiliDownloadEntryInfo entry) {
    this.entry = entry;
    // block
    _initLocalSkipIfNeeded();
    // viewPoint
    if (plPlayerController.showViewPoints) {
      final viewPoints = entry.viewPoints;
      if (viewPoints != null && viewPoints.isNotEmpty) {
        try {
          final duration = (entry.totalTimeMilli / 1000);
          viewPointList.value = viewPoints
              .map((e) => e.toSegment(duration))
              .toList();
        } catch (_) {
          if (kDebugMode) rethrow;
        }
      }
    }
    // subtitle
    final subtitles = entry.subtitles;
    _parsedSubtitles.clear();
    subtitleDocument.value = null;
    ++_subtitleRequestId;
    if (subtitles != null && subtitles.isNotEmpty) {
      this.subtitles.assignAll(subtitles);
      vttSubtitlesIndex.value = 0;
    }
    // volume
    volume = entry.volume;
    _offlineUnsupportedShowing = null;
    _offlineFailurePlayback = -1;
    firstVideo = VideoItem(
      id: entry.preferedVideoQuality,
      quality: VideoQuality.fromCode(entry.preferedVideoQuality),
      width: entry.ep?.width ?? entry.pageData?.width ?? 1,
      height: entry.ep?.height ?? entry.pageData?.height ?? 1,
    );
    currentVideoQa.value = firstVideo.quality;
    currentDecodeFormats = VideoDecodeFormatType.HEVC;
    if (watchProgress.get(cid.value.toString()) case final int progress?) {
      if (progress >= entry.totalTimeMilli - 400) {
        defaultST = Duration.zero;
      } else {
        defaultST = Duration(milliseconds: progress);
      }
    } else {
      defaultST = Duration.zero;
    }
    data = PlayUrlModel(timeLength: entry.totalTimeMilli);
    _setVideoHeight();
  }

  Future<Type2File?> _readOfflineStoredVideo(
    String dir,
    String typeTag,
    bool isMp4,
  ) async {
    if (isMp4) return null;
    try {
      final file = File(path.join(dir, typeTag, 'index.json'));
      final json = jsonDecode(await file.readAsString());
      if (json is! Map<String, dynamic>) return null;
      final media = Type2.fromJson(json);
      return media.video.firstOrNull;
    } catch (_) {
      return null;
    }
  }

  StreamMetadata? _storedOfflineMetadata(Type2File? file) {
    final stored = file;
    if (stored == null) return null;
    final codecs = stored.codecs;
    if (codecs == null || codecs.trim().isEmpty) return null;
    return StreamMetadata.fromCodec(
      codecs,
      compatibilityId: stored.dvCompatibilityId,
      transfer: stored.colorTransfer,
      rpuPresentFlag: stored.dvRpuPresentFlag,
      elPresentFlag: stored.dvElPresentFlag,
      blPresentFlag: stored.dvBlPresentFlag,
    );
  }

  String? _offlineMetadataConflict(
    StreamMetadata probed,
    StreamMetadata? storedMeta,
    Type2File? stored,
  ) {
    final storedFormat = storedMeta?.format;
    final storedProfile = storedMeta?.dvProfile ?? stored?.dvProfile;
    final storedTransfer = storedMeta?.transfer ?? stored?.colorTransfer;
    final storedCompat =
        storedMeta?.compatibilityId ?? stored?.dvCompatibilityId;
    final storedRpu =
        storedMeta?.rpuPresentFlag ?? stored?.dvRpuPresentFlag;
    final storedEl = storedMeta?.elPresentFlag ?? stored?.dvElPresentFlag;
    final storedBl = storedMeta?.blPresentFlag ?? stored?.dvBlPresentFlag;
    final storedClaimsDv =
        storedMeta?.isDolbyVision == true ||
        storedMeta?.dvProfile != null ||
        (stored != null &&
            (stored.dvProfile != null ||
                stored.dvCompatibilityId != null ||
                stored.dvRpuPresentFlag != null ||
                stored.dvElPresentFlag != null ||
                stored.dvBlPresentFlag != null));
    final probedDv = probed.dvProfile;
    if (probedDv != null) {
      // 本地已读出的 dvcC/dvvC 是实证；普通 HEVC 声明没有 profile 不算冲突。
      if (storedProfile != null && storedProfile != probedDv) {
        return '缓存记录的编码与本地文件不一致，已停止播放';
      }
      if (storedMeta != null &&
          storedFormat != VideoDecodeFormatType.DVH1 &&
          storedFormat != VideoDecodeFormatType.HEVC) {
        return '缓存记录的编码与本地文件不一致，已停止播放';
      }
      if (storedClaimsDv) {
        if (storedCompat != null && storedCompat != probed.compatibilityId) {
          return '缓存记录的杜比视界配置与本地文件不一致，已停止播放';
        }
        if (storedRpu != null && storedRpu != probed.rpuPresentFlag) {
          return '缓存记录的杜比视界配置与本地文件不一致，已停止播放';
        }
        if (storedEl != null && storedEl != probed.elPresentFlag) {
          return '缓存记录的杜比视界配置与本地文件不一致，已停止播放';
        }
        if (storedBl != null && storedBl != probed.blPresentFlag) {
          return '缓存记录的杜比视界配置与本地文件不一致，已停止播放';
        }
      }
    } else {
      if (storedProfile != null || storedClaimsDv) {
        return '缓存记录的编码与本地文件不一致，已停止播放';
      }
      if (storedMeta != null &&
          (storedFormat == null ||
              probed.format == null ||
              storedFormat != probed.format)) {
        return '缓存记录的编码与本地文件不一致，已停止播放';
      }
    }
    if (probed.transfer != null &&
        storedTransfer != null &&
        probed.transfer != storedTransfer) {
      return '缓存记录与本地文件的色彩信息不一致，已停止播放';
    }
    return null;
  }

  PlaybackCapabilities _offlineIosCapabilities(
    VerificationContainer container,
  ) {
    final base = plPlayerController.iosCapabilities(container: container);
    return PlaybackCapabilities(
      windows: base.windows,
      iosMajor: base.iosMajor,
      edrAvailable: base.edrAvailable,
      avPlayerEligible: base.avPlayerEligible,
      nativeProfiles: base.nativeProfiles,
      mappedProfiles: base.mappedProfiles,
      // 离线只走已有验证记录；未验证的动态重塑不在这里试播。
      trialProfiles: const {},
      pq: base.pq,
      hlg: base.hlg,
      verification: base.verification,
      verificationEnvironment: base.verificationEnvironment,
      container: base.container,
    );
  }

  VideoItem _offlineVideoItem({
    required int id,
    required int qualityId,
    String? codecs,
    int? width,
    int? height,
    String? frameRate,
    int? codecid,
    int? bandWidth,
  }) => VideoItem(
    id: id,
    quality: VideoQuality.fromCode(qualityId),
    codecs: codecs,
    width:
        width ??
        firstVideo.width ??
        entry.ep?.width ??
        entry.pageData?.width ??
        1,
    height:
        height ??
        firstVideo.height ??
        entry.ep?.height ??
        entry.pageData?.height ??
        1,
    frameRate: frameRate ?? firstVideo.frameRate,
    codecid: codecid ?? firstVideo.codecid,
    bandWidth: bandWidth ?? firstVideo.bandWidth,
  );

  Future<void> _showOfflineUnsupported(
    String message, {
    required int playback,
    required int content,
    required int session,
  }) async {
    bool sameContentAndPlayback() =>
        !isClosed && _playbackId == playback && cid.value == content;
    bool sameSession() =>
        sameContentAndPlayback() &&
        plPlayerController.playbackSessionId == session;
    if (!sameSession()) return;
    final request = (playback, message);
    if (_offlineUnsupportedShowing == request) return;
    _offlineUnsupportedShowing = request;
    try {
      _autoPlay.value = false;
      _playbackIntent = false;
      _playbackStarted = false;
      videoState.value = false;
      // stopHdrOutput 在排队释放前同步推进会话，等待期间可能已有新页面接管。
      final closing = plPlayerController.stopHdrOutput();
      final stoppedSession = plPlayerController.playbackSessionId;
      try {
        await closing;
      } catch (_) {}
      if (!sameContentAndPlayback() ||
          plPlayerController.playbackSessionId != stoppedSession) {
        return;
      }
      final context = Get.context;
      if (context == null || !context.mounted) {
        SmartDialog.showToast(message);
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          void close() {
            Navigator.of(dialogContext).pop();
            if (_offlineUnsupportedShowing == request) {
              _offlineUnsupportedShowing = null;
            }
          }

          return AlertDialog(
            title: const Text('无法播放离线视频'),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: close,
                child: const Text('关闭'),
              ),
              TextButton(
                onPressed: () {
                  close();
                  if (sameContentAndPlayback() &&
                      plPlayerController.playbackSessionId ==
                          stoppedSession) {
                    Get.back();
                  }
                },
                child: const Text('退出'),
              ),
            ],
          );
        },
      );
    } finally {
      if (_offlineUnsupportedShowing == request) {
        _offlineUnsupportedShowing = null;
      }
    }
  }

  Future<
    ({
      VideoItem video,
      TrackSelection? selection,
      PlaybackCapabilities? capabilities,
      String? unsupported,
    })
  >
  _prepareIosOfflinePlayback() async {
    final dir = args['dirPath'];
    final typeTag = entry.typeTag;
    if (dir is! String || typeTag == null || typeTag.isEmpty) {
      return (
        video: firstVideo,
        selection: null,
        capabilities: null,
        unsupported: '离线缓存缺少实际画质信息，无法确认可播放轨道',
      );
    }
    final isMp4 = entry.mediaType == 1;
    final videoFile = File(FileSource.videoPath(dir, typeTag, isMp4));
    final audioFile = File(path.join(dir, typeTag, PathUtils.audioNameType2));
    final hasVideoFile = videoFile.existsSync();
    final hasSeparateAudio =
        !isMp4 && entry.hasDashAudio && audioFile.existsSync();
    final stored = await _readOfflineStoredVideo(dir, typeTag, isMp4);
    final qualityId = stored?.id ?? entry.preferedVideoQuality;

    VideoItem fallbackItem() => _offlineVideoItem(
      id: qualityId,
      qualityId: qualityId,
      codecs: stored?.codecs,
      width: stored?.width,
      height: stored?.height,
      frameRate: stored?.frameRate,
      codecid: stored?.codecid,
      bandWidth: stored?.bandwidth,
    );

    // 纯听模式不需要视频宿主；双轨缓存直接播放独立音轨，单文件由播放器
    // 的音频模式隐藏画面，避免创建 HDR 输出。
    if (plPlayerController.onlyPlayAudio.value) {
      if (!hasSeparateAudio && !hasVideoFile) {
        return (
          video: firstVideo,
          selection: null,
          capabilities: null,
          unsupported: '离线视频文件不存在',
        );
      }
      return (
        video: fallbackItem(),
        selection: null,
        capabilities: null,
        unsupported: null,
      );
    }
    if (!hasVideoFile) {
      return (
        video: firstVideo,
        selection: null,
        capabilities: null,
        unsupported: '离线视频文件不存在',
      );
    }

    final probe = await probeLocalTrack(videoFile);
    if (probe.status == LocalTrackProbeStatus.invalid) {
      return (
        video: firstVideo,
        selection: null,
        capabilities: null,
        unsupported: '离线视频文件的初始化信息异常或存在冲突，已停止播放',
      );
    }
    final probed = probe.metadata;
    final storedMeta = _storedOfflineMetadata(stored);
    final storedDeclaresDv =
        storedMeta?.isDolbyVision == true ||
        storedMeta?.dvProfile != null ||
        (stored != null &&
            (stored.dvProfile != null ||
                stored.dvCompatibilityId != null ||
                stored.dvRpuPresentFlag != null ||
                stored.dvElPresentFlag != null ||
                stored.dvBlPresentFlag != null));
    final declaredDv =
        qualityId == VideoQuality.dolbyVision.code ||
        entry.preferedVideoQuality == VideoQuality.dolbyVision.code ||
        entry.videoQuality == VideoQuality.dolbyVision.code ||
        storedDeclaresDv;
    if (probed != null && (storedMeta != null || stored != null)) {
      final conflict = _offlineMetadataConflict(probed, storedMeta, stored);
      if (conflict != null) {
        return (
          video: firstVideo,
          selection: null,
          capabilities: null,
          unsupported: conflict,
        );
      }
    }
    if (declaredDv &&
        (probed == null ||
            (probed.dvProfile == null &&
                probed.format != VideoDecodeFormatType.DVH1))) {
      return (
        video: firstVideo,
        selection: null,
        capabilities: null,
        unsupported: probed == null
            ? '无法确认该离线杜比视界文件的完整配置，已停止播放'
            : (probed.transfer == 16 || probed.transfer == 18)
            ? '该离线文件声明为杜比视界，但文件内缺少杜比视界配置，不能按普通 HDR 播放'
            : '该离线文件声明为杜比视界，但文件内缺少杜比视界配置，已停止播放',
      );
    }
    final meta = probed ?? storedMeta;
    final container = isMp4
        ? VerificationContainer.mp4
        : VerificationContainer.dashFmp4;

    if (qualityId == VideoQuality.hdrVivid.code) {
      return (
        video: firstVideo,
        selection: null,
        capabilities: null,
        unsupported: '该离线文件为 HDR Vivid，当前无法安全显示，已停止播放',
      );
    }

    final isDv =
        meta?.dvProfile != null || meta?.format == VideoDecodeFormatType.DVH1;
    if (isDv) {
      if (meta == null || !meta.hasDvConfigEvidence) {
        return (
          video: firstVideo,
          selection: null,
          capabilities: null,
          unsupported: '无法确认该离线杜比视界文件的完整配置，已停止播放',
        );
      }
      final profile = meta.dvProfile;
      if (profile == 5) {
        if (!isProfile5MappingCandidate(meta)) {
          return (
            video: firstVideo,
            selection: null,
            capabilities: null,
            unsupported: '该文件为杜比视界 Profile 5，需要支持杜比视界转换的播放器',
          );
        }
      } else if (profile == 8) {
        final safeBaseLayer =
            meta.rpuPresentFlag == true &&
            meta.blPresentFlag == true &&
            meta.elPresentFlag == false &&
            (meta.compatibilityId == 1 || meta.compatibilityId == 4) &&
            meta.hasVerifiedBaseLayer;
        if (!safeBaseLayer) {
          return (
            video: firstVideo,
            selection: null,
            capabilities: null,
            unsupported: '该离线杜比视界文件的 8.1/8.4 兼容层信息不完整，无法安全播放',
          );
        }
      } else {
        return (
          video: firstVideo,
          selection: null,
          capabilities: null,
          unsupported: '离线杜比视界 Profile ${profile ?? '未知'} 暂不支持安全播放',
        );
      }
      final video = _offlineVideoItem(
        id: VideoQuality.dolbyVision.code,
        qualityId: qualityId,
        codecs: meta.codec,
        width: stored?.width,
        height: stored?.height,
        frameRate: stored?.frameRate,
        codecid: stored?.codecid,
        bandWidth: stored?.bandwidth,
      );
      final capabilities = _offlineIosCapabilities(container);
      final selection = TrackSelection(
        VideoQuality.dolbyVision.code,
        video,
        metadata: meta,
        capabilities: capabilities,
        diagnostics: [
          '离线本地探测 · Profile ${meta.dolbyVisionProfileLabel ?? '未知'}',
          if (profile == 5)
            '杜比视界 Profile 5 仅使用已验证的安全转换路径'
          else
            '杜比视界 8.1/8.4 兼容层',
        ],
      );
      if (PlaybackPolicy.candidates(selection, capabilities).isEmpty) {
        return (
          video: firstVideo,
          selection: null,
          capabilities: null,
          unsupported: profile == 5
              ? '该文件为杜比视界 Profile 5，当前没有可用的安全转换路径，需要支持杜比视界转换的播放器'
              : '当前设备或屏幕无法安全显示该杜比视界兼容层',
        );
      }
      return (
        video: video,
        selection: selection,
        capabilities: capabilities,
        unsupported: null,
      );
    }

    final transfer = meta?.transfer;
    if (transfer == 16 || transfer == 18) {
      final video = _offlineVideoItem(
        id: VideoQuality.hdr.code,
        qualityId: qualityId,
        codecs: meta?.codec ?? stored?.codecs,
        width: stored?.width,
        height: stored?.height,
        frameRate: stored?.frameRate,
        codecid: stored?.codecid,
        bandWidth: stored?.bandwidth,
      );
      final capabilities = _offlineIosCapabilities(container);
      final selection = TrackSelection(
        VideoQuality.hdr.code,
        video,
        metadata: meta,
        capabilities: capabilities,
        diagnostics: [
          '离线 HDR 轨道 · transfer $transfer',
        ],
      );
      final cachedSystem = hasSeparateAudio &&
          IosPlayerOptions.current.preferCachedHdr &&
          plPlayerController.allowIosSystemHdr &&
          SystemHdr.canProbe(selection, capabilities);
      if (!cachedSystem && PlaybackPolicy.candidates(selection, capabilities).isEmpty) {
        return (
          video: firstVideo,
          selection: null,
          capabilities: null,
          unsupported: '当前设备或屏幕无法安全显示该 HDR 视频，已停止播放',
        );
      }
      return (
        video: video,
        selection: selection,
        capabilities: capabilities,
        unsupported: null,
      );
    }

    if (qualityId == VideoQuality.dolbyVision.code ||
        qualityId == VideoQuality.hdr.code) {
      if (meta == null || meta.transfer == null) {
        return (
          video: firstVideo,
          selection: null,
          capabilities: null,
          unsupported: qualityId == VideoQuality.dolbyVision.code
              ? '无法确认该离线杜比视界文件的配置，已停止播放'
              : '无法确认该离线 HDR 文件的色彩与编码信息，已停止播放',
        );
      }
    }

    final sdrId =
        qualityId == VideoQuality.dolbyVision.code ||
            qualityId == VideoQuality.hdr.code ||
            qualityId == VideoQuality.hdrVivid.code
        ? VideoQuality.high1080.code
        : qualityId;
    return (
      video: _offlineVideoItem(
        id: sdrId,
        qualityId: qualityId,
        codecs: meta?.codec ?? stored?.codecs,
        width: stored?.width,
        height: stored?.height,
        frameRate: stored?.frameRate,
        codecid: stored?.codecid,
        bandWidth: stored?.bandwidth,
      ),
      selection: null,
      capabilities: null,
      unsupported: null,
    );
  }

  @override
  void onInit() {
    super.onInit();
    args = Get.arguments;
    videoType = args['videoType'];
    if (videoType == VideoType.pgc) {
      if (!isLoginVideo) {
        _actualVideoType = VideoType.ugc;
      }
    }

    bvid = args['bvid'];
    aid = args['aid'];
    cid = RxInt(args['cid']);
    epId = args['epId'];
    seasonId = args['seasonId'];
    pgcType = args['pgcType'];
    heroTag = args['heroTag'];
    cover = RxString(args['cover'] ?? '');
    isVertical = RxBool(args['isVertical'] ?? false);

    sourceType = args['sourceType'] ?? SourceType.normal;
    isFileSource = sourceType == SourceType.file;
    isPlayAll = sourceType != SourceType.normal && !isFileSource;
    if (isFileSource) {
      initFileSource(args['entry']);
    } else if (isPlayAll) {
      watchLaterTitle = args['favTitle'];
      _mediaDesc = args['desc'];
      getMediaList();
    }

    tabCtr = TabController(
      length: 2,
      vsync: this,
      initialIndex: Pref.defaultShowComment || args.containsKey(rootRpIdKey)
          ? 1
          : 0,
    );
    plPlayerController.addStatusLister(_onPlaybackStatusChanged);
    plPlayerController.setSubtitleDelay(
      Duration(milliseconds: subtitleDelayMs.value),
    );
    if (Platform.isIOS) {
      plPlayerController.iosDisplay?.addListener(
        _onIosDisplayCapabilitiesChanged,
      );
      _lastObservedIosCapabilityToken =
          plPlayerController.iosCapabilities().capabilityVersion;
      _bindIosPipHandlers();
    }
  }

  Future<void> getMediaList({
    bool isReverse = false,
    bool isLoadPrevious = false,
  }) async {
    final count = args['count'];
    if (!isReverse && count != null && mediaList.length >= count) {
      return;
    }
    final res = await UserHttp.getMediaList(
      type: args['mediaType'] ?? sourceType.mediaType,
      bizId: args['mediaId'] ?? -1,
      ps: 20,
      direction: isLoadPrevious ? true : false,
      oid: isReverse
          ? null
          : mediaList.isEmpty
          ? args['isContinuePlaying'] == true
                ? args['oid']
                : null
          : isLoadPrevious
          ? mediaList.first.aid
          : mediaList.last.aid,
      otype: isReverse
          ? null
          : mediaList.isEmpty
          ? null
          : isLoadPrevious
          ? mediaList.first.type
          : mediaList.last.type,
      desc: _mediaDesc,
      sortField: args['sortField'] ?? 1,
      withCurrent: mediaList.isEmpty && args['isContinuePlaying'] == true
          ? true
          : false,
    );
    if (res case Success(:final response)) {
      if (response.mediaList.isNotEmpty) {
        if (isReverse) {
          mediaList.value = response.mediaList;
          for (final item in mediaList) {
            if (item.cid != null) {
              try {
                ugcIntroCtr.onChangeEpisode(item);
              } catch (_) {}
              break;
            }
          }
        } else if (isLoadPrevious) {
          mediaList.insertAll(0, response.mediaList);
        } else {
          mediaList.addAll(response.mediaList);
        }
      }
    } else {
      res.toast();
    }
  }

  bool get mediaDescending => _mediaDesc;
  bool get canLoadPreviousMedia => args['isContinuePlaying'] == true;
  bool get canRemoveMedia => sourceType == SourceType.watchLater ||
      (sourceType == SourceType.fav && args['isOwner'] == true);

  void reverseMediaList() {
    _mediaDesc = !_mediaDesc;
    getMediaList(isReverse: true);
  }

  Future<void> removeMediaItem(MediaListItemModel item) async {
    if (!canRemoveMedia || !mediaList.contains(item)) return;
    if (sourceType == SourceType.watchLater) {
      final res = await UserHttp.toViewDel(aids: item.aid!);
      if (res.isSuccess) mediaList.remove(item);
    } else {
      final res = await FavHttp.favVideo(
        resources: '${item.aid}:${item.type}',
        delIds: '${args['mediaId']}',
      );
      if (res.isSuccess) {
        mediaList.remove(item);
        SmartDialog.showToast('取消收藏');
      } else {
        res.toast();
      }
    }
  }

  void showMediaListPanel(BuildContext context) {
    if (mediaList.isNotEmpty) {
      Widget panel() => MediaListPanel(
        mediaList: mediaList,
        onChangeEpisode: (episode) {
          try {
            ugcIntroCtr.onChangeEpisode(episode);
          } catch (_) {}
        },
        panelTitle: watchLaterTitle,
        bvid: bvid,
        count: args['count'],
        loadMoreMedia: getMediaList,
        desc: _mediaDesc,
        onReverse: reverseMediaList,
        loadPrevious: canLoadPreviousMedia
            ? () => getMediaList(isLoadPrevious: true)
            : null,
        onDelete: canRemoveMedia ? (item, _) => removeMediaItem(item) : null,
      );
      if (plPlayerController.isFullScreen.value || showVideoSheet) {
        PageUtils.showVideoBottomSheet(
          context,
          child: plPlayerController.darkVideoPage
              ? Theme(data: ThemeUtils.darkTheme, child: panel())
              : panel(),
        );
      } else {
        childKey.currentState?.showBottomSheet(
          constraints: const BoxConstraints(),
          (context) => panel(),
        );
      }
    } else {
      getMediaList();
    }
  }

  bool isPortrait = true;

  bool get horizontalScreen => plPlayerController.horizontalScreen;

  bool get showVideoSheet =>
      (!horizontalScreen && !isPortrait) || plPlayerController.isDesktopPip;

  @override
  late final RxString videoLabel = ''.obs;
  @override
  int? get timeLength => data.timeLength;
  @override
  BlockConfigMixin get blockConfig => plPlayerController;
  @override
  Player? get player => plPlayerController.videoPlayerController;
  @override
  bool get isFullScreen => plPlayerController.isFullScreen.value;
  @override
  bool get autoPlay => _autoPlay.value;
  set autoPlay(bool value) => _autoPlay.value = value;
  @override
  bool get preInitPlayer => plPlayerController.preInitPlayer;
  @override
  int get currPosInMilliseconds =>
      defaultST?.inMilliseconds ?? plPlayerController.positionInMilliseconds;
  @override
  bool get blockPositionFromUnifiedController => true;
  @override
  void addBlockPositionListener(ValueChanged<Duration> listener) {
    plPlayerController.addPositionListener(listener);
  }

  @override
  void removeBlockPositionListener(ValueChanged<Duration> listener) {
    plPlayerController.removePositionListener(listener);
  }

  @override
  bool get blockPositionActive => !_isControlledVerification;
  @override
  Future<void> seekTo(Duration duration) => plPlayerController.seekTo(duration);

  String promptTitle(Object item) => item is SegmentModel
      ? '跳过: ${item.segmentType.shortTitle}'
      : '上次看到第${(item as int) + 1}P，点击跳转';

  void activatePrompt(Object item, {bool dismiss = false}) {
    final index = listData.indexOf(item);
    if (index < 0) return;
    onRemoveItem(index, item);
    if (dismiss) return;
    if (item is int) {
      try {
        final part = ugcIntroCtr.videoDetail.value.pages![item];
        ugcIntroCtr.onChangeEpisode(part);
        SmartDialog.showToast('已跳至第${item + 1}P');
      } catch (e) {
        if (kDebugMode) debugPrint('切换分集失败');
        SmartDialog.showToast('跳转失败');
      }
    } else if (item is SegmentModel) {
      onSkip(item);
    }
  }

  @override
  Widget buildItem(Object item, Animation<double> animation) {
    final theme = ThemeUtils.theme;
    return Align(
      alignment: Alignment.centerLeft,
      child: SlideTransition(
        position: animation.drive(
          Tween<Offset>(
            begin: const Offset(-1.0, 0.0),
            end: Offset.zero,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: GestureDetector(
            onHorizontalDragUpdate: (DragUpdateDetails details) {
              if (details.delta.dx < 0) {
                activatePrompt(item, dismiss: true);
              }
            },
            child: SearchText(
              bgColor: theme.colorScheme.secondaryContainer.withValues(
                alpha: 0.8,
              ),
              textColor: theme.colorScheme.onSecondaryContainer,
              padding: const .symmetric(horizontal: 8, vertical: 4),
              fontSize: 14,
              text: promptTitle(item),
              onTap: (_) => activatePrompt(item),
            ),
          ),
        ),
      ),
    );
  }

  ({int mode, int fontSize, Color color})? dmConfig;
  String? savedDanmaku;
  Future<void> Function(bool Function() valid)? iosCompose;
  bool _openingIosComposer = false;

  /// 发送弹幕
  Future<void> showShootDanmakuSheet() async {
    if (_openingIosComposer) return;
    if (_isControlledVerification) {
      SmartDialog.showToast('验证中不可发送弹幕');
      return;
    }
    if (plPlayerController.dmState.contains(cid.value)) {
      SmartDialog.showToast('UP主已关闭弹幕');
      return;
    }
    final session = plPlayerController.playbackSessionId;
    final contentCid = cid.value;
    final contentBvid = bvid;
    final contentAid = aid;
    bool samePlayback() =>
        !isClosed &&
        !_isControlledVerification &&
        cid.value == contentCid &&
        bvid == contentBvid &&
        aid == contentAid &&
        plPlayerController.playbackSessionId == session;
    final isPlaying =
        _autoPlay.value && plPlayerController.playerStatus.isPlaying;
    if (iosCompose case final compose?) {
      _openingIosComposer = true;
      final pauseRevision = plPlayerController.intentRevision + 1;
      try {
        if (isPlaying) await plPlayerController.pause();
        if (!samePlayback()) return;
        await compose(samePlayback);
      } finally {
        _openingIosComposer = false;
        if (isPlaying && samePlayback() &&
            plPlayerController.mayResumeAfterInput(pauseRevision)) {
          await plPlayerController.play();
        }
      }
      return;
    }
    if (isPlaying) {
      await plPlayerController.pause();
      if (!samePlayback()) return;
    }
    await Get.key.currentState!.push(
      PublishRoute(
        settings: const DanmakuRouteSettings(),
        pageBuilder: (buildContext, animation, secondaryAnimation) {
          final child = SendDanmakuPanel(
            cid: cid.value,
            bvid: bvid,
            progress: plPlayerController.positionInMilliseconds,
            initialValue: savedDanmaku,
            onSave: (danmaku) => savedDanmaku = danmaku,
            onSuccess: (danmakuModel) {
              savedDanmaku = null;
              if (samePlayback()) {
                plPlayerController.danmakuController?.addDanmaku(danmakuModel);
              }
            },
            dmConfig: dmConfig,
            onSaveDmConfig: (dmConfig) => this.dmConfig = dmConfig,
          );
          if (plPlayerController.darkVideoPage) {
            return Theme(data: ThemeUtils.darkTheme, child: child);
          }
          return child;
        },
      ),
    );
    if (isPlaying && samePlayback() && !plPlayerController.enginePlaying) {
      plPlayerController.play();
    }
  }

  TrackSelection? _selection;
  // 选轨时使用的输出能力快照，打开时沿用同一份，避免选轨与打开判断不一致。
  PlaybackCapabilities? _selectionCapabilities;
  // 待选请求身份，只用于取消旧的选轨/查询流程。
  int _selectionId = 0;
  // 手动选画质使用的回滚基准，连续请求时沿用最早的有效状态。
  _TrackStateSnapshot? _manualQualityBaseline;
  int _manualQualitySelection = -1;
  int _manualQualityContent = -1;
  // 本地系统播放验证的页面请求身份与会话状态。
  int _localVerificationRequestId = 0;
  int _localVerificationSessionId = 0;
  _LocalVerificationState? _localVerification;
  // 正在等待验证会话关闭的恢复流程，避免重复退出。
  _LocalVerificationState? _restoringVerification;
  Completer<void>? _restoringVerificationDone;
  // 页面隐藏或离开时递增，阻止恢复流程在等待期间重新开始播放。
  int _pageHiddenTick = 0;
  // 在线双轨受控验证期间，仅把准备阶段建立的 DashSource 身份有界交接给
  // 当前同一内容的验证会话；退出、切集或被替代后立即失效。
  DashSource? _dashVerificationSource;
  int? _dashVerificationSession;
  int? _dashVerificationPlayback;
  // P9 准备阶段尚未建立验证会话交接，也需要识别验证续期以免占用正常内容预算。
  DashSource? _dashVerificationPreparingSource;

  void _clearDashVerificationHandoff() {
    _dashVerificationSource = null;
    _dashVerificationSession = null;
    _dashVerificationPlayback = null;
    _dashVerificationPreparingSource = null;
  }

  bool get isLocalVerificationActive =>
      _localVerification != null &&
      _localVerification!.session == _localVerificationSessionId;

  bool get _isLocalVerificationOwned => isLocalVerificationActive;

  /// P8 本地样片与 P9 在线双轨受控验证统一隔离判断；正式系统播放不在此列。
  bool get _isControlledVerification =>
      isLocalVerificationActive ||
      plPlayerController.isLocalVerification ||
      plPlayerController.isVerificationSession;

  LocalVerificationRequest beginLocalVerificationRequest() {
    final id = ++_localVerificationRequestId;
    return LocalVerificationRequest._(
      this,
      id,
      cid.value,
      aid,
      bvid,
      epId,
      seasonId,
    );
  }

  bool _isPageControllerCurrent() {
    try {
      return !Get.isRegistered<VideoDetailController>(tag: heroTag) ||
          identical(Get.find<VideoDetailController>(tag: heroTag), this);
    } catch (_) {
      return true;
    }
  }

  bool _isLocalVerificationRequestCurrent(LocalVerificationRequest request) {
    if (isClosed ||
        request._id != _localVerificationRequestId ||
        request.cid != cid.value ||
        request.aid != aid ||
        request.bvid != bvid ||
        request.epId != epId ||
        request.seasonId != seasonId) {
      return false;
    }
    if (!_isPageControllerCurrent()) return false;
    final system = plPlayerController.systemSession;
    if (system != null &&
        plPlayerController.systemFor(videoPlayerKey) == null) {
      return false;
    }
    if (plPlayerController.hasIosMount &&
        plPlayerController.mountFor(videoPlayerKey) == null) {
      return false;
    }
    return true;
  }

  bool _stateMatchesContent(_LocalVerificationState state) =>
      state.cid == cid.value &&
      state.aid == aid &&
      state.bvid == bvid &&
      state.epId == epId &&
      state.seasonId == seasonId;

  bool _isLocalVerificationStateCurrent(_LocalVerificationState state) =>
      !isClosed &&
      identical(_localVerification, state) &&
      _localVerificationSessionId == state.session &&
      _playbackId == state.playbackId &&
      _stateMatchesContent(state);

  Future<void> _restoreVerificationPlaybackTransient(
    _LocalVerificationState state,
  ) async {
    plPlayerController.videoFit.value = state.videoFit;
    plPlayerController.lastPlaybackSpeed = state.lastPlaybackSpeed;
    if (plPlayerController.playbackSpeed != state.playbackSpeed) {
      try {
        await plPlayerController.setPlaybackSpeed(state.playbackSpeed);
      } on Object {
        // 验证会话正在释放时只恢复瞬态快照，不阻断原视频恢复。
      }
      plPlayerController.lastPlaybackSpeed = state.lastPlaybackSpeed;
    }
  }

  void _restoreVerificationTransientState(
    _LocalVerificationState state, {
    bool restorePlayback = true,
  }) {
    plPlayerController
      ..videoShot = state.videoShot
      ..hidePreview();
    _autoPlay.value = state.autoPlay;
    _playbackIntent = state.wasPlaying;
    _playbackStarted = state.wasPlaying;
    if (restorePlayback) {
      unawaited(_restoreVerificationPlaybackTransient(state));
    }
  }

  void _discardVerificationState(
    _LocalVerificationState state, {
    bool restoreTransient = true,
  }) {
    if (!identical(_localVerification, state) ||
        _localVerificationSessionId != state.session) {
      return;
    }
    ++_localVerificationRequestId;
    ++_localVerificationSessionId;
    _localVerification = null;
    _clearDashVerificationHandoff();
    if (restoreTransient) {
      _restoreVerificationTransientState(state);
    }
  }

  _LocalVerificationState _prepareLocalVerificationOpen(
    LocalVerificationRequest request,
  ) {
    _clearDashVerificationHandoff();
    _cancelIosRecovery(reason: '进入本地验证');
    final existing = _localVerification;
    if (existing != null &&
        existing.session == _localVerificationSessionId &&
        _stateMatchesContent(existing)) {
      // 重选样片时沿用原视频快照，只取消正在进行的旧选轨与查询。
      ++_queryId;
      isQuerying = false;
      ++_selectionId;
      ++_playbackId;
      final state = existing.withSession(
        ++_localVerificationSessionId,
        playbackId: _playbackId,
      );
      _localVerification = state;
      _clearManualQualityBaseline();
      plPlayerController
        ..danmakuController = null
        ..videoShot = const Error(null)
        ..hidePreview();
      return state;
    }
    if (existing != null) {
      _discardVerificationState(existing);
    }
    // 待完成的手动画质选择按既有回滚基准恢复，避免把未生效状态带入验证。
    if (_manualQualityBaseline case final baseline?) {
      _clearManualQualityBaseline();
      _restoreTrackState(baseline);
    }
    // 旧选轨、查询和播放器回调都不能再覆盖验证会话。
    ++_queryId;
    isQuerying = false;
    ++_selectionId;
    ++_playbackId;
    final currentPos = plPlayerController.currentPosition;
    final originalPosition = currentPos > Duration.zero
        ? currentPos
        : (playedTime ?? defaultST ?? plPlayerController.openedSeek);
    final state = _LocalVerificationState(
      session: ++_localVerificationSessionId,
      cid: cid.value,
      aid: aid,
      bvid: bvid,
      epId: epId,
      seasonId: seasonId,
      position: originalPosition,
      wasPlaying: plPlayerController.enginePlaying || _playbackIntent,
      autoPlay: _autoPlay.value,
      videoState: videoState.value,
      canRestore: isFileSource || (videoUrl != null && audioUrl != null),
      videoShot: plPlayerController.videoShot,
      playbackId: _playbackId,
      playbackSpeed: plPlayerController.playbackSpeed,
      lastPlaybackSpeed: plPlayerController.lastPlaybackSpeed,
      videoFit: plPlayerController.videoFit.value,
    );
    _localVerification = state;
    _autoPlay.value = true;
    videoState.value = false;
    _playbackIntent = true;
    _playbackStarted = false;
    plPlayerController
      ..danmakuController = null
      ..videoShot = const Error(null)
      ..hidePreview();
    return state;
  }

  Future<void> _restoreOriginalAfterVerification(
    _LocalVerificationState state,
  ) async {
    final restoring = _restoringVerification;
    if (restoring != null) {
      if (identical(restoring, state)) {
        final done = _restoringVerificationDone;
        if (done != null) await done.future;
      }
      return;
    }
    if (!_isLocalVerificationStateCurrent(state) ||
        !_isPageControllerCurrent()) {
      if (identical(_localVerification, state) &&
          _localVerificationSessionId == state.session &&
          _playbackId != state.playbackId &&
          _stateMatchesContent(state)) {
        // 新的播放身份已经建立，只清理旧验证状态，不覆盖新打开。
        _discardVerificationState(state, restoreTransient: false);
      }
      return;
    }
    final system = plPlayerController.systemSession;
    if (system != null &&
        plPlayerController.systemFor(videoPlayerKey) == null) {
      _discardVerificationState(state);
      return;
    }
    if (plPlayerController.hasIosMount &&
        plPlayerController.mountFor(videoPlayerKey) == null) {
      _discardVerificationState(state);
      return;
    }
    final done = Completer<void>();
    _restoringVerification = state;
    _restoringVerificationDone = done;
    final restoreTicket = beginLocalVerificationRequest();
    final requestId = restoreTicket._id;
    final hiddenTick = _pageHiddenTick;
    bool restoreCurrent() =>
        !isClosed &&
        identical(_localVerification, state) &&
        _localVerificationSessionId == state.session &&
        _playbackId == state.playbackId &&
        _localVerificationRequestId == requestId &&
        restoreTicket.isCurrent &&
        _stateMatchesContent(state) &&
        _isPageControllerCurrent();
    try {
      // 按所有权等待验证会话完全释放；运行时错误已经先关闭时也继续恢复一次。
      if (plPlayerController.systemFor(videoPlayerKey) != null ||
          plPlayerController.mountFor(videoPlayerKey) != null) {
        await plPlayerController.stopHdrOutput();
      } else {
        plPlayerController.cancelOpening(videoPlayerKey);
      }
      final foreignSystem =
          plPlayerController.systemSession != null &&
          plPlayerController.systemFor(videoPlayerKey) == null;
      final foreignMount =
          plPlayerController.hasIosMount &&
          plPlayerController.mountFor(videoPlayerKey) == null;
      if (foreignSystem || foreignMount) {
        if (_isLocalVerificationStateCurrent(state)) {
          _discardVerificationState(state);
        }
        return;
      }
      if (!restoreCurrent()) return;
      if (plPlayerController.systemSession != null ||
          plPlayerController.hasIosMount ||
          plPlayerController.isVerificationSession ||
          plPlayerController.isLocalVerification) {
        return;
      }
      final closedPlayerSession = plPlayerController.playbackSessionId;
      // 等待期间保持隔离；确认仍是同一页面、内容、票据和播放身份后再恢复。
      await _restoreVerificationPlaybackTransient(state);
      if (!restoreCurrent() ||
          plPlayerController.playbackSessionId != closedPlayerSession ||
          plPlayerController.systemSession != null ||
          plPlayerController.hasIosMount ||
          plPlayerController.isVerificationSession ||
          plPlayerController.isLocalVerification) {
        return;
      }
      ++_localVerificationRequestId;
      ++_localVerificationSessionId;
      _localVerification = null;
      _clearDashVerificationHandoff();
      _restoreVerificationTransientState(state, restorePlayback: false);
      if (!state.canRestore) {
        _autoPlay.value = state.autoPlay;
        videoState.value = state.videoState;
        return;
      }
      _autoPlay.value = state.autoPlay;
      playedTime = state.position ?? playedTime;
      defaultST = state.position ?? defaultST;
      _playbackIntent = state.wasPlaying;
      _playbackStarted = state.wasPlaying;
      await playerInit(
        autoplay: state.wasPlaying,
        shouldContinue: () => _pageHiddenTick == hiddenTick,
        onInitSuccess: () {
          plPlayerController.videoFit.value = state.videoFit;
        },
      );
    } finally {
      if (identical(_restoringVerification, state)) {
        _restoringVerification = null;
        _restoringVerificationDone = null;
      }
      done.complete();
    }
  }

  Future<void> exitLocalVerification() async {
    final state = _localVerification;
    if (state == null) return;
    await _restoreOriginalAfterVerification(state);
  }

  void _bindIosPipHandlers() {
    plPlayerController.setIosPipHandlers(
      owner: this,
      restore: _confirmIosPipRestore,
      enterFromEdr: _enterIosPipFromMpvEdr,
    );
  }

  void onPageShown() {
    _pageShown = true;
    if (Platform.isIOS) {
      _bindIosPipHandlers();
      plPlayerController.setSubtitleDelay(
        Duration(milliseconds: subtitleDelayMs.value),
      );
      final monitor = plPlayerController.iosDisplay;
      if (monitor != null) {
        unawaited(monitor.refresh(force: true).then<void>((_) {}));
      }
    }
  }

  /// 页面离开或失去前台时，取消待验证请求并退出样片会话，不抢回播放。
  void onPageHidden() {
    // Read the page's time before cancellation releases its engine. Position
    // listeners may still be a tick behind, especially just after a seek.
    if (IosPlayerOptions.current.enabled && !_isControlledVerification) {
      if (videoState.value && plPlayerController.cid == cid.value) {
        final position = plPlayerController.currentPosition;
        if (position > Duration.zero) playedTime = position;
      } else if (autoPlay &&
          !_playbackStarted &&
          (_playbackIntent || isQuerying)) {
        playerStatus = PlayerStatus.playing;
      }
    }
    videoState.value = false;
    _pageShown = false;
    ++_iosPipRequestId;
    _iosPipSwitching = false;
    _activeIosPipAutoRequest = 0;
    ++_pageHiddenTick;
    ++_localVerificationRequestId;
    _clearDashVerificationHandoff();
    _cancelIosRecovery(reason: '页面已隐藏');
    final state = _localVerification;
    if (state == null) return;
    ++_localVerificationSessionId;
    _localVerification = null;
    _restoreVerificationTransientState(state);
    playedTime = state.position ?? playedTime;
    defaultST = state.position ?? defaultST;
    playerStatus = state.wasPlaying ? PlayerStatus.playing : PlayerStatus.paused;
    if (plPlayerController.systemFor(videoPlayerKey) != null &&
        _isControlledVerification) {
      unawaited(plPlayerController.stopHdrOutput());
    }
    plPlayerController.cancelOpening(videoPlayerKey);
  }

  bool _iosPipSystemCandidateReady() {
    if (!Platform.isIOS ||
        isClosed ||
        isFileSource ||
        plPlayerController.isLive ||
        plPlayerController.onlyPlayAudio.value ||
        _isControlledVerification ||
        _localVerification != null ||
        plPlayerController.isVerificationSession ||
        plPlayerController.isLocalVerification) {
      return false;
    }
    final selection = _selection;
    if (selection == null) return false;
    final mode = selection.dolbyMode;
    final capabilities = plPlayerController.iosCapabilities(
      container: VerificationContainer.dashFmp4,
    );
    final dash = _createDashSource(
      playback: _playbackId,
      content: cid.value,
    );
    if (!plPlayerController.canPrepareSystemTrack(selection, capabilities, dash)) return false;
    final ctx = _iosRecoveryContext;
    if (ctx == null || !_iosRecoveryContentMatches(ctx)) return false;
    final token = capabilities.capabilityVersion;
    final freshVersion = _iosCapabilityVersionId(token);
    if (_iosRecovery.capabilityVersion != freshVersion) return true;
    final playback = PlaybackCandidate(
      selection,
      VideoOutputKind.avPlayerLayer,
      dolbyMode: mode,
      verificationContainer: VerificationContainer.hlsFmp4,
    );
    final candidate = RecoveryCandidate.fromPlayback(
      playback,
      audioTrackId: ctx.audioTrackId,
      audioCodec: ctx.audioCodec,
      colorProcessing: _iosAttemptColorProcessing(playback, selection),
      label: _iosAttemptLabel(playback, selection),
    );
    final record = _iosRecovery.recordFor(candidate);
    return record == null || (!record.blocked && !record.attempted);
  }

  bool _iosPipPageOwned() {
    if (isClosed || !_isPageControllerCurrent()) return false;
    final system = plPlayerController.systemSession;
    if (system != null &&
        plPlayerController.systemFor(videoPlayerKey) == null) {
      return false;
    }
    if (plPlayerController.hasIosMount &&
        plPlayerController.mountFor(videoPlayerKey) == null) {
      return false;
    }
    return true;
  }

  Future<bool> _enterIosPipFromMpvEdr({required bool autoEnter}) async {
    if (!Platform.isIOS || isClosed) return false;
    if (plPlayerController.isVerificationSession ||
        plPlayerController.isLocalVerification ||
        _isControlledVerification) {
      if (!autoEnter && _pageShown) {
        SmartDialog.showToast('验证播放不支持画中画');
      }
      return false;
    }
    if (plPlayerController.playbackBackend != PlaybackBackend.iosMpvEdr) {
      return false;
    }
    if (plPlayerController.isIosPipActive) return false;
    if (!_pageShown || !_iosPipPageOwned()) return false;
    final autoRequestId = autoEnter
        ? plPlayerController.iosAutoPipRequestId
        : null;
    if (autoEnter &&
        (autoRequestId == null ||
            !plPlayerController.isIosAutoPipRequestCurrent(autoRequestId))) {
      return false;
    }
    if (_iosPipSwitching) {
      final activeAuto = _activeIosPipAutoRequest;
      if (activeAuto == 0 ||
          plPlayerController.isIosAutoPipRequestCurrent(activeAuto)) {
        return false;
      }
      // 旧自动请求已失效（例如退后台后迅速回前台），允许新请求取代。
    }
    final request = ++_iosPipRequestId;
    _iosPipSwitching = true;
    _activeIosPipAutoRequest = autoEnter ? (autoRequestId ?? 0) : 0;

    final content = cid.value;
    final contentAid = aid;
    final contentBvid = bvid;
    final contentEp = epId;
    final contentSeason = seasonId;
    final selectionId = _selectionId;
    final selection = _selection;
    final selectionCapabilities = _selectionCapabilities;
    final playbackId = _playbackId;
    final hiddenTick = _pageHiddenTick;

    bool pageBound() =>
        !isClosed &&
        request == _iosPipRequestId &&
        _isPageControllerCurrent() &&
        _pageShown &&
        _pageHiddenTick == hiddenTick &&
        _iosPipPageOwned();

    bool contentBound() =>
        cid.value == content &&
        aid == contentAid &&
        bvid == contentBvid &&
        epId == contentEp &&
        seasonId == contentSeason;

    bool autoRequestValid() =>
        !autoEnter ||
        (autoRequestId != null &&
            plPlayerController.isIosAutoPipRequestCurrent(autoRequestId) &&
            !plPlayerController.visible);

    bool boundBeforeOpen() =>
        pageBound() &&
        contentBound() &&
        _selectionId == selectionId &&
        identical(_selection, selection) &&
        identical(_selectionCapabilities, selectionCapabilities) &&
        _playbackId == playbackId &&
        autoRequestValid();

    try {
      final monitor = plPlayerController.iosDisplay;
      if (monitor != null) {
        await monitor.refresh(force: true);
      }
      if (!boundBeforeOpen()) return false;
      if (plPlayerController.playbackBackend == PlaybackBackend.avPlayerFormal) {
        final system = plPlayerController.systemFor(videoPlayerKey);
        if (system == null) return false;
        return await plPlayerController.startIosSystemPip(
          system,
          autoEnter: autoEnter,
        );
      }
      if (plPlayerController.playbackBackend != PlaybackBackend.iosMpvEdr) {
        return false;
      }
      if (!_iosPipSystemCandidateReady()) {
        if (!autoEnter && _pageShown) {
          SmartDialog.showToast('当前画质没有已验证的画中画兼容路径，已保持主画面播放');
        }
        return false;
      }
      final ctx = _iosRecoveryContext;
      final current = plPlayerController.currentPosition;
      final position = current > Duration.zero
          ? current
          : ctx != null && _iosRecoveryContentMatches(ctx)
          ? _captureIosRecoveryPosition(ctx)
          : (playedTime ?? defaultST ?? plPlayerController.openedSeek);
      final wasPlaying =
          plPlayerController.enginePlaying ||
          plPlayerController.playerStatus.isPlaying ||
          _playbackIntent;
      final currentSelection = _selection;
      if (currentSelection != null) {
        final freshCapabilities = plPlayerController.iosCapabilities(
          container: VerificationContainer.dashFmp4,
        );
        _selection = TrackSelection(
          currentSelection.requested,
          currentSelection.video,
          metadata: currentSelection.metadata,
          capabilities: freshCapabilities,
          diagnostics: currentSelection.diagnostics,
        );
        _selectionCapabilities = freshCapabilities;
      }
      final openContent = cid.value;
      final openSelectionId = _selectionId;
      final beforeInitPlayback = _playbackId;
      defaultST = position;
      playedTime = position;
      _playbackIntent = wasPlaying;
      _autoPlay.value = true;
      int? initializedPlayback;
      await playerInit(
        autoplay: wasPlaying,
        onInitSuccess: () => initializedPlayback = _playbackId,
      );
      if (!pageBound() ||
          !contentBound() ||
          openContent != cid.value ||
          openSelectionId != _selectionId ||
          !autoRequestValid()) {
        return false;
      }
      if (initializedPlayback == null || initializedPlayback != _playbackId) {
        if (initializedPlayback == null &&
            _playbackId == beforeInitPlayback + 1 &&
            !autoEnter &&
            _pageShown) {
          SmartDialog.showToast('系统画中画兼容输出启动失败，已保持主画面播放');
        }
        return false;
      }
      final system = plPlayerController.systemFor(videoPlayerKey);
      if (system == null ||
          plPlayerController.playbackBackend !=
              PlaybackBackend.avPlayerFormal ||
          system.input.isLocalVerification) {
        if (!autoEnter && _pageShown) {
          SmartDialog.showToast('系统画中画兼容输出未能启用，已保持主画面播放');
        }
        return false;
      }
      if (!autoRequestValid()) return false;
      return await plPlayerController.startIosSystemPip(
        system,
        autoEnter: autoEnter,
      );
    } finally {
      if (request == _iosPipRequestId) {
        _iosPipSwitching = false;
        _activeIosPipAutoRequest = 0;
      }
    }
  }

  Future<bool> _confirmIosPipRestore(
    SystemPlayerSession system,
    int requestId,
  ) async {
    if (!Platform.isIOS || isClosed || !_pageShown) return false;
    if (_isControlledVerification ||
        plPlayerController.isVerificationSession ||
        plPlayerController.isLocalVerification) {
      return false;
    }
    if (plPlayerController.playbackBackend != PlaybackBackend.avPlayerFormal ||
        !identical(plPlayerController.systemFor(videoPlayerKey), system) ||
        system.input.isLocalVerification) {
      return false;
    }
    final deadline = DateTime.now().add(const Duration(milliseconds: 2200));
    var frameWaited = false;
    while (DateTime.now().isBefore(deadline)) {
      if (isClosed ||
          !_pageShown ||
          system.released ||
          !identical(plPlayerController.systemFor(videoPlayerKey), system) ||
          system.state.pipRestoreRequestId != requestId ||
          plPlayerController.playbackBackend != PlaybackBackend.avPlayerFormal) {
        return false;
      }
      final visible =
          WidgetsBinding.instance.lifecycleState ==
              AppLifecycleState.resumed &&
          plPlayerController.visible &&
          plPlayerController.isCurrentVideoPage &&
          videoPlayerKey.currentContext != null &&
          videoState.value;
      if (visible &&
          system.state.itemReady &&
          system.state.layerReady) {
        if (frameWaited) return true;
        try {
          await WidgetsBinding.instance.endOfFrame.timeout(
            const Duration(milliseconds: 400),
          );
        } on Object {
          frameWaited = false;
          continue;
        }
        frameWaited = true;
        continue;
      }
      frameWaited = false;
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    return false;
  }
  // 实际活跃播放身份，切集、取消或新播放器打开后旧回调失效。
  int _playbackId = 0;
  // 实际播放意图：首帧未播放时可保留自动播放意图，暂停后不再自动播放。
  bool _playbackIntent = false;
  bool _playbackStarted = false;
  bool _pageShown = true;
  bool _iosPipSwitching = false;
  int _iosPipRequestId = 0;
  int _activeIosPipAutoRequest = 0;
  int? _requestedVideoQa;
  VideoQuality? _playedVideoQa;
  bool _manualVideoQa = false;
  bool _hdr125Attempted = false;
  bool _hdrFallbackLatched = false;
  bool _hdrFallback125Tried = false;
  bool _hdrFallbackSdrTried = false;
  bool _hdrRecoveryUsed = false;
  bool _hdrRecovering = false;
  int _displayQueryAttempt = -1;

  // iOS 正常在线点播的统一恢复状态。账本只在内存中记录失败组合，不写偏好、
  // 不保存真实地址，也不会把一次失败写成设备永久不可用。
  final RecoveryLedger _iosRecovery = RecoveryLedger();
  final Map<String, int> _iosCapabilityVersionIds = {};
  int _iosCapabilityVersionSeq = 0;
  String? _iosRecoveryContentId;
  String? _lastObservedIosCapabilityToken;
  String? _pendingIosCapabilityToken;
  Timer? _iosCapabilityTimer;
  _IosRecoveryContext? _iosRecoveryContext;
  _IosActiveRecovery? _activeIosRecovery;
  int _iosRecoveryRunId = 0;
  int _iosRecoveryAttemptSeq = 0;
  Completer<void>? _iosAttemptCancel;
  int _iosTerminalRunId = -1;
  DialogRoute<void>? _iosFailureDialogRoute;
  // 同一 DashSource 的续期状态只随该数据源存活，不跨会话保存或共享真实地址。
  final Expando<_DashRenewalState> _dashRenewalStates =
      Expando<_DashRenewalState>();

  int _iosCapabilityVersionId(String token) {
    final existing = _iosCapabilityVersionIds[token];
    if (existing != null) return existing;
    final id = ++_iosCapabilityVersionSeq;
    _iosCapabilityVersionIds[token] = id;
    return id;
  }

  String get _iosRecoveryContentKey =>
      'cid=${cid.value};aid=$aid;bvid=$bvid;ep=${epId ?? ''};season=${seasonId ?? ''}';

  bool _iosRecoveryContentMatches(_IosRecoveryContext ctx) =>
      !isClosed &&
      cid.value == ctx.cid &&
      aid == ctx.aid &&
      bvid == ctx.bvid &&
      epId == ctx.epId &&
      seasonId == ctx.seasonId &&
      _playbackId == ctx.playbackId;

  bool _iosRecoveryRunCurrent(_IosRecoveryContext ctx, int run) =>
      !isClosed &&
      _iosRecoveryContext == ctx &&
      _iosRecoveryRunId == run &&
      ctx.runId == run &&
      _iosRecoveryContentMatches(ctx);

  _IosActiveRecovery? _iosActiveRecoveryFor(
    _IosRecoveryContext ctx,
    int run,
    int attemptSeq,
    RecoveryTicket baseTicket,
  ) {
    final active = _activeIosRecovery;
    if (active == null) return null;
    if (!identical(active.ctx, ctx) ||
        active.run != run ||
        active.attemptSeq != attemptSeq ||
        !identical(active.baseTicket, baseTicket)) {
      return null;
    }
    return active;
  }

  void _cancelIosRecoveryAttempt(
    _IosRecoveryContext ctx,
    int run,
    int attemptSeq,
    RecoveryTicket baseTicket, {
    String reason = '已取消',
  }) {
    final active = _iosActiveRecoveryFor(ctx, run, attemptSeq, baseTicket);
    if (active != null) {
      _activeIosRecovery = null;
      _iosRecovery.cancel(active.ticket, reason: reason);
      return;
    }
    // 这张初始化凭据只属于本次尝试；若账本已开始新链或新会话，取消不会命中。
    _iosRecovery.cancel(baseTicket, reason: reason);
  }

  void _cancelIosRecovery({String reason = '已取消'}) {
    ++_iosRecoveryRunId;
    _dismissIosFailureDialog();
    _iosRecoveryContext?.report.freezeOpenDuration();
    _iosRecoveryContext = null;
    _activeIosRecovery = null;
    _iosCapabilityTimer?.cancel();
    _iosCapabilityTimer = null;
    _pendingIosCapabilityToken = null;
    final cancel = _iosAttemptCancel;
    _iosAttemptCancel = null;
    if (cancel != null && !cancel.isCompleted) cancel.complete();
    _iosRecovery.stop(reason: reason);
    plPlayerController.cancelOpening(videoPlayerKey);
  }

  void _onIosDisplayCapabilitiesChanged() {
    if (!Platform.isIOS || isClosed || isFileSource || _isControlledVerification) {
      return;
    }
    final token = plPlayerController.iosCapabilities().capabilityVersion;
    if (token == _lastObservedIosCapabilityToken) return;
    _pendingIosCapabilityToken = token;
    _iosCapabilityTimer?.cancel();
    _iosCapabilityTimer = Timer(const Duration(milliseconds: 600), () {
      if (isClosed || token != _pendingIosCapabilityToken) return;
      if (!plPlayerController.visible ||
          plPlayerController.isIosPipHolding ||
          !_pageShown) {
        // 后台、锁屏或画中画期间不采用不可见快照，避免在不可见时重启输出；
        // 回到前台后的显示刷新会重新触发能力评估。
        return;
      }
      _pendingIosCapabilityToken = null;
      _lastObservedIosCapabilityToken = token;
      final ctx = _iosRecoveryContext;
      final activePlaying =
          ctx != null &&
          _iosRecoveryContentMatches(ctx) &&
          (plPlayerController.enginePlaying ||
              plPlayerController.isRecoveringIosForeground);
      if (activePlaying) {
        // 稳定播放中不抢占当前输出，也不让账本作废仍在使用的运行期票据；
        // 等下次失败、显式重试或重新选轨时再采用新能力版本重算。
        return;
      }
      final version = _iosCapabilityVersionId(token);
      final adopted = _iosRecovery.observeCapabilityVersion(
        version,
        confirmed: true,
      );
      if (!adopted) return;
      if (ctx == null || !_iosRecoveryContentMatches(ctx)) return;
      if (_iosRecovery.isTerminal || !plPlayerController.enginePlaying) {
        unawaited(_restartIosRecoveryForCapability(ctx));
      }
    });
  }

  Future<void> _restartIosRecoveryForCapability(
    _IosRecoveryContext ctx,
  ) async {
    if (!_iosRecoveryContentMatches(ctx)) return;
    if (!plPlayerController.visible ||
        plPlayerController.isIosPipHolding ||
        !_pageShown) {
      return;
    }
    final position = _captureIosRecoveryPosition(ctx);
    final wasPlaying = _captureIosRecoveryWasPlaying();
    _cancelIosRecovery(reason: '显示能力已变化');
    if (isClosed) return;
    defaultST = position;
    playedTime = position;
    _playbackIntent = wasPlaying;
    _autoPlay.value = true;
    if (!await _selectTrack(ctx.requested, manual: ctx.manual)) return;
    if (isClosed) return;
    await playerInit(autoplay: wasPlaying);
  }

  Duration? _captureIosRecoveryPosition(_IosRecoveryContext ctx) {
    final current = plPlayerController.currentPosition;
    if (current > Duration.zero) return current;
    final last = plPlayerController.recoveryPosition;
    if (last > Duration.zero) return last;
    return ctx.position ?? playedTime ?? defaultST ?? plPlayerController.openedSeek;
  }

  bool _captureIosRecoveryWasPlaying() {
    if (plPlayerController.enginePlaying) return true;
    if (plPlayerController.recoveryWasPlaying) return true;
    if (plPlayerController.playerStatus.isPlaying) return true;
    return _playbackIntent;
  }

  void _resetTrackState() {
    _selection = null;
    _selectionCapabilities = null;
    _requestedVideoQa = null;
    _playedVideoQa = null;
    _manualVideoQa = false;
    _hdr125Attempted = false;
    _hdrFallbackLatched = false;
    _hdrFallback125Tried = false;
    _hdrFallbackSdrTried = false;
    _hdrRecoveryUsed = false;
    _hdrRecovering = false;
    _displayQueryAttempt = -1;
    _playbackIntent = false;
    _playbackStarted = false;
    _clearManualQualityBaseline();
  }

  _TrackStateSnapshot _captureTrackState() => _TrackStateSnapshot(
    playbackId: _playbackId,
    currentVideoQa: currentVideoQa.value,
    cacheVideoQa: plPlayerController.cacheVideoQa,
    requestedVideoQa: _requestedVideoQa,
    playedVideoQa: _playedVideoQa,
    manualVideoQa: _manualVideoQa,
    selection: _selection,
    selectionCapabilities: _selectionCapabilities,
    firstVideo: firstVideo,
    videoUrl: videoUrl,
    audioUrl: audioUrl,
    audioQa: currentAudioQa,
    decodeFormats: currentDecodeFormats,
    hdr125Attempted: _hdr125Attempted,
    hdrFallbackLatched: _hdrFallbackLatched,
    hdrFallback125Tried: _hdrFallback125Tried,
    hdrFallbackSdrTried: _hdrFallbackSdrTried,
    hdrRecoveryUsed: _hdrRecoveryUsed,
    hdrRecovering: _hdrRecovering,
    playbackIntent: _playbackIntent,
    playbackStarted: _playbackStarted,
    autoPlay: _autoPlay.value,
    videoState: videoState.value,
    playedTime: playedTime,
    defaultST: defaultST,
  );

  void _restoreTrackState(_TrackStateSnapshot snapshot) {
    currentVideoQa.value = snapshot.currentVideoQa;
    plPlayerController.cacheVideoQa = snapshot.cacheVideoQa;
    _requestedVideoQa = snapshot.requestedVideoQa;
    _playedVideoQa = snapshot.playedVideoQa;
    _manualVideoQa = snapshot.manualVideoQa;
    _selection = snapshot.selection;
    _selectionCapabilities = snapshot.selectionCapabilities;
    firstVideo = snapshot.firstVideo;
    videoUrl = snapshot.videoUrl;
    audioUrl = snapshot.audioUrl;
    currentAudioQa = snapshot.audioQa;
    currentDecodeFormats = snapshot.decodeFormats;
    _hdr125Attempted = snapshot.hdr125Attempted;
    _hdrFallbackLatched = snapshot.hdrFallbackLatched;
    _hdrFallback125Tried = snapshot.hdrFallback125Tried;
    _hdrFallbackSdrTried = snapshot.hdrFallbackSdrTried;
    _hdrRecoveryUsed = snapshot.hdrRecoveryUsed;
    _hdrRecovering = snapshot.hdrRecovering;
    if (_playbackId != snapshot.playbackId) {
      _playbackIntent = snapshot.playbackIntent;
      _playbackStarted = snapshot.playbackStarted;
      _autoPlay.value = snapshot.autoPlay;
      videoState.value = snapshot.videoState;
      playedTime = snapshot.playedTime;
      defaultST = snapshot.defaultST;
      // 让失败播放器的延迟回调失效，避免覆盖已恢复的状态。
      ++_playbackId;
    }
  }

  void _clearManualQualityBaseline() {
    _manualQualityBaseline = null;
    _manualQualitySelection = -1;
    _manualQualityContent = -1;
  }

  void _onPlaybackStatusChanged(PlayerStatus status) {
    if ((IosPlayerOptions.current.enabled && !_pageShown) ||
        _isControlledVerification) {
      return;
    }
    if (status.isPlaying) {
      _playbackIntent = true;
      _playbackStarted = true;
    } else if (status.isCompleted || _playbackStarted) {
      // 忽略播放器打开时的初始暂停事件，只记录真正的播放/暂停切换。
      _playbackIntent = false;
    }
  }

  VideoItem findVideoByQa(int qa) => VideoUtils.findTargetVideo(
    data.dash!.video!,
    qa,
    null,
    data.supportFormats,
    [currentDecodeFormats, ...preferCodecs],
  ).$4;

  Future<bool> _selectTrack(
    int requested, {
    bool manual = false,
    bool forceSdr = false,
    bool allowDolby = true,
  }) async {
    if (_isControlledVerification) return false;
    ++_localVerificationRequestId;
    final attempt = ++_selectionId;
    final content = cid.value;
    bool current() =>
        !isClosed && attempt == _selectionId && content == cid.value;
    final isWindows = Platform.isWindows;
    final isIos = Platform.isIOS;
    final selectable = isWindows || isIos;
    final isIosNormalOnline =
        isIos &&
        !isFileSource &&
        !plPlayerController.isLive &&
        !plPlayerController.onlyPlayAudio.value;
    final rangeMode = isIosNormalOnline
        ? Pref.dynamicRangeMode
        : DynamicRangeMode.auto;
    if (isIos) {
      final monitor = plPlayerController.iosDisplay;
      if (monitor != null && !monitor.value.reported) {
        await monitor.refresh();
        if (!current()) return false;
        _displayQueryAttempt = attempt;
      }
      await plPlayerController.resolveIosDeviceModel();
      if (!current()) return false;
    }
    final tracks = data.dash!.video!
        .where(
          (e) =>
              e.playUrls.isNotEmpty &&
              VideoDecodeFormatType.tryParse(e.codecs) != null,
        )
        .toList();
    final codecs = [
      if (manual || _playedVideoQa != null) currentDecodeFormats,
      ...preferCodecs,
    ];
    TrackSelection? choice;
    final verifiedVideoUris = <VideoItem, Uri>{};
    PlaybackCapabilities? selectedCapabilities;
    final diagnostics = <String>[
      if (tracks.isNotEmpty) '可用档位 ${tracks.availableVideoQualities.join("/")}',
    ];
    if (selectable && tracks.isNotEmpty) {
      final capabilities = isWindows
          ? PlaybackCapabilities.windowsDesktop
          : isIos
          ? plPlayerController.iosCapabilities(
              container: VerificationContainer.dashFmp4,
            )
          : PlaybackCapabilities.texture;
      final forceSdrByMode =
          isIosNormalOnline && rangeMode == DynamicRangeMode.forceSdr;
      final avoidHdr =
          forceSdr ||
          forceSdrByMode ||
          (!manual && _hdrFallbackLatched);
      final effectiveCapabilities = avoidHdr
          ? PlaybackCapabilities.texture
          : capabilities;
      selectedCapabilities = effectiveCapabilities;
      if (isIosNormalOnline) {
        diagnostics.add('视频动态范围策略 ${rangeMode.label}');
      }
      final verified = <VideoItem, StreamMetadata>{};
      bool canUseSystemPrecheck(DolbyPlayback mode) =>
          isIos &&
          !avoidHdr &&
          mode != DolbyPlayback.hdr10 &&
          mode != DolbyPlayback.hlg &&
          effectiveCapabilities.canPrepareSystemPlayback(mode);
      bool canUseCandidateRoute(TrackSelection candidate) {
        if (PlaybackPolicy.candidates(
          candidate,
          effectiveCapabilities,
        ).isNotEmpty) {
          return true;
        }
        final mode = candidate.dolbyMode;
        if (mode == null) {
          return isIosNormalOnline && plPlayerController.allowIosSystemHdr &&
              SystemHdr.canProbe(candidate, effectiveCapabilities);
        }
        if (mode != DolbyPlayback.profile5 &&
            candidate.metadata?.hasVerifiedBaseLayer != true) {
          return false;
        }
        return canUseSystemPrecheck(mode);
      }

      final canTryDvOutput =
          isWindows ||
          (effectiveCapabilities.canUseEdr &&
              (effectiveCapabilities.pq || effectiveCapabilities.hlg)) ||
          const [
            DolbyPlayback.profile5,
            DolbyPlayback.profile81,
            DolbyPlayback.profile84,
          ].any(canUseSystemPrecheck);
      final exactRequested = tracks.any(
        (e) => e.id == requested && TrackSelection.ordinary(e),
      );
      final preferDv =
          isIosNormalOnline && rangeMode == DynamicRangeMode.preferDolbyVision;
      final wantDv =
          allowDolby &&
          !avoidHdr &&
          canTryDvOutput &&
          TrackSelection.tryDolby(requested, manual: manual) &&
          (!exactRequested || (!manual && preferDv));
      if (wantDv) {
        final dvTracks = tracks.where(
          (e) => e.id <= requested && TrackSelection.dolby(e),
        );
        if (dvTracks.isEmpty) {
          diagnostics.add('接口未返回可用的杜比视界轨道');
        } else {
          for (final dv in dvTracks.take(2)) {
            if (!current()) return false;
            final probe = await probeDv(
              dv,
              preferredUrl: VideoUtils.getCdnUrl(dv.playUrls),
              isCancelled: () => !current(),
            );
            if (!current()) return false;
            diagnostics.add(probe.report);
            final meta = probe.metadata;
            final uri = probe.playbackUri;
            final mode = DolbyPlayback.fromMetadata(meta);
            if (meta != null && mode != null && uri != null) {
              verified[dv] = meta;
              // Keep the exact URI that produced these initialization bytes.
              // It is never mixed with another track or another CDN.
              verifiedVideoUris[dv] = uri;
              if (isWindows) break;
              final candidate = TrackSelection(
                requested,
                dv,
                metadata: meta,
                capabilities: effectiveCapabilities,
              );
              if (canUseCandidateRoute(candidate)) {
                break;
              }
            }
          }
        }
      }
      final independentHdr = tracks.any(
        (e) =>
            e.id == VideoQuality.hdr.code &&
            !TrackSelection.dolby(e) &&
            e.playUrls.isNotEmpty &&
            VideoDecodeFormatType.tryParse(e.codecs) != null,
      );
      final canUseHdrOutput =
          isWindows ||
          (capabilities.canUseEdr && (capabilities.pq || capabilities.hlg)) ||
          (isIosNormalOnline && plPlayerController.allowIosSystemHdr &&
              SystemHdr.eligible(effectiveCapabilities));
      final hasHdrHint =
          data.supportFormats?.any(
                (e) => e.quality == VideoQuality.hdr.code,
              ) ==
              true ||
          tracks.any(
            (e) =>
                e.id == VideoQuality.hdrVivid.code ||
                TrackSelection.dolby(e),
          ) ||
          requested == VideoQuality.hdr.code ||
          requested == VideoQuality.dolbyVision.code ||
          requested == VideoQuality.hdrVivid.code;
      final wantsHdrSupplement =
          isIosNormalOnline &&
          (rangeMode == DynamicRangeMode.preferHdr ||
              rangeMode == DynamicRangeMode.preferDolbyVision);
      if (!manual &&
          !avoidHdr &&
          !forceSdrByMode &&
          !independentHdr &&
          (!exactRequested || wantsHdrSupplement) &&
          !plPlayerController.onlyPlayAudio.value &&
          requested >= VideoQuality.hdr.code &&
          canUseHdrOutput &&
          (hasHdrHint || wantsHdrSupplement) &&
          !_hdr125Attempted) {
        _hdr125Attempted = true;
        // 自动模式下，清单缺少独立 125 档时只补取一次，失败回退普通画质。
        try {
          final result = await _getVideoUrl(
            VideoQuality.hdr.code,
          ).timeout(const Duration(seconds: 4));
          if (!current()) return false;
          if (result case Success(:final response)) {
            final extra = response.dash?.video
                ?.where(
                  (e) =>
                      e.id == VideoQuality.hdr.code &&
                      !TrackSelection.dolby(e) &&
                      e.playUrls.isNotEmpty &&
                      VideoDecodeFormatType.tryParse(e.codecs) != null,
                )
                .toList();
            tracks.merge(extra);
            data.dash!.video!.merge(extra);
            diagnostics.add(
              extra?.isNotEmpty == true ? '已补取独立 HDR 轨道' : '接口未返回独立 HDR 轨道',
            );
          } else {
            diagnostics.add('独立 HDR 请求失败');
          }
        } catch (_) {
          if (!current()) return false;
          diagnostics.add('独立 HDR 请求超时或失败');
        }
      }
      choice = TrackSelection.choose(
        tracks: tracks,
        requested: requested,
        codecs: codecs,
        manual: manual,
        allowDolby: allowDolby && !forceSdrByMode && !forceSdr,
        verified: verified,
        diagnostics: diagnostics,
        canPlay: canUseCandidateRoute,
        capabilities: effectiveCapabilities,
        rangeMode: rangeMode,
      );
    }
    if (choice?.dolbyMode != null &&
        !verifiedVideoUris.containsKey(choice!.video)) {
      diagnostics.add('杜比视界播放地址未验证');
      choice = null;
    }
    if (tracks.isEmpty || (selectable && choice == null)) {
      SmartDialog.showToast(
        selectable && manual
            ? '所选画质不可用，已恢复原选择'
            : '没有可安全播放的视频轨道，请选择其他画质',
      );
      if (!manual) {
        videoUrl = null;
        audioUrl = null;
        _selection = null;
        _selectionCapabilities = null;
        videoState.value = false;
        _autoPlay.value = false;
      } else {
        currentVideoQa.value = firstVideo.quality;
        if (selectable) {
          plPlayerController.cacheVideoQa =
              _requestedVideoQa ?? firstVideo.quality.code;
        }
      }
      return false;
    }
    _selection = choice;
    _selectionCapabilities = selectable ? selectedCapabilities : null;
    firstVideo =
        choice?.video ??
        VideoUtils.findTargetVideo(
          tracks,
          requested,
          null,
          data.supportFormats,
          codecs,
        ).$4;
    currentDecodeFormats = VideoDecodeFormatType.fromString(firstVideo.codecs!);
    currentVideoQa.value = firstVideo.quality;
    if (selectable) {
      _requestedVideoQa = requested;
      _manualVideoQa = manual;
      _playedVideoQa = firstVideo.quality;
      if (manual && choice?.requiresHdrOutput == true) {
        _hdrFallbackLatched = false;
        _hdrFallback125Tried = false;
        _hdrFallbackSdrTried = false;
        _hdrRecoveryUsed = false;
      }
    }
    // 新轨道已选中，旧播放器后续的失败回调不再属于当前播放。
    ++_playbackId;
    _cancelIosRecovery(reason: '已切换视频轨道');
    _setVideoHeight();
    final verifiedUri = choice != null
        ? verifiedVideoUris[choice.video]
        : null;
    videoUrl = choice?.dolbyMode != null && verifiedUri != null
        ? verifiedUri.toString()
        : VideoUtils.getCdnUrl(firstVideo.playUrls);
    return true;
  }

  // 原生输出选中的音轨单独打开时，需要重新建立输出并保留原选择。
  // 缓存视频没有在线画质列表可用于重选。
  bool get reopenForAudioMode =>
      IosPlayerOptions.current.includeSdr ||
      (plPlayerController.dataSource.selection?.requiresHdrOutput == true &&
          (Platform.isWindows || Platform.isIOS)) ||
      (Platform.isWindows &&
          isFileSource &&
          (firstVideo.id == VideoQuality.dolbyVision.code ||
              firstVideo.id == VideoQuality.hdr.code));

  Future<bool> updatePlayer() async {
    if (_isControlledVerification) {
      SmartDialog.showToast('请先退出验证');
      return false;
    }
    final content = cid.value;
    final contentBvid = bvid;
    final contentAid = aid;
    final displayed = currentVideoQa.value;
    if (displayed == null) return false;
    final selectable = Platform.isWindows || Platform.isIOS;
    final bool manual;
    final int requested;
    if (selectable) {
      final previous = _playedVideoQa;
      final changed = previous != null && displayed.code != previous.code;
      manual = changed || _manualVideoQa || _manualQualityBaseline != null;
      requested = changed
          ? displayed.code
          : (_requestedVideoQa ?? displayed.code);
    } else {
      manual = true;
      requested = displayed.code;
    }
    final hasEngine = plPlayerController.hasEngine;
    final play = hasEngine
        ? plPlayerController.enginePlaying || _playbackIntent
        : _autoPlay.value;
    final currentPos = hasEngine ? plPlayerController.currentPosition : null;
    final selectFuture = _selectTrack(requested, manual: manual);
    final attempt = _selectionId;
    if (!await selectFuture) return false;
    if (isClosed ||
        _isControlledVerification ||
        attempt != _selectionId ||
        content != cid.value ||
        contentBvid != bvid ||
        contentAid != aid) {
      return false;
    }
    _autoPlay.value = true;
    if (currentPos != null) {
      playedTime = currentPos;
      defaultST = currentPos;
    }
    plPlayerController
      ..isBuffering.value = false
      ..buffered.value = 0;
    final audio = data.dash?.audio
        ?.where((a) => a.playUrls.isNotEmpty)
        .toList();
    if (currentAudioQa != null && audio != null && audio.isNotEmpty) {
      final firstAudio = audio.firstWhere(
        (i) => i.id == currentAudioQa!.code,
        orElse: () => audio.first,
      );
      audioUrl = VideoUtils.getCdnUrl(firstAudio.playUrls, isAudio: true);
    }
    int? initializedPlayback;
    await playerInit(
      autoplay: play,
      retryIosSelection: manual,
      onInitSuccess: () {
        initializedPlayback = _playbackId;
      },
    );
    if (initializedPlayback == null ||
        initializedPlayback != _playbackId ||
        isClosed ||
        _isControlledVerification ||
        attempt != _selectionId ||
        content != cid.value) {
      return false;
    }
    return true;
  }

  String _currentAudioCodecForRecovery() {
    final code = currentAudioQa?.code;
    final list = data.dash?.audio;
    if (list == null) return '';
    for (final item in list) {
      if (item.id == code) return (item.codecs ?? '').trim().toLowerCase();
    }
    return '';
  }

  List<String> _recoveryBackupUrls(VideoItem item, String primary) {
    final seen = <String>{primary};
    final result = <String>[];
    for (final raw in item.playUrls) {
      final value = raw.trim();
      if (value.isEmpty || value == primary) continue;
      if (seen.add(value)) result.add(value);
    }
    return result;
  }

  String _iosAttemptColorProcessing(
    PlaybackCandidate candidate,
    TrackSelection selection,
  ) {
    final mode = candidate.dolbyMode;
    if (candidate.output == VideoOutputKind.avPlayerLayer) {
      return 'system:${mode?.name ?? selection.video.id}';
    }
    if (candidate.output == VideoOutputKind.iosEdr) {
      if (mode != null) {
        return '${mode.useBaseLayer ? 'base' : 'dynamic'}:${mode.name}';
      }
      return 'hdr:${selection.video.id}';
    }
    return 'sdr:${selection.video.id}';
  }

  String _iosAttemptLabel(
    PlaybackCandidate candidate,
    TrackSelection selection, {
    bool independentHdr = false,
    bool sdrFallback = false,
  }) {
    if (candidate.output == VideoOutputKind.avPlayerLayer) {
      if (!selection.requiresHdrOutput) return 'AVPlayer SDR（待核验 AVC 与 AAC）';
      return candidate.dolbyMode == null
          ? 'AVPlayer 普通 HDR（实际显示待验证）'
          : '系统原生候选（未确认原生杜比视界）';
    }
    final mode = candidate.dolbyMode;
    if (mode != null) {
      return mode.useBaseLayer
          ? '${mode.label}（未应用动态元数据）'
          : '${mode.label} 动态映射';
    }
    if (candidate.output == VideoOutputKind.iosEdr) {
      return independentHdr ? '独立 HDR 真彩 125' : 'HDR 输出';
    }
    if (sdrFallback) return 'SDR 备用轨道';
    return IosPlayerOptions.current.includeSdr ? 'Swift mpv SDR' : 'SDR 纹理输出';
  }

  List<_IosRecoveryAttempt> _buildIosRecoveryAttempts({
    required TrackSelection? initialSelection,
    required PlaybackCapabilities capabilities,
    required String? initialVideoUrl,
    required String? initialAudioUrl,
    required DashSource? dashSource,
    required int requested,
    required bool manual,
    required bool preferMpvForGain,
  }) {
    final attempts = <_IosRecoveryAttempt>[];
    if (initialSelection == null) return attempts;
    final initialVideo =
        initialVideoUrl ?? VideoUtils.getCdnUrl(initialSelection.video.playUrls);
    final initialBackups = _recoveryBackupUrls(
      initialSelection.video,
      initialVideo,
    );
    final initialAudioTrack =
        dashSource?.audio ?? _recoveryOriginalAudioTrack(initialAudioUrl);
    void addInitial(
      PlaybackCandidate candidate, {
      bool independentHdr = false,
      bool sdrFallback = false,
    }) {
      final selection = candidate.track ?? initialSelection;
      attempts.add(
        _IosRecoveryAttempt(
          selection: selection,
          playback: candidate,
          videoSource: initialVideo,
          audioSource: initialAudioUrl,
          dash: selection == initialSelection ? dashSource : null,
          colorProcessing: _iosAttemptColorProcessing(candidate, selection),
          label: _iosAttemptLabel(
            candidate,
            selection,
            independentHdr: independentHdr,
            sdrFallback: sdrFallback,
          ),
          audioTrack: initialAudioTrack,
          backupUrls: initialBackups,
        ),
      );
    }

    if (preferMpvForGain) {
      final mpv = PlaybackPolicy.matchingIosMpv(initialSelection, capabilities);
      if (mpv != null) addInitial(mpv);
    }
    final mode = initialSelection.dolbyMode;
    if (plPlayerController.canPrepareSystemTrack(
      initialSelection, capabilities, dashSource,
    )) {
      addInitial(
        PlaybackCandidate(
          initialSelection,
          VideoOutputKind.avPlayerLayer,
          dolbyMode: mode,
          verificationContainer: VerificationContainer.hlsFmp4,
        ),
      );
    }
    // A gain change is a same-track handoff. If EDR failed its masked
    // checks, restore the previously working system route at the same time.
    if (preferMpvForGain) return attempts;
    final directCandidates = PlaybackPolicy.candidates(
      initialSelection,
      capabilities,
      audioOnly: false,
      live: false,
    ).toList();
    for (final candidate in directCandidates) {
      addInitial(candidate);
    }

    if (!manual && initialSelection.requiresHdrOutput &&
        !IosPlayerOptions.current.keepHdrTrack) {
      final tracks = data.dash?.video ?? const <VideoItem>[];
      final codecs = [
        if (_playedVideoQa != null) currentDecodeFormats,
        ...preferCodecs,
      ];
      if (Pref.dynamicRangeMode != DynamicRangeMode.forceSdr &&
          requested >= VideoQuality.hdr.code) {
        final hdrItems = tracks
            .where(
              (e) =>
                  e.id == VideoQuality.hdr.code &&
                  !TrackSelection.dolby(e) &&
                  e.playUrls.isNotEmpty &&
                  VideoDecodeFormatType.tryParse(e.codecs) != null,
            )
            .toList();
        if (hdrItems.isNotEmpty) {
          final hdrItem = VideoUtils.findTargetVideo(
            hdrItems,
            VideoQuality.hdr.code,
            null,
            data.supportFormats,
            codecs,
          ).$4;
          final sameAsInitial =
              !TrackSelection.dolby(initialSelection.video) &&
              initialSelection.video.id == hdrItem.id;
          if (!sameAsInitial) {
            final selection = TrackSelection(
              requested,
              hdrItem,
              capabilities: capabilities,
              diagnostics: const ['独立 HDR 真彩备用轨道'],
            );
            final candidates = PlaybackPolicy.candidates(
              selection,
              capabilities,
              audioOnly: false,
              live: false,
            ).toList();
            if (candidates.isNotEmpty) {
              final videoSource = VideoUtils.getCdnUrl(hdrItem.playUrls);
              final backups = _recoveryBackupUrls(hdrItem, videoSource);
              for (final candidate in candidates) {
                attempts.add(
                  _IosRecoveryAttempt(
                    selection: selection,
                    playback: candidate,
                    videoSource: videoSource,
                    audioSource: initialAudioUrl,
                    dash: null,
                    colorProcessing: _iosAttemptColorProcessing(
                      candidate,
                      selection,
                    ),
                    label: _iosAttemptLabel(
                      candidate,
                      selection,
                      independentHdr: true,
                    ),
                    audioTrack: initialAudioTrack,
                    backupUrls: backups,
                  ),
                );
              }
            }
          }
        }
      }
      final ordinary = tracks
          .where(
            (e) =>
                e.id <= requested &&
                TrackSelection.ordinary(e) &&
                e.playUrls.isNotEmpty &&
                VideoDecodeFormatType.tryParse(e.codecs) != null,
          )
          .toList();
      if (ordinary.isNotEmpty) {
        final sdrItem = VideoUtils.findTargetVideo(
          ordinary,
          requested,
          null,
          data.supportFormats,
          codecs,
        ).$4;
        final sameAsInitial =
            !TrackSelection.dolby(initialSelection.video) &&
            !initialSelection.requiresHdrOutput &&
            initialSelection.video.id == sdrItem.id;
        if (!sameAsInitial) {
          final selection = TrackSelection(
            requested,
            sdrItem,
            capabilities: capabilities,
            diagnostics: const ['SDR 备用轨道'],
          );
          final candidates = PlaybackPolicy.candidates(
            selection,
            capabilities,
            audioOnly: false,
            live: false,
          ).toList();
          if (candidates.isNotEmpty) {
            final videoSource = VideoUtils.getCdnUrl(sdrItem.playUrls);
            final backups = _recoveryBackupUrls(sdrItem, videoSource);
            for (final candidate in candidates) {
              attempts.add(
                _IosRecoveryAttempt(
                  selection: selection,
                  playback: candidate,
                  videoSource: videoSource,
                  audioSource: initialAudioUrl,
                  dash: null,
                  colorProcessing: _iosAttemptColorProcessing(
                    candidate,
                    selection,
                  ),
                  label: _iosAttemptLabel(
                    candidate,
                    selection,
                    sdrFallback: true,
                  ),
                  audioTrack: initialAudioTrack,
                  backupUrls: backups,
                ),
              );
            }
          }
        }
      }
    }
    return attempts;
  }

  void _syncIosRecoveryContent(PlaybackCapabilities capabilities) {
    final content = _iosRecoveryContentKey;
    final token = capabilities.capabilityVersion;
    final version = _iosCapabilityVersionId(token);
    _iosCapabilityTimer?.cancel();
    _iosCapabilityTimer = null;
    _pendingIosCapabilityToken = null;
    _lastObservedIosCapabilityToken = token;
    if (_iosRecoveryContentId != content) {
      _iosRecoveryContentId = content;
      _iosRecovery.beginContent(content, capabilityVersion: version);
      return;
    }
    if (_iosRecovery.capabilityVersion != version) {
      _iosRecovery.observeCapabilityVersion(version, confirmed: true);
    }
  }

  PlaybackBackend _iosRecoveryBackendForOutput(VideoOutputKind output) =>
      switch (output) {
        VideoOutputKind.texture => IosPlayerOptions.current.includeSdr
            ? PlaybackBackend.iosMpvSdr : PlaybackBackend.texture,
        VideoOutputKind.windowsD3d11 => PlaybackBackend.windowsNative,
        VideoOutputKind.iosEdr => PlaybackBackend.iosMpvEdr,
        VideoOutputKind.avPlayerLayer => PlaybackBackend.avPlayerFormal,
      };

  String? _cleanIosReportText(String? value, {int max = 160}) {
    if (value == null) return null;
    final cleaned = DiagnosticsSanitizer.sanitize(value)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return null;
    return cleaned.length > max ? '${cleaned.substring(0, max)}…' : cleaned;
  }

  PlaybackFallbackReason _iosRecoveryFallbackReason(
    String text,
    RecoveryFailure? failure, {
    PlaybackFallbackReason? overrideReason,
  }) {
    if (overrideReason != null) return overrideReason;
    final lower = text.toLowerCase();
    if (lower.contains('强制 sdr') ||
        lower.contains('强制sdr') ||
        lower.contains('forcesdr')) {
      return PlaybackFallbackReason.userForcedSdr;
    }
    if (text.contains('超时') || lower.contains('timeout')) {
      return PlaybackFallbackReason.outputTimeout;
    }
    if (text.contains('屏幕') ||
        text.contains('显示器') ||
        text.contains('显示模式') ||
        text.contains('显示能力') ||
        text.contains('渲染目标') ||
        text.contains('色彩空间') ||
        text.contains('应用不在前台')) {
      return PlaybackFallbackReason.displayChanged;
    }
    if (failure != null) {
      switch (failure) {
        case RecoveryFailure.network:
        case RecoveryFailure.expired:
        case RecoveryFailure.renewal:
          return PlaybackFallbackReason.sourceUnavailable;
        case RecoveryFailure.container:
        case RecoveryFailure.decode:
          return PlaybackFallbackReason.profileUnsupported;
        case RecoveryFailure.display:
          return PlaybackFallbackReason.displayChanged;
        case RecoveryFailure.output:
          return PlaybackFallbackReason.surfaceRejected;
      }
    }
    if (text.contains('格式') ||
        text.contains('封装') ||
        text.contains('Profile') ||
        lower.contains('profile') ||
        text.contains('不支持') ||
        text.contains('解码') ||
        text.contains('杜比视界') ||
        text.contains('轨道')) {
      return PlaybackFallbackReason.profileUnsupported;
    }
    if (text.contains('网络') ||
        text.contains('地址') ||
        text.contains('过期') ||
        text.contains('续期') ||
        text.contains('分轨') ||
        text.contains('输入') ||
        text.contains('片源')) {
      return PlaybackFallbackReason.sourceUnavailable;
    }
    return PlaybackFallbackReason.surfaceRejected;
  }

  void _recordIosReportFailure(
    PlaybackReportContext report, {
    required PlaybackAttemptStage stage,
    required String? reason,
    required RecoveryFailure? failure,
    PlaybackFallbackReason? overrideReason,
  }) {
    final number = report.activeAttemptNumber;
    if (number == null) return;
    final detail = _cleanIosReportText(reason);
    report.recordFailure(
      PlaybackFailedAttempt(
        attemptNumber: number,
        failure: failure,
        fallbackReason: _iosRecoveryFallbackReason(
          detail ?? '',
          failure,
          overrideReason: overrideReason,
        ),
        stage: stage,
        addressPhase: report.activeAddressPhase,
        backend: report.activeBackend,
        outputKind: report.activeOutputKind,
        candidateLabel: report.activeCandidateLabel,
        detail: detail,
      ),
    );
  }

  Future<bool> _startIosPlaybackChain({
    required int content,
    required int playback,
    required int requested,
    required bool manual,
    required TrackSelection? initialSelection,
    required DashSource? dashSource,
    required Duration? seekTo,
    required bool shouldPlay,
    required bool retryRecovery,
    required bool retrySelection,
    required bool preferMpvForGain,
    required VoidCallback onAttemptInit,
  }) async {
    final previousCancel = _iosAttemptCancel;
    if (previousCancel != null && !previousCancel.isCompleted) {
      previousCancel.complete();
    }
    _iosRecoveryContext?.report.freezeOpenDuration();
    _dismissIosFailureDialog();
    // 新请求开始前先释放旧打开，避免旧会话的串行关闭阻塞新打开。
    plPlayerController.cancelOpening(videoPlayerKey);
    final run = ++_iosRecoveryRunId;
    _activeIosRecovery = null;
    _iosAttemptCancel = Completer<void>();
    _iosTerminalRunId = -1;
    final capabilities =
        initialSelection?.capabilities ??
        _selectionCapabilities ??
        plPlayerController.iosCapabilities(
          container: VerificationContainer.dashFmp4,
        );
    final attempts = _buildIosRecoveryAttempts(
      initialSelection: initialSelection,
      capabilities: capabilities,
      initialVideoUrl: videoUrl,
      initialAudioUrl: audioUrl,
      dashSource: dashSource,
      requested: requested,
      manual: manual,
      preferMpvForGain: preferMpvForGain,
    );
    final ctx = _IosRecoveryContext(
      cid: content,
      aid: aid,
      bvid: bvid,
      epId: epId,
      seasonId: seasonId,
      requested: requested,
      manual: manual,
      attempts: attempts,
      audioTrackId: currentAudioQa?.code.toString() ?? '',
      audioCodec: _currentAudioCodecForRecovery(),
      playbackId: playback,
      position: seekTo,
      wasPlaying: shouldPlay,
      runId: run,
      onAttemptInit: onAttemptInit,
    );
    _iosRecoveryContext = ctx;
    plPlayerController.bindPlaybackReportContext(ctx.report);
    _syncIosRecoveryContent(capabilities);
    if (attempts.isEmpty) {
      _handleIosRecoveryExhausted(ctx, run, '没有可用的播放候选');
      return false;
    }
    final candidates = [
      for (final attempt in attempts)
        RecoveryCandidate.fromPlayback(
          attempt.playback,
          audioTrackId: ctx.audioTrackId,
          audioCodec: ctx.audioCodec,
          colorProcessing: attempt.colorProcessing,
          label: attempt.label,
        ),
    ];
    final ticket = retrySelection
        ? _iosRecovery.retrySelection(candidates)
        : retryRecovery
        ? _iosRecovery.retry(candidates: candidates)
        : _iosRecovery.startChain(candidates);
    if (ticket == null) {
      _handleIosRecoveryExhausted(
        ctx,
        run,
        _iosRecovery.terminalReason ?? '没有可用的播放候选',
      );
      return false;
    }
    return _driveIosRecovery(ctx, ticket, run);
  }

  _IosRecoveryAttempt? _attemptForTicket(
    _IosRecoveryContext ctx,
    RecoveryTicket ticket,
  ) {
    for (final attempt in ctx.attempts) {
      if (identical(attempt.playback, ticket.candidate.playback)) {
        return attempt;
      }
    }
    return null;
  }

  Future<bool> _driveIosRecovery(
    _IosRecoveryContext ctx,
    RecoveryTicket firstTicket,
    int run, {
    _IosRecoveryAttempt? initialPending,
  }) async {
    var ticket = firstTicket;
    _IosRecoveryAttempt? pendingAttempt = initialPending;
    while (true) {
      if (!_iosRecoveryRunCurrent(ctx, run)) {
        _iosRecovery.cancel(ticket, reason: '已取消');
        return false;
      }
      final rawAttempt = pendingAttempt ?? _attemptForTicket(ctx, ticket);
      pendingAttempt = null;
      final attempt = rawAttempt == null
          ? null
          : _resolveIosRecoveryAttempt(rawAttempt);
      if (attempt == null) {
        _iosRecovery.cancel(ticket, reason: '候选已失效');
        _handleIosRecoveryExhausted(ctx, run, '播放候选已失效');
        return false;
      }
      final attemptSeq = ++_iosRecoveryAttemptSeq;
      final result = await _openIosRecoveryAttempt(
        ctx,
        attempt,
        ticket,
        run,
        attemptSeq,
      );
      if (!_iosRecoveryRunCurrent(ctx, run)) {
        _cancelIosRecoveryAttempt(ctx, run, attemptSeq, ticket);
        return false;
      }
      if (result.cancelled) {
        ctx.report.freezeOpenDuration();
        _cancelIosRecoveryAttempt(ctx, run, attemptSeq, ticket);
        return false;
      }
      if (result.success) return true;
      final failure = result.failure ?? RecoveryFailure.output;
      final reason = result.reason ?? failure.message;
      _recordIosReportFailure(
        ctx.report,
        stage: result.stage ?? PlaybackAttemptStage.startup,
        reason: reason,
        failure: failure,
      );
      // 系统路线的传输预算已由 DashTransport 自己消耗：按真实网络类型
      // 记账并消耗同轨预算，不记成封装失败，也不重复备用或续期，只沿
      // 回退链有界推进到原分轨 mpv。
      final decision = _iosRecovery.recordFailure(
        ticket,
        failure,
        hasBackupAddress: attempt.hasNextBackup,
        transportBudgetConsumed: attempt.isSystemRoute && failure.isTransport,
      );
      if (!decision.accepted) {
        ctx.report.freezeOpenDuration();
        return false;
      }
      if (decision.downgradeNotice case final notice?) {
        if (_iosRecoveryRunCurrent(ctx, run)) {
          SmartDialog.showToast(notice);
        }
      }
      if (decision.action == RecoveryAction.stale) return false;
      if (decision.action == RecoveryAction.exhausted) {
        _handleIosRecoveryExhausted(
          ctx,
          run,
          decision.reason ?? reason,
        );
        return false;
      }
      final next = await _nextIosRecoveryAttempt(
        ctx,
        decision,
        attempt,
        run,
      );
      if (!_iosRecoveryRunCurrent(ctx, run)) return false;
      if (next?.ticket == null) return false;
      ticket = next!.ticket!;
      pendingAttempt = next.attempt;
    }
  }

  Future<_IosNextAttempt?> _nextIosRecoveryAttempt(
    _IosRecoveryContext ctx,
    RecoveryDecision decision,
    _IosRecoveryAttempt attempt,
    int run,
  ) async {
    final nextTicket = decision.next;
    if (nextTicket == null) return null;
    switch (decision.action) {
      case RecoveryAction.stale:
      case RecoveryAction.exhausted:
        return null;
      case RecoveryAction.nextCandidate:
        return _IosNextAttempt(ticket: nextTicket);
      case RecoveryAction.switchBackupAddress:
        if (!attempt.hasNextBackup) {
          return _IosNextAttempt(ticket: nextTicket, attempt: attempt);
        }
        final nextIndex = attempt.addressIndex + 1;
        final url = attempt.backupUrls[nextIndex - 1];
        return _IosNextAttempt(
          ticket: nextTicket,
          attempt: attempt.withAddress(
            videoSource: url,
            audioSource: attempt.audioSource,
            addressIndex: nextIndex,
          ),
        );
      case RecoveryAction.refreshAddress:
        final refreshed = await _refreshRecoveryAttemptAddress(
          ctx,
          attempt,
          run,
        );
        if (!_iosRecoveryRunCurrent(ctx, run)) {
          _iosRecovery.cancel(nextTicket, reason: '已取消');
          return null;
        }
        if (refreshed == null) {
          final failed = _iosRecovery.recordFailure(
            nextTicket,
            RecoveryFailure.renewal,
          );
          if (!failed.accepted) return null;
          ctx.report.beginAttempt(
            backend: _iosRecoveryBackendForOutput(attempt.playback.output),
            outputKind: attempt.playback.output,
            candidateLabel: _cleanIosReportText(attempt.label, max: 80),
            addressPhase: nextTicket.addressPhase,
          );
          _recordIosReportFailure(
            ctx.report,
            stage: PlaybackAttemptStage.renewal,
            reason: '播放地址续期失败',
            failure: RecoveryFailure.renewal,
            overrideReason: PlaybackFallbackReason.sourceUnavailable,
          );
          if (failed.action == RecoveryAction.exhausted ||
              failed.next == null) {
            _handleIosRecoveryExhausted(
              ctx,
              run,
              failed.reason ?? '刷新播放地址失败',
            );
            return null;
          }
          return _nextIosRecoveryAttempt(ctx, failed, attempt, run);
        }
        return _IosNextAttempt(ticket: nextTicket, attempt: refreshed);
    }
  }

  Future<_IosRecoveryAttempt?> _refreshRecoveryAttemptAddress(
    _IosRecoveryContext ctx,
    _IosRecoveryAttempt attempt,
    int run,
  ) async {
    final original = attempt.selection.video;
    final content = cid.value;
    final LoadingState<PlayUrlModel> result;
    try {
      result = await _getVideoUrl(
        original.id,
      ).timeout(const Duration(seconds: 4));
    } catch (_) {
      return null;
    }
    if (!_iosRecoveryRunCurrent(ctx, run) ||
        isClosed ||
        content != cid.value) {
      return null;
    }
    if (result is! Success<PlayUrlModel>) return null;
    final dash = result.response.dash;
    if (dash == null) return null;
    final matchVideo = _findRecoveryRenewedVideo(dash.video, original);
    if (matchVideo == null) return null;
    final videoPrimary = _renewedDashPrimary(matchVideo, isAudio: false);
    if (videoPrimary == null) return null;
    final videoSource = videoPrimary.toString();
    final expectedAudio =
        attempt.audioTrack ?? _recoveryOriginalAudioTrackFor(attempt, ctx);
    String? audioSource;
    if (expectedAudio != null) {
      final matchAudio = _findRecoveryRenewedAudio(dash.audio, expectedAudio);
      if (matchAudio == null) return null;
      final audioPrimary = _renewedDashPrimary(matchAudio, isAudio: true);
      if (audioPrimary == null) return null;
      audioSource = audioPrimary.toString();
    } else if ((attempt.audioSource ?? '').isNotEmpty) {
      return null;
    }
    return attempt.withAddress(
      videoSource: videoSource,
      audioSource: audioSource,
      addressIndex: attempt.addressIndex,
      backupUrls: _recoveryAuthorizedBackupUrls(matchVideo, videoSource),
    );
  }

  VideoItem? _findRecoveryRenewedVideo(
    List<VideoItem>? tracks,
    VideoItem original,
  ) {
    if (tracks == null || original.codecid == null) return null;
    final expectedCodec = original.codecs?.trim() ?? '';
    if (expectedCodec.isEmpty) return null;
    final expectedInitialization = original.initialization?.trim() ?? '';
    final expectedIndexRange = original.indexRange?.trim() ?? '';
    for (final item in tracks) {
      if (item.id != original.id ||
          item.codecid == null ||
          item.codecid != original.codecid) {
        continue;
      }
      if ((item.codecs?.trim() ?? '') != expectedCodec) continue;
      if ((item.initialization?.trim() ?? '') != expectedInitialization) {
        continue;
      }
      if ((item.indexRange?.trim() ?? '') != expectedIndexRange) continue;
      if (item.playUrls.isEmpty) continue;
      return item;
    }
    return null;
  }

  AudioItem? _findRecoveryRenewedAudio(
    List<AudioItem>? tracks,
    DashTrackSource expected,
  ) {
    if (tracks == null) return null;
    final expectedCodec = expected.codec.trim();
    if (expectedCodec.isEmpty) return null;
    final expectedInitialization = expected.initialization.trim();
    final expectedIndexRange = expected.indexRange.trim();
    for (final item in tracks) {
      if (item.id != expected.id ||
          item.codecid == null ||
          item.codecid != expected.codecid) {
        continue;
      }
      if ((item.codecs?.trim() ?? '') != expectedCodec) continue;
      if ((item.initialization?.trim() ?? '') != expectedInitialization) {
        continue;
      }
      if ((item.indexRange?.trim() ?? '') != expectedIndexRange) continue;
      if (item.playUrls.isEmpty) continue;
      return item;
    }
    return null;
  }

  List<String> _recoveryAuthorizedBackupUrls(
    VideoItem item,
    String primary,
  ) {
    final seen = <String>{primary};
    final result = <String>[];
    for (final raw in item.playUrls) {
      final uri = DashSource.tryMediaUri(raw);
      if (uri == null) continue;
      final value = uri.toString();
      if (!seen.add(value)) continue;
      result.add(value);
    }
    return result;
  }

  DashTrackSource? _recoveryOriginalAudioTrack(String? audioSource) {
    try {
      if (audioSource == null || audioSource.isEmpty) return null;
      final uri = DashSource.tryMediaUri(audioSource);
      if (uri == null) return null;
      final list = data.dash?.audio;
      if (list == null) return null;
      final audioCode = currentAudioQa?.code;
      for (final item in list) {
        if (item.playUrls.isEmpty) continue;
        if (audioCode != null && item.id != audioCode) continue;
        if (!_dashTrackMatchesUri(item, uri, isAudio: true)) continue;
        return _buildDashTrackSource(item: item, primary: uri, video: false);
      }
    } catch (_) {}
    return null;
  }

  DashTrackSource? _recoveryOriginalAudioTrackFor(
    _IosRecoveryAttempt attempt,
    _IosRecoveryContext ctx,
  ) {
    final direct = attempt.audioTrack ?? attempt.dash?.audio;
    if (direct != null) return direct;
    try {
      final audioSource = attempt.audioSource;
      if (audioSource == null || audioSource.isEmpty) return null;
      final uri = DashSource.tryMediaUri(audioSource);
      if (uri == null) return null;
      final list = data.dash?.audio;
      if (list == null) return null;
      final idText = ctx.audioTrackId.trim();
      final expectedId = idText.isEmpty ? null : int.tryParse(idText);
      if (idText.isNotEmpty && expectedId == null) return null;
      final expectedCodec = ctx.audioCodec.trim().toLowerCase();
      for (final item in list) {
        if (item.playUrls.isEmpty) continue;
        if (expectedId != null && item.id != expectedId) continue;
        if (expectedCodec.isNotEmpty &&
            (item.codecs?.trim().toLowerCase() ?? '') != expectedCodec) {
          continue;
        }
        if (!_dashTrackMatchesUri(item, uri, isAudio: true)) continue;
        final track = _buildDashTrackSource(
          item: item,
          primary: uri,
          video: false,
        );
        if (track != null) return track;
      }
    } catch (_) {}
    return null;
  }

  Future<_IosAttemptResult> _openIosRecoveryAttempt(
    _IosRecoveryContext ctx,
    _IosRecoveryAttempt attempt,
    RecoveryTicket ticket,
    int run,
    int attemptSeq,
  ) async {
    bool attemptCurrent() =>
        !isClosed &&
        _iosRecoveryContext == ctx &&
        _iosRecoveryRunId == run &&
        ctx.runId == run &&
        _iosRecoveryAttemptSeq == attemptSeq &&
        _iosRecoveryContentMatches(ctx);
    if (!attemptCurrent()) return _IosAttemptResult.cancelledResult;
    final content = cid.value;
    final completer = Completer<_IosAttemptResult>();
    final cancel = _iosAttemptCancel;
    var initialized = false;
    var runtimeForwarded = false;
    var openingAbandoned = false;
    final lastFailure = ctx.report.lastFailedAttempt;
    final reportAttempt = ctx.report.beginAttempt(
      backend: _iosRecoveryBackendForOutput(attempt.playback.output),
      outputKind: attempt.playback.output,
      candidateLabel: _cleanIosReportText(attempt.label, max: 80),
      addressPhase: ticket.addressPhase,
    );
    final fallbackReason = lastFailure == null
        ? null
        : lastFailure.detail ??
              lastFailure.failure?.message ??
              lastFailure.fallbackReason.label;

    final timeoutTimer = Timer(const Duration(seconds: 20), () {
      if (completer.isCompleted) return;
      openingAbandoned = true;
      if (attemptCurrent()) {
        _recordIosReportFailure(
          ctx.report,
          stage: PlaybackAttemptStage.timeout,
          reason: '播放器初始化超时',
          failure: RecoveryFailure.output,
          overrideReason: PlaybackFallbackReason.outputTimeout,
        );
        // 释放仍在进行的旧打开，避免它继续占用下一次打开等待的串行队列。
        plPlayerController.cancelOpening(videoPlayerKey);
        completer.complete(
          _IosAttemptResult.failed(
            '播放器初始化超时',
            RecoveryFailure.output,
            stage: PlaybackAttemptStage.timeout,
          ),
        );
      } else {
        completer.complete(_IosAttemptResult.cancelledResult);
      }
    });

    void handleFailure(String reason, RecoveryFailure failure) {
      if (openingAbandoned || !attemptCurrent()) return;
      if (!initialized) {
        _recordIosReportFailure(
          ctx.report,
          stage: PlaybackAttemptStage.startup,
          reason: reason,
          failure: failure,
        );
        if (!completer.isCompleted) {
          openingAbandoned = true;
          completer.complete(_IosAttemptResult.failed(reason, failure));
        }
        unawaited(plPlayerController.stopHdrOutput());
        return;
      }
      if (runtimeForwarded) return;
      runtimeForwarded = true;
      ctx.position = _captureIosRecoveryPosition(ctx);
      final playing = _captureIosRecoveryWasPlaying();
      ctx.wasPlaying = playing;
      _playbackIntent = playing;
      unawaited(plPlayerController.stopHdrOutput());
      unawaited(
        _resumeIosRecoveryFromRuntime(
          ctx,
          run,
          reason,
          failure,
          attemptSeq,
        ),
      );
    }

    bool reopenAfterSuspension(Duration at, bool play) {
      if (!initialized || runtimeForwarded || !_pageShown || !attemptCurrent()) {
        return false;
      }
      final active = _iosActiveRecoveryFor(ctx, run, attemptSeq, ticket);
      if (active == null) return false;
      final next = _iosRecovery.reopenAfterSuspension(active.ticket);
      if (next == null) return false;
      // Retire callbacks from the suspended item before the new open. Reuse
      // the selected track (including any renewed URLs) and the same budget.
      runtimeForwarded = true;
      _activeIosRecovery = null;
      ctx
        ..position = at
        ..wasPlaying = play;
      _playbackIntent = play;
      ctx.report.restartOpenTimer();
      unawaited(_driveIosRecovery(ctx, next, run, initialPending: attempt));
      return true;
    }

    final source = NetworkSource(
      selection: attempt.selection,
      onRecoveryFailure: handleFailure,
      allowSystemRoute: attempt.isSystemRoute,
      videoSource: attempt.videoSource,
      audioSource: attempt.audioSource,
      dash: attempt.dash,
    );
    unawaited(
      plPlayerController
          .setDataSource(
            source,
            videoOwner: videoPlayerKey,
            autoplay: ctx.wasPlaying,
            onIosReopen: reopenAfterSuspension,
            seekTo: ctx.position,
            duration: data.timeLength == null
                ? null
                : Duration(milliseconds: data.timeLength!),
            isVertical: isVertical.value,
            aid: aid,
            bvid: bvid,
            cid: content,
            epid: isUgc ? null : epId,
            seasonId: isUgc ? null : seasonId,
            pgcType: isUgc ? null : pgcType,
            videoType: videoType,
            onInit: () {
              if (openingAbandoned ||
                  !attemptCurrent() ||
                  completer.isCompleted) {
                return;
              }
              final stable = _iosRecovery.markStable(ticket);
              if (stable == null) {
                openingAbandoned = true;
                if (!completer.isCompleted) {
                  completer.complete(_IosAttemptResult.cancelledResult);
                }
                return;
              }
              _activeIosRecovery = _IosActiveRecovery(
                ctx: ctx,
                run: run,
                attemptSeq: attemptSeq,
                baseTicket: ticket,
                ticket: stable,
              );
              initialized = true;
              _applyIosRecoveryAttemptState(attempt, ctx);
              ctx.onAttemptInit();
              if (!completer.isCompleted) {
                completer.complete(_IosAttemptResult.successResult);
              }
            },
            width: attempt.selection.video.width,
            height: attempt.selection.video.height,
            volume: volume,
            capabilities:
                attempt.selection.capabilities ?? _selectionCapabilities,
            forceDolbyMode: attempt.playback.dolbyMode,
            forceOutput: attempt.playback.output,
            fallbackReason: fallbackReason,
            reportContext: ctx.report,
            reportAttemptNumber: reportAttempt,
            reportCandidateLabel: _cleanIosReportText(attempt.label, max: 80),
            fallbackFailure: lastFailure?.failure,
            fallbackCategory: lastFailure?.fallbackReason,
            fallbackStage:
                lastFailure?.stage ?? PlaybackAttemptStage.startup,
          )
          .then<void>(
            (_) {
              if (openingAbandoned || completer.isCompleted) return;
              // setDataSource 正常返回但既未就绪也未回调失败，通常意味着
              // 请求已被新的打开或关闭取代，不能把这个旧尝试当作成功。
              openingAbandoned = true;
              completer.complete(_IosAttemptResult.cancelledResult);
            },
            onError: (Object error, StackTrace stackTrace) {
              if (openingAbandoned || completer.isCompleted) return;
              openingAbandoned = true;
              completer.complete(
                attemptCurrent()
                    ? _IosAttemptResult.failed(
                        '播放器初始化失败',
                        RecoveryFailure.output,
                      )
                    : _IosAttemptResult.cancelledResult,
              );
            },
          ),
    );

    final futures = <Future<_IosAttemptResult>>[completer.future];
    if (cancel != null) {
      futures.add(
        cancel.future.then((_) {
          if (!completer.isCompleted) {
            openingAbandoned = true;
          }
          return _IosAttemptResult.cancelledResult;
        }),
      );
    }
    try {
      final outcome = await Future.any(futures);
      if (outcome.cancelled) openingAbandoned = true;
      return outcome;
    } finally {
      timeoutTimer.cancel();
    }
  }

  void _applyIosRecoveryAttemptState(
    _IosRecoveryAttempt attempt,
    _IosRecoveryContext ctx,
  ) {
    _selection = attempt.selection;
    _selectionCapabilities =
        attempt.selection.capabilities ?? _selectionCapabilities;
    firstVideo = attempt.selection.video;
    final parsed = VideoDecodeFormatType.tryParse(firstVideo.codecs);
    if (parsed != null) currentDecodeFormats = parsed;
    currentVideoQa.value = firstVideo.quality;
    _playedVideoQa = firstVideo.quality;
    videoUrl = attempt.videoSource;
    audioUrl = attempt.audioSource;
    _playbackIntent = ctx.wasPlaying;
    _playbackStarted = ctx.wasPlaying;
    // 请求档位和是否为手动画质保持不变，自动降级不写回偏好设置。
  }

  Future<void> _resumeIosRecoveryFromRuntime(
    _IosRecoveryContext ctx,
    int oldRun,
    String reason,
    RecoveryFailure failure,
    int oldAttemptSeq,
  ) async {
    if (isClosed ||
        _iosRecoveryContext != ctx ||
        _iosRecoveryRunId != oldRun ||
        ctx.runId != oldRun ||
        _iosRecoveryAttemptSeq != oldAttemptSeq ||
        !_iosRecoveryContentMatches(ctx)) {
      return;
    }
    final active = _activeIosRecovery;
    if (active == null ||
        !identical(active.ctx, ctx) ||
        active.run != oldRun ||
        active.attemptSeq != oldAttemptSeq) {
      return;
    }
    _activeIosRecovery = null;
    final stable = active.ticket;
    final rawAttempt = _attemptForTicket(ctx, stable);
    if (rawAttempt == null) return;
    final attempt = _resolveIosRecoveryAttempt(rawAttempt);
    final newRun = ++_iosRecoveryRunId;
    ctx.runId = newRun;
    final previousCancel = _iosAttemptCancel;
    if (previousCancel != null && !previousCancel.isCompleted) {
      previousCancel.complete();
    }
    _iosAttemptCancel = Completer<void>();
    final decision = _iosRecovery.recordFailure(
      stable,
      failure,
      hasBackupAddress: attempt.hasNextBackup,
      transportBudgetConsumed: attempt.isSystemRoute && failure.isTransport,
    );
    if (!decision.accepted) return;
    _recordIosReportFailure(
      ctx.report,
      stage: PlaybackAttemptStage.runtime,
      reason: reason,
      failure: failure,
    );
    ctx.report.restartOpenTimer();
    if (decision.downgradeNotice case final notice?) {
      if (_iosRecoveryRunCurrent(ctx, newRun)) {
        SmartDialog.showToast(notice);
      }
    }
    if (decision.action == RecoveryAction.exhausted ||
        decision.action == RecoveryAction.stale) {
      _handleIosRecoveryExhausted(
        ctx,
        newRun,
        decision.reason ?? reason,
      );
      return;
    }
    final next = await _nextIosRecoveryAttempt(
      ctx,
      decision,
      attempt,
      newRun,
    );
    if (next?.ticket == null || !_iosRecoveryRunCurrent(ctx, newRun)) {
      return;
    }
    await _driveIosRecovery(
      ctx,
      next!.ticket!,
      newRun,
      initialPending: next.attempt,
    );
  }

  void _dismissIosFailureDialog() {
    final route = _iosFailureDialogRoute;
    _iosFailureDialogRoute = null;
    if (route == null) return;
    // 取消也可能发生在页面销毁或导航过程中。只移除本次捕获的弹窗。
    scheduleMicrotask(() {
      if (route.isActive) route.navigator?.removeRoute(route);
    });
  }

  void _handleIosRecoveryExhausted(
    _IosRecoveryContext ctx,
    int run,
    String reason,
  ) {
    if (isClosed ||
        _iosRecoveryContext != ctx ||
        _iosRecoveryRunId != run ||
        ctx.runId != run) {
      return;
    }
    if (_iosTerminalRunId == run) return;
    _iosTerminalRunId = run;
    ctx.report.freezeOpenDuration();
    final active = _activeIosRecovery;
    if (active != null && identical(active.ctx, ctx) && active.run == run) {
      _activeIosRecovery = null;
    }
    _autoPlay.value = false;
    _playbackIntent = false;
    _playbackStarted = false;
    videoState.value = false;
    unawaited(plPlayerController.stopHdrOutput());
    final text = _cleanIosReportText(reason) ?? '没有可用的播放候选';
    final detail = ctx.report.lastFailedAttempt?.detail;
    unawaited(LoggerUtils.recordPlaybackFailure(ctx.report, terminal: text));
    bool stillCurrent() =>
        !isClosed &&
        identical(ctx, _iosRecoveryContext) &&
        _iosRecoveryRunId == run &&
        _iosRecoveryContentMatches(ctx);
    if (!stillCurrent()) return;
    final context = Get.context;
    if (context == null || !context.mounted) {
      SmartDialog.showToast('$text，请重试或选择其他画质');
      return;
    }
    _dismissIosFailureDialog();
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<void>(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (dialogContext) {
        void closeDialog() {
          if (ModalRoute.of(dialogContext)?.isCurrent == true) {
            Navigator.of(dialogContext).pop();
          }
        }

        return AlertDialog(
          title: const Text('播放失败'),
          scrollable: true,
          content: Text(
            detail == null || detail == text ? text : '$text\n$detail',
          ),
          actions: [
            TextButton(
              onPressed: () => Utils.copyText(
                LoggerUtils.playbackDiagnostic(ctx.report, terminal: text),
              ),
              child: const Text('复制诊断信息'),
            ),
            TextButton(
              onPressed: () {
                closeDialog();
                if (stillCurrent()) unawaited(retryIosPlayback());
              },
              child: const Text('重试'),
            ),
            TextButton(
              onPressed: () {
                closeDialog();
                if (stillCurrent()) unawaited(_chooseRecoveryQuality(ctx, run));
              },
              child: const Text('选择其他画质'),
            ),
            TextButton(
              onPressed: closeDialog,
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
    _iosFailureDialogRoute = route;
    unawaited(
      navigator.push<void>(route).whenComplete(() {
        if (identical(_iosFailureDialogRoute, route)) {
          _iosFailureDialogRoute = null;
        }
      }),
    );
  }

  // A failed output may already have unmounted the player's header.
  Future<void> _chooseRecoveryQuality(_IosRecoveryContext ctx, int run) async {
    final context = Get.context;
    if (context == null) return;
    final qualities = <int>{
      for (final track in data.dash?.video ?? const <VideoItem>[])
        if (track.id != ctx.requested &&
            track.playUrls.isNotEmpty &&
            VideoDecodeFormatType.tryParse(track.codecs) != null)
          track.id,
    };
    if (qualities.isEmpty) {
      SmartDialog.showToast('当前没有其他可用画质');
      return;
    }
    final quality = await showDialog<int>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('选择其他画质'),
        children: [
          for (final id in qualities)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialog).pop(id),
              child: Text(
                data.supportFormats?.firstWhereOrNull((e) => e.quality == id)
                        ?.newDesc ??
                    '画质 $id',
              ),
            ),
        ],
      ),
    );
    if (quality == null || !_iosRecoveryRunCurrent(ctx, run)) {
      return;
    }
    final position = _captureIosRecoveryPosition(ctx);
    final selection = _selectionId + 1;
    if (!await _selectTrack(quality, manual: true)) return;
    if (isClosed ||
        cid.value != ctx.cid ||
        _selectionId != selection ||
        _playbackId != ctx.playbackId + 1) {
      return;
    }
    defaultST = playedTime = position;
    _autoPlay.value = true;
    await playerInit(autoplay: ctx.wasPlaying, retryIosSelection: true);
  }

  /// 用户显式重试或在失败弹窗重新选档后，允许重新尝试。
  Future<void> retryIosPlayback() async {
    if (!Platform.isIOS || isClosed) return;
    final previous = _iosRecoveryContext;
    if (previous == null || !_iosRecoveryContentMatches(previous)) return;
    final requested = previous.requested;
    final manual = previous.manual;
    final position = _captureIosRecoveryPosition(previous);
    final shouldPlay = previous.wasPlaying;
    _cancelIosRecovery(reason: '用户显式重试');
    if (isClosed) return;
    defaultST = position;
    playedTime = position;
    _playbackIntent = shouldPlay;
    _autoPlay.value = true;
    if (!await _selectTrack(requested, manual: manual)) return;
    if (isClosed) return;
    defaultST = position;
    playedTime = position;
    await playerInit(autoplay: shouldPlay, retryIosRecovery: true);
  }

  bool get canRetryCurrentQuality =>
      Platform.isIOS && _iosRecovery.isTerminal && !_isControlledVerification;

  Future<bool> selectVideoQuality(int quality) async {
    if (_isControlledVerification) {
      SmartDialog.showToast('请先退出验证');
      return false;
    }
    final previousQa = currentVideoQa.value;
    if (previousQa == null) return false;
    if (previousQa.code == quality && !canRetryCurrentQuality) return true;
    final content = cid.value;
    final hasPendingBaseline =
        _manualQualityBaseline != null &&
        _manualQualitySelection == _selectionId &&
        _manualQualityContent == content;
    final baseline = hasPendingBaseline
        ? _manualQualityBaseline!
        : _captureTrackState();
    final newQa = VideoQuality.fromCode(quality);
    plPlayerController.cacheVideoQa = newQa.code;
    currentVideoQa.value = newQa;
    _manualQualityBaseline = baseline;
    _manualQualityContent = content;
    final update = updatePlayer();
    final selection = _selectionId;
    _manualQualitySelection = selection;
    final ok = await update;
    final current = !isClosed &&
        selection == _selectionId &&
        content == cid.value;
    if (!ok || !current) {
      if (current) {
        _clearManualQualityBaseline();
        _restoreTrackState(baseline);
      }
      return false;
    }
    _clearManualQualityBaseline();
    if (plPlayerController.tempPlayerConf) return true;
    final isWiFi = await ConnectivityUtils.isWiFi;
    if (isClosed || selection != _selectionId || content != cid.value) {
      return false;
    }
    setting.put(
      isWiFi
          ? SettingBoxKey.defaultVideoQa
          : SettingBoxKey.defaultVideoQaCellular,
      quality,
    );
    return true;
  }

  Future<void>? initPlayerIfNeeded(
    bool autoFullScreenFlag, {
    bool? autoplay,
  }) {
    if (autoplay == true ||
        _autoPlay.value ||
        (plPlayerController.preInitPlayer && !plPlayerController.processing) &&
            (isFileSource
                ? true
                : videoPlayerKey.currentState?.mounted == true)) {
      return playerInit(
        autoplay: autoplay,
        autoFullScreenFlag:
            autoFullScreenFlag && (autoplay ?? _autoPlay.value),
      );
    }
    return null;
  }

  Future<bool> setIosPlayerGain(double percent) async {
    final p = plPlayerController;
    if (isClosed || !IosPlayerOptions.current.useControls || _isControlledVerification ||
        !percent.isFinite || percent < 100 || percent > 300) {
      return false;
    }
    final system = p.systemFor(videoPlayerKey);
    if (percent <= 100 || system == null) return p.applyIosGain(percent);
    final selection = isFileSource ? p.dataSource.selection : _selection;
    if (selection == null || p.onlyPlayAudio.value ||
        !IosPlayerOptions.current.useNativeMpv || p.isIosPipHolding) {
      return false;
    }
    final caps = selection.capabilities ?? _selectionCapabilities ??
        p.iosCapabilities(container: VerificationContainer.dashFmp4);
    if (PlaybackPolicy.matchingIosMpv(selection, caps) == null) return false;
    final content = cid.value;
    final id = _selectionId;
    final before = _playbackId;
    final position = p.currentPosition;
    final playing = p.enginePlaying;
    var opened = false;
    await playerInit(
      autoplay: playing,
      sameTrackMpvPosition: position,
      onInitSuccess: () => opened = true,
    );
    if (!opened || isClosed || content != cid.value || id != _selectionId ||
        before + 1 != _playbackId || p.systemSession != null ||
        (selection.requiresHdrOutput
            ? p.mountFor(videoPlayerKey) == null
            : p.playbackBackend != PlaybackBackend.iosMpvSdr || p.cid != content)) {
      return false;
    }
    return p.applyIosGain(percent);
  }

  Future<void> playerInit({
    bool? autoplay,
    Duration? sameTrackMpvPosition,
    bool autoFullScreenFlag = false,
    VoidCallback? onInitSuccess,
    bool retryIosRecovery = false,
    bool retryIosSelection = false,
    bool Function()? shouldContinue,
  }) async {
    // A hidden page may finish loading its metadata, but must never take
    // ownership of another page's player as a result.
    final hiddenTick = _pageHiddenTick;
    bool visible() =>
        !IosPlayerOptions.current.enabled ||
        (_pageShown && hiddenTick == _pageHiddenTick);
    if (isClosed || !visible()) return;
    final verification = _localVerification;
    if (verification != null) {
      if (verification.session == _localVerificationSessionId &&
          _stateMatchesContent(verification)) {
        await _restoreOriginalAfterVerification(verification);
      } else {
        _discardVerificationState(verification);
      }
      return;
    }
    ++_localVerificationRequestId;
    final attempt = _selectionId;
    final content = cid.value;
    final playback = ++_playbackId;
    final shouldPlay = autoplay ?? _autoPlay.value;
    _playbackIntent = shouldPlay;
    _playbackStarted = false;
    var initialized = false;
    bool current() =>
        !isClosed &&
        visible() &&
        playback == _playbackId &&
        attempt == _selectionId &&
        content == cid.value &&
        (shouldContinue?.call() ?? true);
    bool playbackCurrent() =>
        !isClosed &&
        visible() &&
        playback == _playbackId &&
        content == cid.value &&
        (shouldContinue?.call() ?? true);
    if (Platform.isIOS && attempt != _displayQueryAttempt) {
      final monitor = plPlayerController.iosDisplay;
      if (monitor != null && !monitor.value.reported) {
        await monitor.refresh();
        if (!current()) {
          return;
        }
        _displayQueryAttempt = attempt;
      }
    }
    TrackSelection? local;
    PlaybackCapabilities? localCapabilities;
    if (Platform.isWindows &&
        isFileSource &&
        (firstVideo.id == VideoQuality.dolbyVision.code ||
            firstVideo.id == VideoQuality.hdr.code) &&
        !(plPlayerController.onlyPlayAudio.value &&
            entry.hasDashAudio &&
            entry.mediaType != 1)) {
      final isDv = firstVideo.id == VideoQuality.dolbyVision.code;
      final meta = isDv
          ? await readLocalDv(
              File(
                FileSource.videoPath(
                  args['dirPath'],
                  entry.typeTag!,
                  entry.mediaType == 1,
                ),
              ),
            )
          : null;
      if (!current()) return;
      final mode = DolbyPlayback.fromMetadata(meta);
      if (isDv && mode == null) {
        SmartDialog.showToast('无法确认离线杜比视界配置');
        _autoPlay.value = false;
        return;
      }
      local = TrackSelection(
        firstVideo.id,
        firstVideo,
        metadata: meta,
        diagnostics: [if (isDv) DvProbe('本地初始化段', metadata: meta).report],
      );
    } else if (Platform.isIOS && isFileSource) {
      final offlineSession = plPlayerController.playbackSessionId;
      bool offlineCurrent() =>
          current() && plPlayerController.playbackSessionId == offlineSession;
      final monitor = plPlayerController.iosDisplay;
      if (monitor != null && !monitor.value.reported) {
        try {
          await monitor.refresh().timeout(const Duration(seconds: 3));
        } catch (_) {
          // 有界等待后按当前未知能力继续，需要 HDR/DV 的轨道会被保守拒绝。
        }
        if (!offlineCurrent()) return;
      }
      await plPlayerController.resolveIosDeviceModel();
      if (!offlineCurrent()) return;
      final offline = await _prepareIosOfflinePlayback();
      if (!offlineCurrent()) return;
      if (offline.unsupported case final reason?) {
        unawaited(
          _showOfflineUnsupported(
            reason,
            playback: playback,
            content: content,
            session: offlineSession,
          ),
        );
        return;
      }
      firstVideo = offline.video;
      final parsed = VideoDecodeFormatType.tryParse(firstVideo.codecs);
      if (parsed != null) currentDecodeFormats = parsed;
      currentVideoQa.value = firstVideo.quality;
      local = offline.selection;
      localCapabilities = offline.capabilities;
    }
    var cachedSystemActive = false;
    void outputFailed(String reason) {
      if (!playbackCurrent()) return;
      if (isFileSource && Platform.isIOS) {
        if (_offlineFailurePlayback == playback) return;
        _offlineFailurePlayback = playback;
        if (cachedSystemActive && sameTrackMpvPosition == null &&
            local != null && localCapabilities != null &&
            PlaybackPolicy.matchingIosMpv(local, localCapabilities) != null) {
          // Runtime failure has already detached and released the old lease.
          // Retry these same two files once, never a cached item from another P.
          final p = plPlayerController;
          unawaited(playerInit(
            autoplay: p.recoveryWasPlaying,
            sameTrackMpvPosition: p.recoveryPosition,
          ));
          return;
        }
        unawaited(
          _showOfflineUnsupported(
            '$reason，已停止播放该离线视频',
            playback: playback,
            content: content,
            session: plPlayerController.playbackSessionId,
          ),
        );
        return;
      }
      if (_hdrRecovering) return;
      final selected = isFileSource ? local : _selection;
      final canRecover =
          !isFileSource &&
          selected?.requiresHdrOutput == true &&
          !_manualVideoQa &&
          (!_hdrFallback125Tried || !_hdrFallbackSdrTried);
      if (canRecover) {
        _hdrRecoveryUsed = true;
        _hdrRecovering = true;
        final currentPosition = plPlayerController.currentPosition;
        final position = currentPosition.inMilliseconds > 0
            ? currentPosition
            : (playedTime ??
                  defaultST ??
                  plPlayerController.openedSeek ??
                  currentPosition);
        final wasPlaying =
            plPlayerController.enginePlaying || _playbackIntent;
        SmartDialog.showToast('$reason，正在尝试安全的回退播放');
        unawaited(
          _recoverFromHdrFailure(
            playback: playback,
            content: content,
            requested:
                _requestedVideoQa ??
                currentVideoQa.value?.code ??
                firstVideo.id,
            position: position,
            wasPlaying: wasPlaying,
          ),
        );
        return;
      }
      _autoPlay.value = false;
      _playbackIntent = false;
      plPlayerController.stopHdrOutput();
      SmartDialog.showToast('$reason，请重新播放或手动切换画质');
    }

    final dashSource = _createDashSource(
      playback: playback,
      content: content,
    );
    Duration? seek = defaultST ?? playedTime;
    if (seek == .zero) seek = null;
    seek = sameTrackMpvPosition ?? seek ?? getFirstSegment();
    final useIosRecovery =
        Platform.isIOS &&
        !isFileSource &&
        !plPlayerController.isLive &&
        !plPlayerController.onlyPlayAudio.value &&
        !_isControlledVerification &&
        _selection != null;
    if (useIosRecovery) {
      final ok = await _startIosPlaybackChain(
        content: content,
        playback: playback,
        requested:
            _requestedVideoQa ??
            currentVideoQa.value?.code ??
            firstVideo.id,
        manual: _manualVideoQa,
        initialSelection: _selection,
        dashSource: dashSource,
        seekTo: seek,
        shouldPlay: shouldPlay,
        retryRecovery: retryIosRecovery,
        retrySelection: retryIosSelection,
        preferMpvForGain: sameTrackMpvPosition != null,
        onAttemptInit: () {
          if (!current()) return;
          videoState.value = true;
          setSubtitle(vttSubtitlesIndex.value);
          initialized = true;
          onInitSuccess?.call();
        },
      );
      if (!ok) return;
    } else {
      await plPlayerController.setDataSource(
        isFileSource
            ? FileSource(
                selection: local,
                allowSystemRoute: sameTrackMpvPosition == null &&
                    IosPlayerOptions.current.preferCachedHdr,
                onHdrFailure: outputFailed,
                dir: args['dirPath'],
                typeTag: entry.typeTag!,
                isMp4: entry.mediaType == 1,
                hasDashAudio:
                    entry.mediaType != 1 &&
                    entry.hasDashAudio &&
                    File(
                      path.join(
                        args['dirPath'],
                        entry.typeTag!,
                        PathUtils.audioNameType2,
                      ),
                    ).existsSync(),
              )
            : NetworkSource(
                selection: _selection,
                onHdrFailure: outputFailed,
                videoSource: videoUrl!,
                audioSource: audioUrl,
                dash: dashSource,
              ),
        seekTo: seek,
        duration: data.timeLength == null
            ? null
            : Duration(milliseconds: data.timeLength!),
        isVertical: isVertical.value,
        aid: aid,
        bvid: bvid,
        cid: cid.value,
        autoplay: shouldPlay,
        onIosReopen: !isFileSource || !Platform.isIOS ? null : (at, play) {
          if (!initialized || !_pageShown || !current()) return false;
          defaultST = playedTime = at;
          unawaited(playerInit(
            autoplay: play,
            sameTrackMpvPosition: cachedSystemActive ? null : at,
          ));
          return true;
        },
        videoOwner: videoPlayerKey,
        epid: isUgc ? null : epId,
        seasonId: isUgc ? null : seasonId,
        pgcType: isUgc ? null : pgcType,
        videoType: videoType,
        onInit: () {
          if (!current()) return;
          cachedSystemActive = isFileSource && plPlayerController.systemFor(videoPlayerKey) != null;
          videoState.value = true;
          setSubtitle(vttSubtitlesIndex.value);
          initialized = true;
          onInitSuccess?.call();
        },
        width: firstVideo.width,
        height: firstVideo.height,
        volume: volume,
        autoFullScreenFlag: autoFullScreenFlag,
        rotate: _rotate,
        capabilities: isFileSource ? localCapabilities : _selectionCapabilities,
      );
      if (Platform.isIOS &&
          isFileSource &&
          plPlayerController.onlyPlayAudio.value) {
        plPlayerController.videoPlayerController?.setProperty('vid', 'no');
      }
    }

    if (!initialized || !current()) return;

    if (plPlayerController.enableBlock) {
      initSkip();
    }

    if (!isFileSource) {
      if (vttSubtitlesIndex.value == -1) {
        _queryPlayInfo();
      }

      if (plPlayerController.showDmChart && dmTrend.value == null) {
        _getDmTrend();
      }
    }

    defaultST = null;
  }

  /// P8: user-initiated, local single-file Dolby Vision check through the
  /// system player. Only a file whose own `dvcC`/`dvvC` is read here and
  /// maps to a known profile is accepted; cache DASH tracks and network
  /// inputs are never handed to AVPlayer. Passing this check proves the item
  /// opened and a layer frame exists, not that native DV was applied.
  Future<void> verifySystemDolbyVision(
    String path, {
    LocalVerificationRequest? request,
  }) async {
    if (!Platform.isIOS) return;
    final ticket = request ?? beginLocalVerificationRequest();
    if (!ticket.isCurrent) return;
    final input = LocalSystemInput.tryCreate(path);
    if (input == null) {
      SmartDialog.showToast('请选择本地 .mp4 / .mov 单文件');
      return;
    }
    final meta = await readLocalDv(File(path));
    if (!ticket.isCurrent) return;
    if (meta == null || !meta.hasDvConfigEvidence) {
      SmartDialog.showToast('未识别到兼容的杜比视界配置，已取消');
      return;
    }
    final mode = DolbyPlayback.fromMetadata(meta);
    final supported =
        meta.dvProfile == 8 &&
        meta.hasVerifiedBaseLayer &&
        (meta.compatibilityId == 1 || meta.compatibilityId == 4) &&
        meta.rpuPresentFlag == true &&
        meta.blPresentFlag == true &&
        meta.elPresentFlag == false &&
        (mode == DolbyPlayback.profile81 || mode == DolbyPlayback.profile84);
    if (mode == null || !supported) {
      // Only single-layer 8.1/8.4 with RPU/BL and no EL are candidates.
      SmartDialog.showToast('仅支持带 RPU/BL、无 EL 的本地单文件 Profile 8.1/8.4');
      return;
    }
    if (!ticket.isCurrent) return;
    final state = _prepareLocalVerificationOpen(ticket);
    bool stillCurrent() =>
        _isLocalVerificationStateCurrent(state) && ticket.isCurrent;
    var opened = false;
    await plPlayerController.openSystemVerification(
      input,
      videoOwner: videoPlayerKey,
      diagnostics: [
        DvProbe('本地验证文件', metadata: meta).report,
        '${mode.label} · 候选，设备/系统/Profile/容器组合未验证',
      ].join('\n'),
      isWanted: stillCurrent,
      onInit: () {
        if (!stillCurrent()) return;
        if (plPlayerController.systemFor(videoPlayerKey) == null ||
            !plPlayerController.isLocalVerification) {
          return;
        }
        opened = true;
        videoState.value = true;
      },
      onFailure: (reason) {
        if (!_isLocalVerificationStateCurrent(state) ||
            !_stateMatchesContent(state)) {
          return;
        }
        SmartDialog.showToast('$reason，正在恢复原视频');
        unawaited(_restoreOriginalAfterVerification(state));
      },
    );
    if (opened) return;
    if (!_isLocalVerificationStateCurrent(state)) return;
    final ownerLost =
        (plPlayerController.systemSession != null &&
            plPlayerController.systemFor(videoPlayerKey) == null) ||
        (plPlayerController.hasIosMount &&
            plPlayerController.mountFor(videoPlayerKey) == null);
    if (ownerLost) {
      _discardVerificationState(state);
      return;
    }
    unawaited(_restoreOriginalAfterVerification(state));
  }

  /// 当前 iOS 在线点播是否具备可交给系统播放器受控验证的双轨数据源。
  bool get canVerifyCurrentDashInSystemPlayer {
    if (!Platform.isIOS || isClosed) return false;
    try {
      if (isFileSource ||
          plPlayerController.isLive ||
          plPlayerController.onlyPlayAudio.value ||
          _isControlledVerification ||
          _localVerification != null ||
          plPlayerController.systemSession != null ||
          plPlayerController.videoPlayerController == null ||
          !videoState.value) {
        return false;
      }
      final source = plPlayerController.dataSource;
      if (source is! NetworkSource) return false;
      final dash = source.dash;
      if (dash == null || !dash.isValid) return false;
      return _isDashSourceSessionCurrent(dash);
    } catch (_) {
      return false;
    }
  }

  /// P9-D4: 在线双轨受控验证。先在 mpv 仍播放时准备系统输入，转换与核对
  /// 成功后才切到 AVPlayer；任何失败都只恢复一次原 mpv，不循环重试。
  Future<void> verifyCurrentDashInSystemPlayer({
    LocalVerificationRequest? request,
  }) async {
    if (!Platform.isIOS) return;
    final ticket = request ?? beginLocalVerificationRequest();
    if (!ticket.isCurrent || !canVerifyCurrentDashInSystemPlayer) return;
    final NetworkSource networkSource;
    final DashSource dashSource;
    try {
      final source = plPlayerController.dataSource;
      if (source is! NetworkSource) return;
      final dash = source.dash;
      if (dash == null || !dash.isValid) return;
      networkSource = source;
      dashSource = dash;
    } catch (_) {
      return;
    }
    bool sourceCurrent() {
      if (!ticket.isCurrent || isClosed) return false;
      try {
        return identical(plPlayerController.dataSource, networkSource) &&
            identical(networkSource.dash, dashSource) &&
            dashSource.isValid;
      } catch (_) {
        return false;
      }
    }

    if (!sourceCurrent()) return;
    final videoTrack = _dashActiveTrack(dashSource, video: true);
    final audioTrack = _dashActiveTrack(dashSource, video: false);
    final DashSystemPrepareResult prepared;
    _dashVerificationPreparingSource = dashSource;
    try {
      prepared = await prepareDashSystemInput(
        videoUris: videoTrack.uris,
        audioUris: audioTrack.uris,
        videoInitialization: videoTrack.initialization,
        videoIndexRange: videoTrack.indexRange,
        audioInitialization: audioTrack.initialization,
        audioIndexRange: audioTrack.indexRange,
        videoBandwidth: videoTrack.bandwidth,
        audioBandwidth: audioTrack.bandwidth,
        frameRate: videoTrack.frameRate,
        headersFor: dashSource.headersFor,
        renewTrack: dashSource.renewTrack,
        isCancelled: () => !sourceCurrent(),
        isLocalVerification: false,
      );
    } on DashTransportException catch (error) {
      if (!ticket.isCurrent || isClosed) return;
      if (error.kind == DashFailureKind.cancelled) return;
      SmartDialog.showToast('双轨流准备失败，已保留当前播放');
      return;
    } catch (_) {
      if (!ticket.isCurrent || isClosed) return;
      SmartDialog.showToast('双轨流准备失败，已保留当前播放');
      return;
    } finally {
      if (identical(_dashVerificationPreparingSource, dashSource)) {
        _dashVerificationPreparingSource = null;
      }
    }
    if (!sourceCurrent()) {
      await _disposePreparedInput(prepared.input);
      return;
    }
    final selection = networkSource.selection;
    if (!_matchesDashSelection(prepared, selection)) {
      await _disposePreparedInput(prepared.input);
      if (ticket.isCurrent && !isClosed) {
        SmartDialog.showToast('转换后的轨道与原选择不一致，已保留当前播放');
      }
      return;
    }
    if (!ticket.isCurrent || isClosed) {
      await _disposePreparedInput(prepared.input);
      return;
    }
    final state = _prepareLocalVerificationOpen(ticket);
    _dashVerificationSource = dashSource;
    _dashVerificationSession = state.session;
    _dashVerificationPlayback = _playbackId;
    bool stillCurrent() =>
        _isLocalVerificationStateCurrent(state) &&
        ticket.isCurrent &&
        _dashVerificationSession == state.session &&
        _dashVerificationPlayback == _playbackId &&
        identical(_dashVerificationSource, dashSource);
    var opened = false;
    await plPlayerController.openSystemVerification(
      prepared.input,
      videoOwner: videoPlayerKey,
      diagnostics: _buildDashVerificationDiagnostics(prepared, selection),
      start: state.position,
      autoplay: state.wasPlaying,
      isWanted: stillCurrent,
      onInit: () {
        if (!stillCurrent()) return;
        if (plPlayerController.systemFor(videoPlayerKey) == null) return;
        opened = true;
        videoState.value = true;
      },
      onFailure: (reason) {
        if (!_isLocalVerificationStateCurrent(state) ||
            !_stateMatchesContent(state)) {
          return;
        }
        SmartDialog.showToast('$reason，正在恢复原视频');
        unawaited(_restoreOriginalAfterVerification(state));
      },
    );
    if (opened) return;
    if (!_isLocalVerificationStateCurrent(state)) return;
    final ownerLost =
        (plPlayerController.systemSession != null &&
            plPlayerController.systemFor(videoPlayerKey) == null) ||
        (plPlayerController.hasIosMount &&
            plPlayerController.mountFor(videoPlayerKey) == null);
    if (ownerLost) {
      _discardVerificationState(state);
      return;
    }
    unawaited(_restoreOriginalAfterVerification(state));
  }

  Future<void> _disposePreparedInput(SystemPlaybackInput input) async {
    try {
      await input.dispose();
    } on Object {
      // 页面已保留 mpv，准备输入的清理失败不影响原播放。
    }
  }

  bool _matchesDashSelection(
    DashSystemPrepareResult prepared,
    TrackSelection? selection,
  ) {
    final video = prepared.videoTrack;
    final audio = prepared.audioTrack;
    if (!video.isVideo || audio.isVideo) return false;
    if (video.segments.isEmpty || audio.segments.isEmpty) return false;
    if (video.codec.trim().isEmpty || audio.codec.trim().isEmpty) return false;
    if ((video.bitDepth ?? 0) < 10) return false;
    final selected = selection?.video;
    if (selected == null) return false;
    final mode = selection?.dolbyMode;
    final expectedRange = mode?.transfer == 'hlg'
        ? 'HLG'
        : mode != null
        ? 'PQ'
        : null;
    if (expectedRange != null && video.videoRange != expectedRange) {
      return false;
    }
    final meta = selection?.metadata;
    if (meta != null) {
      if (video.dolbyProfile != meta.dvProfile) return false;
      if (video.compatibilityId != meta.compatibilityId) return false;
      if (meta.hasVerifiedBaseLayer) {
        final baseRange = meta.isHlgCompatible ? 'HLG' : 'PQ';
        if (video.videoRange != baseRange) return false;
      }
      if (meta.hasDvConfigEvidence) {
        if (video.rpuPresentFlag != null &&
            meta.rpuPresentFlag != null &&
            video.rpuPresentFlag != meta.rpuPresentFlag) {
          return false;
        }
        if (video.blPresentFlag != null &&
            meta.blPresentFlag != null &&
            video.blPresentFlag != meta.blPresentFlag) {
          return false;
        }
        if (video.elPresentFlag != null &&
            meta.elPresentFlag != null &&
            video.elPresentFlag != meta.elPresentFlag) {
          return false;
        }
      }
      return true;
    }
    final declared = StreamMetadata.fromCodec(selected.codecs);
    final expectedProfile = declared.dvProfile;
    if (video.dolbyProfile != expectedProfile) return false;
    if (expectedProfile == null) return video.compatibilityId == null;
    return video.compatibilityId != null;
  }

  String _buildDashVerificationDiagnostics(
    DashSystemPrepareResult prepared,
    TrackSelection? selection,
  ) {
    final video = prepared.videoTrack;
    final meta = selection?.metadata;
    return [
      '在线双轨受控验证（转换结果）',
      prepared.diagnostics,
      if (meta != null)
        '原选择 DV Profile ${meta.dvProfile ?? '无'} · 兼容标识 ${meta.compatibilityId ?? '未知'}',
      '实际轨道 DV Profile ${video.dolbyProfile ?? '无'} · 兼容标识 ${video.compatibilityId ?? '无'}',
      '实际显示动态范围未知 · 原生杜比视界未验证',
    ].join('\n');
  }

  Future<void> _recoverFromHdrFailure({
    required int playback,
    required int content,
    required int requested,
    required Duration? position,
    required bool wasPlaying,
  }) async {
    try {
      await plPlayerController.stopHdrOutput();
      if (isClosed || playback != _playbackId || content != cid.value) {
        return;
      }
      // Step 1: once per automatic failure, try the independent HDR10 track.
      // Never silently replace a manual quality choice.
      if (!_hdrFallback125Tried) {
        _hdrFallback125Tried = true;
        final selectedVideo = _selection?.video ?? firstVideo;
        final already125 =
            !TrackSelection.dolby(selectedVideo) &&
            selectedVideo.id == VideoQuality.hdr.code;
        final hasIndependentHdr = data.dash?.video?.any(
              (e) =>
                  e.id == VideoQuality.hdr.code &&
                  !TrackSelection.dolby(e) &&
                  e.playUrls.isNotEmpty &&
                  VideoDecodeFormatType.tryParse(e.codecs) != null,
            ) ==
            true;
        if (!already125 && hasIndependentHdr) {
          final beforeSelect = _playbackId;
          final selectFuture = _selectTrack(requested, allowDolby: false);
          final selectAttempt = _selectionId;
          final ok = await selectFuture;
          if (isClosed ||
              selectAttempt != _selectionId ||
              content != cid.value) {
            return;
          }
          if (ok &&
              _playbackId == beforeSelect + 1 &&
              firstVideo.id == VideoQuality.hdr.code &&
              _selection?.requiresHdrOutput == true &&
              _selection?.dolbyMode == null) {
            defaultST = position ?? defaultST;
            playedTime = position;
            _autoPlay.value = true;
            _hdrFallbackLatched = false;
            var initialized = false;
            await playerInit(
              autoplay: wasPlaying,
              onInitSuccess: () => initialized = true,
            );
            if (initialized) {
              if (isClosed || content != cid.value) return;
              return;
            }
            if (isClosed ||
                content != cid.value ||
                selectAttempt != _selectionId) {
              return;
            }
          }
        }
      }
      if (isClosed || content != cid.value) return;
      // Step 2: bounded fallback to a safe SDR track.
      if (_hdrFallbackSdrTried) {
        _autoPlay.value = false;
        _playbackIntent = false;
        plPlayerController.stopHdrOutput();
        return;
      }
      _hdrFallbackSdrTried = true;
      _hdrFallbackLatched = true;
      final beforeSelect = _playbackId;
      final selectFuture = _selectTrack(
        requested,
        forceSdr: true,
        allowDolby: false,
      );
      final selectAttempt = _selectionId;
      final ok = await selectFuture;
      if (!ok) return;
      if (isClosed ||
          selectAttempt != _selectionId ||
          content != cid.value ||
          _playbackId != beforeSelect + 1) {
        return;
      }
      defaultST = position ?? defaultST;
      playedTime = position;
      _autoPlay.value = true;
      var initialized = false;
      await playerInit(
        autoplay: wasPlaying,
        onInitSuccess: () => initialized = true,
      );
      if (!initialized &&
          !isClosed &&
          content == cid.value &&
          selectAttempt == _selectionId) {
        _autoPlay.value = false;
        _playbackIntent = false;
        plPlayerController.stopHdrOutput();
        SmartDialog.showToast('没有可安全播放的视频轨道，请选择其他画质');
      }
    } finally {
      if (!isClosed && content == cid.value) _hdrRecovering = false;
    }
  }

  bool isQuerying = false;
  int _queryId = 0;

  final languages = Rxn<List<LanguageItem>>();
  final currLang = Rxn<String>();
  void setLanguage(String language) {
    if (_isControlledVerification) {
      SmartDialog.showToast('请先退出验证');
      return;
    }
    if (currLang.value == language) return;
    if (!isLoginVideo) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    currLang.value = language;
    queryVideoUrl(fromReset: true);
  }

  Future<LoadingState<PlayUrlModel>> _getVideoUrl(int quality) {
    return VideoHttp.videoUrl(
      cid: cid.value,
      bvid: bvid,
      qn: quality,
      epid: epId,
      seasonId: seasonId,
      tryLook: plPlayerController.tryLook,
      videoType: _actualVideoType ?? videoType,
      language: currLang.value,
      voiceBalance: plPlayerController.enableAudioNormalization,
    );
  }

  DashSource? _createDashSource({
    required int playback,
    required int content,
  }) {
    if (!Platform.isIOS ||
        isFileSource ||
        plPlayerController.isLive ||
        plPlayerController.onlyPlayAudio.value ||
        _localVerification != null ||
        _isControlledVerification) {
      return null;
    }
    try {
      final dash = data.dash;
      if (dash == null) return null;
      final rawVideo = videoUrl;
      final rawAudio = audioUrl;
      if (rawVideo == null ||
          rawAudio == null ||
          rawVideo.isEmpty ||
          rawAudio.isEmpty) {
        return null;
      }
      final videoUri = DashSource.tryMediaUri(rawVideo);
      final audioUri = DashSource.tryMediaUri(rawAudio);
      if (videoUri == null || audioUri == null) return null;
      final selectedVideo = firstVideo;
      if (!_dashTrackMatchesUri(selectedVideo, videoUri, isAudio: false)) {
        return null;
      }
      final audioList = dash.audio;
      if (audioList == null || audioList.isEmpty) return null;
      final audioCode = currentAudioQa?.code;
      AudioItem? selectedAudio;
      for (final item in audioList) {
        if (item.playUrls.isEmpty) continue;
        if (audioCode != null && item.id != audioCode) continue;
        if (_dashTrackMatchesUri(item, audioUri, isAudio: true)) {
          selectedAudio = item;
          break;
        }
      }
      if (selectedAudio == null) return null;
      final timeLength = data.timeLength;
      final dashDuration = dash.duration;
      final timeMs = timeLength != null && timeLength > 0
          ? timeLength
          : dashDuration != null && dashDuration > 0
          ? dashDuration
          : null;
      if (timeMs == null) return null;
      final videoTrack = _buildDashTrackSource(
        item: selectedVideo,
        primary: videoUri,
        video: true,
      );
      final audioTrack = _buildDashTrackSource(
        item: selectedAudio,
        primary: audioUri,
        video: false,
      );
      if (videoTrack == null || audioTrack == null) return null;
      final renewal = _DashRenewalState();
      late final DashSource source;
      source = DashSource(
        video: videoTrack,
        audio: audioTrack,
        playbackId: playback,
        cid: content,
        aid: aid,
        bvid: bvid,
        epId: epId,
        seasonId: seasonId,
        duration: Duration(milliseconds: timeMs),
        minBufferTime: dash.minBufferTime,
        renewTrack: (video) => _renewDashTrack(source, video, renewal),
        isSessionValid: () => _isDashSourceSessionCurrent(source),
      );
      _dashRenewalStates[source] = renewal;
      return source.isValid ? source : null;
    } catch (_) {
      return null;
    }
  }

  bool _dashTrackMatchesUri(
    BaseItem item,
    Uri actual, {
    required bool isAudio,
  }) {
    final target = actual.toString();
    for (final raw in item.playUrls) {
      if (DashSource.tryMediaUri(raw)?.toString() == target) return true;
    }
    try {
      final selected = DashSource.tryMediaUri(
        VideoUtils.getCdnUrl(item.playUrls, isAudio: isAudio),
      );
      if (selected?.toString() == target) return true;
    } catch (_) {}
    return false;
  }

  DashTrackSource? _buildDashTrackSource({
    required BaseItem item,
    required Uri primary,
    required bool video,
  }) {
    if (!DashSource.isAuthorizedMediaUri(primary)) return null;
    final codecid = item.codecid;
    final codec = item.codecs;
    final bandwidth = item.bandWidth;
    final initialization = item.initialization;
    final indexRange = item.indexRange;
    if (codecid == null ||
        codec == null ||
        codec.trim().isEmpty ||
        bandwidth == null ||
        bandwidth <= 0 ||
        initialization == null ||
        indexRange == null) {
      return null;
    }
    final uris = <Uri>[];
    final seen = <String>{};
    void add(Uri? uri) {
      if (uri != null && seen.add(uri.toString())) {
        uris.add(uri);
      }
    }

    add(primary);
    for (final raw in item.playUrls) {
      add(DashSource.tryMediaUri(raw));
    }
    if (uris.isEmpty) return null;
    final track = DashTrackSource(
      id: item.id,
      codecid: codecid,
      codec: codec.trim(),
      bandwidth: bandwidth,
      initialization: initialization.trim(),
      indexRange: indexRange.trim(),
      uris: uris,
      frameRate: video ? double.tryParse(item.frameRate?.trim() ?? '') : null,
      width: video ? item.width : null,
      height: video ? item.height : null,
    );
    return track.isValid ? track : null;
  }

  T? _findRenewedDashTrack<T extends BaseItem>(
    List<T>? tracks,
    DashTrackSource expected,
  ) {
    if (tracks == null) return null;
    for (final item in tracks) {
      if (item.id == expected.id &&
          item.codecid == expected.codecid &&
          (item.codecs?.trim() ?? '') == expected.codec &&
          (item.initialization?.trim() ?? '') == expected.initialization &&
          (item.indexRange?.trim() ?? '') == expected.indexRange &&
          item.playUrls.isNotEmpty) {
        return item;
      }
    }
    return null;
  }

  bool _isDashSourceSessionCurrent(DashSource source) {
    if (!Platform.isIOS ||
        isClosed ||
        isFileSource ||
        plPlayerController.isLive ||
        plPlayerController.onlyPlayAudio.value) {
      return false;
    }
    if (source.cid != cid.value) return false;
    if (source.aid != null && source.aid != aid) return false;
    if (source.bvid != null && source.bvid != bvid) return false;
    if (source.epId != epId || source.seasonId != seasonId) return false;
    // P8 本地样片绝不能靠联网续期读取在线地址。
    if (plPlayerController.isLocalVerification) return false;
    if (_isLocalVerificationOwned) {
      final verification = _localVerification;
      if (verification == null ||
          !_isLocalVerificationStateCurrent(verification) ||
          _dashVerificationSession != verification.session ||
          _dashVerificationPlayback != _playbackId ||
          !identical(_dashVerificationSource, source)) {
        return false;
      }
      final system = plPlayerController.systemSession;
      if (system != null &&
          plPlayerController.systemFor(videoPlayerKey) == null) {
        return false;
      }
      if (plPlayerController.hasIosMount &&
          plPlayerController.mountFor(videoPlayerKey) == null) {
        return false;
      }
      return true;
    }
    if (_playbackId != source.playbackId) return false;
    return true;
  }

  Uri? _renewedDashPrimary(BaseItem item, {required bool isAudio}) {
    try {
      final raw = VideoUtils.getCdnUrl(item.playUrls, isAudio: isAudio);
      return DashSource.tryMediaUri(raw);
    } catch (_) {
      return null;
    }
  }

  RecoveryTrack _recoveryTrackForDashSource(DashSource source) {
    final ctx = _iosRecoveryContext;
    final ctxAudioId = ctx?.audioTrackId;
    final ctxAudioCodec = ctx?.audioCodec;
    return RecoveryTrack(
      videoTrackId: source.video.id.toString(),
      videoCodec: source.video.codec.trim().toLowerCase(),
      videoCodeId: source.video.codecid.toString(),
      audioTrackId: ctxAudioId != null && ctxAudioId.isNotEmpty
          ? ctxAudioId
          : source.audio.id.toString(),
      audioCodec: ctxAudioCodec != null && ctxAudioCodec.isNotEmpty
          ? ctxAudioCodec
          : source.audio.codec.trim().toLowerCase(),
    );
  }

  bool _dashSourceSessionCurrent(DashSource source) {
    try {
      return source.isValid && _isDashSourceSessionCurrent(source);
    } catch (_) {
      return false;
    }
  }

  bool _dashVerificationUsesSource(DashSource source) {
    if (identical(_dashVerificationPreparingSource, source)) return true;
    if (!_isLocalVerificationOwned) return false;
    final verification = _localVerification;
    if (verification == null ||
        !_isLocalVerificationStateCurrent(verification)) {
      return false;
    }
    return _dashVerificationSession == verification.session &&
        _dashVerificationPlayback == _playbackId &&
        identical(_dashVerificationSource, source);
  }

  bool _dashTrackIdentityMatches(
    DashTrackSource original,
    DashTrackSource renewed,
  ) =>
      original.id == renewed.id &&
      original.codecid == renewed.codecid &&
      original.codec.trim() == renewed.codec.trim() &&
      original.initialization.trim() == renewed.initialization.trim() &&
      original.indexRange.trim() == renewed.indexRange.trim();

  bool _dashRenewedTrackMatches(
    DashTrackSource original,
    DashTrackSource renewed,
  ) =>
      _dashTrackIdentityMatches(original, renewed) &&
      renewed.isValid &&
      renewed.uris.isNotEmpty &&
      renewed.uris.every(DashSource.isAuthorizedMediaUri);

  bool _dashVideoMatchesTrack(VideoItem item, DashTrackSource track) =>
      item.id == track.id &&
      item.codecid == track.codecid &&
      (item.codecs?.trim() ?? '') == track.codec.trim() &&
      (item.initialization?.trim() ?? '') == track.initialization.trim() &&
      (item.indexRange?.trim() ?? '') == track.indexRange.trim();

  DashTrackSource? _dashRenewedTrackFor(
    DashSource source, {
    required bool video,
  }) {
    if (!_dashSourceSessionCurrent(source)) return null;
    final renewed = _dashRenewalStates[source]?.result;
    if (renewed == null) return null;
    final original = video ? source.video : source.audio;
    final candidate = video ? renewed.video : renewed.audio;
    return _dashRenewedTrackMatches(original, candidate) ? candidate : null;
  }

  DashTrackSource _dashActiveTrack(DashSource source, {required bool video}) {
    final renewed = _dashRenewedTrackFor(source, video: video);
    return renewed ?? (video ? source.video : source.audio);
  }

  _IosRecoveryAttempt _resolveIosRecoveryAttempt(
    _IosRecoveryAttempt attempt,
  ) {
    final source = attempt.dash;
    if (source == null || !_dashSourceSessionCurrent(source)) return attempt;
    final renewedVideo = _dashRenewedTrackFor(source, video: true);
    final renewedAudio = _dashRenewedTrackFor(source, video: false);
    if (renewedVideo == null || renewedAudio == null) return attempt;
    if (!_dashVideoMatchesTrack(attempt.selection.video, source.video)) {
      return attempt;
    }
    final originalAudio = attempt.audioTrack;
    if (originalAudio != null &&
        !_dashTrackIdentityMatches(originalAudio, renewedAudio)) {
      return attempt;
    }
    final videoUris = renewedVideo.uris;
    final audioUris = renewedAudio.uris;
    if (videoUris.isEmpty || audioUris.isEmpty) return attempt;
    if (attempt.addressIndex < 0 ||
        attempt.addressIndex >= videoUris.length) {
      return attempt;
    }
    final videoUri = videoUris[attempt.addressIndex];
    final audioUri = audioUris.first;
    if (!DashSource.isAuthorizedMediaUri(videoUri) ||
        !DashSource.isAuthorizedMediaUri(audioUri)) {
      return attempt;
    }
    final backups = <String>[
      for (final uri in videoUris.skip(1))
        if (DashSource.isAuthorizedMediaUri(uri)) uri.toString(),
    ];
    return attempt.withAddress(
      videoSource: videoUri.toString(),
      audioSource: audioUri.toString(),
      addressIndex: attempt.addressIndex,
      backupUrls: backups,
    );
  }

  Future<List<Uri>> _renewDashTrack(
    DashSource source,
    bool video,
    _DashRenewalState renewal,
  ) {
    if (!_dashSourceSessionCurrent(source)) {
      return Future<List<Uri>>.error(StateError('播放会话已变化'));
    }
    var future = renewal.future;
    if (future == null) {
      // 系统路线的 DashTransport 续期与 mpv 主动续期共用账本里同内容同轨的
      // 预算；同一 DashSource 的音视频两轨共享同一次续期，只占用一次预算。
      // P9 手动验证使用同一数据源交接，但不消耗正常内容的恢复预算。
      if (!_dashVerificationUsesSource(source) &&
          !_iosRecovery.consumeTrackRenewal(
            _recoveryTrackForDashSource(source),
          )) {
        return Future<List<Uri>>.error(StateError('本轨主动续期次数已用完'));
      }
      future = _performDashRenewal(source, renewal);
      renewal.future = future;
    }
    return _finishDashRenewal(source, video, future);
  }

  Future<List<Uri>> _finishDashRenewal(
    DashSource source,
    bool video,
    Future<_DashRenewedTracks> future,
  ) async {
    final _DashRenewedTracks renewed;
    try {
      renewed = await future;
    } on StateError catch (error) {
      if (!_dashSourceSessionCurrent(source)) {
        throw StateError('播放会话已变化');
      }
      throw StateError(error.message);
    } catch (_) {
      if (!_dashSourceSessionCurrent(source)) {
        throw StateError('播放会话已变化');
      }
      throw StateError('刷新播放地址失败');
    }
    if (!_dashSourceSessionCurrent(source)) {
      throw StateError('播放会话已变化');
    }
    final original = video ? source.video : source.audio;
    final track = video ? renewed.video : renewed.audio;
    if (!_dashRenewedTrackMatches(original, track)) {
      throw StateError('刷新结果与当前轨道不一致');
    }
    return track.uris;
  }

  Future<_DashRenewedTracks> _performDashRenewal(
    DashSource source,
    _DashRenewalState renewal,
  ) async {
    final LoadingState<PlayUrlModel> result;
    try {
      result = await _getVideoUrl(
        source.video.id,
      ).timeout(const Duration(seconds: 4));
    } catch (_) {
      throw StateError('刷新播放地址失败');
    }
    if (!_dashSourceSessionCurrent(source)) {
      throw StateError('播放会话已变化');
    }
    if (result is! Success<PlayUrlModel>) {
      throw StateError('刷新播放地址失败');
    }
    final dash = result.response.dash;
    if (dash == null) {
      throw StateError('刷新结果缺少分轨信息');
    }
    final newVideo = _findRenewedDashTrack(dash.video, source.video);
    final newAudio = _findRenewedDashTrack(dash.audio, source.audio);
    if (newVideo == null || newAudio == null) {
      throw StateError('刷新结果与当前轨道不一致');
    }
    final videoPrimary = _renewedDashPrimary(newVideo, isAudio: false);
    final audioPrimary = _renewedDashPrimary(newAudio, isAudio: true);
    if (videoPrimary == null || audioPrimary == null) {
      throw StateError('刷新地址无效');
    }
    final renewedVideo = _buildDashTrackSource(
      item: newVideo,
      primary: videoPrimary,
      video: true,
    );
    final renewedAudio = _buildDashTrackSource(
      item: newAudio,
      primary: audioPrimary,
      video: false,
    );
    if (renewedVideo == null || renewedAudio == null) {
      throw StateError('刷新地址无效');
    }
    if (!_dashRenewedTrackMatches(source.video, renewedVideo) ||
        !_dashRenewedTrackMatches(source.audio, renewedAudio)) {
      throw StateError('刷新结果与当前轨道不一致');
    }
    final renewed = _DashRenewedTracks(
      video: renewedVideo,
      audio: renewedAudio,
    );
    renewal.result = renewed;
    return renewed;
  }

  Future<void> _supplementVideoQualities(bool Function() current) async {
    final quality = data.missingVideoQualityBelowHighest;
    if (quality == -1) return;
    if (quality == VideoQuality.hdr.code) {
      _hdr125Attempted = true;
      if (Platform.isIOS &&
          Pref.dynamicRangeMode == DynamicRangeMode.forceSdr) {
        return;
      }
      try {
        final result = await _getVideoUrl(
          quality,
        ).timeout(const Duration(seconds: 4));
        if (!current()) return;
        if (result case Success(:final response)) {
          data.dash!.video!.merge(response.dash?.video);
        }
      } catch (_) {
        if (!current()) return;
      }
      return;
    }
    final result = await _getVideoUrl(quality);
    if (!current()) return;
    if (result case Success(:final response)) {
      data.dash!.video!.merge(response.dash?.video);
    }
  }

  Volume? volume;

  // 视频链接
  /// TODO: merge [DownloadHttp.getVideoUrl].
  Future<void> queryVideoUrl({
    bool fromReset = false,
    bool autoFullScreenFlag = false,
  }) async {
    final verificationState = _localVerification;
    final preservePlayback =
        fromReset && (verificationState != null || plPlayerController.hasEngine);
    final resumePlay = preservePlayback
        ? (verificationState?.wasPlaying ??
              (plPlayerController.enginePlaying || _playbackIntent))
        : null;
    final resumePosition = preservePlayback
        ? (verificationState?.position ?? plPlayerController.currentPosition)
        : null;
    ++_localVerificationRequestId;
    _cancelIosRecovery(reason: '切换视频');
    if (_isControlledVerification) {
      final state = _localVerification;
      if (state != null) _discardVerificationState(state);
      if (plPlayerController.systemFor(videoPlayerKey) != null ||
          plPlayerController.isVerificationSession) {
        await plPlayerController.stopHdrOutput();
      }
      plPlayerController.cancelOpening(videoPlayerKey);
    }
    if (isFileSource) {
      return initPlayerIfNeeded(autoFullScreenFlag);
    }
    if (isQuerying && !fromReset) {
      return;
    }
    final query = ++_queryId;
    final content = cid.value;
    bool current() => !isClosed && query == _queryId && content == cid.value;
    isQuerying = true;
    try {
      await _queryVideoUrl(
        fromReset,
        autoFullScreenFlag,
        current,
        resumePlay: resumePlay,
        resumePosition: resumePosition,
      );
    } finally {
      if (query == _queryId) isQuerying = false;
    }
  }

  @pragma('vm:prefer-inline')
  Future<void> _queryVideoUrl(
    bool fromReset,
    bool autoFullScreenFlag,
    bool Function() current, {
    bool? resumePlay,
    Duration? resumePosition,
  }) async {
    final selection = ++_selectionId;
    ++_playbackId;
    _playbackIntent = false;
    _playbackStarted = false;
    bool valid() => current() && selection == _selectionId;
    if (plPlayerController.enableSponsorBlock && isBlock && !fromReset) {
      querySponsorBlock(bvid: bvid, cid: cid.value);
    }
    if (PlatformUtils.isMobile || Platform.isLinux) {
      final isWiFi = await ConnectivityUtils.isWiFi;
      if (!valid()) return;
      if (plPlayerController.cacheVideoQa == null) {
        plPlayerController
          ..cacheVideoQa = isWiFi
              ? Pref.defaultVideoQa
              : Pref.defaultVideoQaCellular
          ..cacheAudioQa = isWiFi
              ? Pref.defaultAudioQa
              : Pref.defaultAudioQaCellular;
      }
      preferCodecs = isWiFi ? Pref.preferCodecs : Pref.preferCodecsCellular;
    }

    _resetTrackState();
    final result = await _getVideoUrl(VideoQuality.hdrVivid.code);
    if (!valid()) return;

    if (result case Success(:final response)) {
      data = response;
      if (data.dash != null) await _supplementVideoQualities(valid);
      if (!valid()) return;

      languages.value = data.language?.items;
      currLang.value = data.curLanguage;

      volume = data.volume;

      if (!fromReset) {
        final progress = args.remove('progress');
        if (progress != null) {
          defaultST = Duration(milliseconds: progress);
        } else {
          defaultST = Duration(milliseconds: data.lastPlayTime);
        }
      } else if (resumePosition != null) {
        playedTime = resumePosition;
        defaultST = resumePosition;
      }

      if (!isUgc && !fromReset && plPlayerController.enablePgcSkip) {
        if (data.clipInfoList case final clipInfoList?) {
          resetBlock();
          handleSBData(clipInfoList);
        }
      }

      if (data.acceptDesc?.contains('试看') == true) {
        SmartDialog.showToast(
          '该视频为专属视频，仅提供试看',
          displayTime: const Duration(seconds: 3),
        );
      }
      final dash = data.dash;
      if (dash == null) {
        if (data.durl case final durl? when durl.isNotEmpty) {
          // it will cause all files to be opened simultaneously
          if (durl.length > 1) {
            // TODO: refa
            final sb = StringBuffer('edl://!no_chapters;');
            for (var i in durl) {
              final video = VideoUtils.getCdnUrl(i.playUrls);
              sb.write('%${video.length}%$video,length=${i.length! / 1000};');
            }
            videoUrl = sb.toString();
          } else {
            videoUrl = VideoUtils.getCdnUrl(durl.single.playUrls);
          }

          audioUrl = '';

          // 实际为FLV/MP4格式，但已被淘汰，这里仅做兜底处理
          final videoQuality = VideoQuality.fromFormat(
            data.quality!,
            data.supportFormats,
          );
          firstVideo = VideoItem(
            id: data.quality!,
            baseUrl: videoUrl,
            codecs: 'avc1',
            quality: videoQuality,
          );
          _setVideoHeight();
          currentDecodeFormats = VideoDecodeFormatType.AVC;
          currentVideoQa.value = videoQuality;
          if (Platform.isWindows || Platform.isIOS) {
            _requestedVideoQa = plPlayerController.cacheVideoQa ?? data.quality;
            _playedVideoQa = videoQuality;
            _manualVideoQa = false;
          }
          await initPlayerIfNeeded(autoFullScreenFlag, autoplay: resumePlay);
          if (!current()) return;
          return;
        } else {
          SmartDialog.showToast('视频资源不存在');
          _autoPlay.value = false;
          videoState.value = false;
          if (plPlayerController.isFullScreen.value) {
            plPlayerController.triggerFullScreen(status: false);
          }
          return;
        }
      }

      final video = dash.video;
      if (video == null || video.isEmpty) {
        Utils.reportError('DASH 视频轨道为空');
        return;
      }
      if (!await _selectTrack(plPlayerController.cacheVideoQa!)) return;
      if (!current()) return;
      if (data.supportFormats?.isNotEmpty != true) {
        data.supportFormats = [
          for (final quality in video.availableVideoQualities)
            FormatItem(
              quality: quality,
              newDesc: VideoQuality.fromCode(quality).desc,
            ),
        ];
      }

      AudioItem? firstAudio;
      final audioList = dash.audio
          ?.where((a) => a.playUrls.isNotEmpty)
          .toList();
      if (audioList != null && audioList.isNotEmpty) {
        firstAudio = VideoUtils.findTargetAudio(
          audioList,
          plPlayerController.cacheAudioQa,
        );
        audioUrl = VideoUtils.getCdnUrl(firstAudio.playUrls, isAudio: true);
        currentAudioQa = AudioQuality.fromCode(firstAudio.id);
      } else {
        audioUrl = '';
      }
      await initPlayerIfNeeded(autoFullScreenFlag, autoplay: resumePlay);
      if (!current()) return;
    } else {
      _autoPlay.value = false;
      videoState.value = false;
      if (plPlayerController.isFullScreen.value) {
        plPlayerController.triggerFullScreen(status: false);
      }
      result.toast();
    }
  }

  late final List<PostSegmentModel> postList = <PostSegmentModel>[];
  SegmentPreview? _preview;

  Future<void> previewSegment(PostSegmentModel item) async {
    final p = plPlayerController;
    final original = cid.value;
    final epoch = p.outputEpoch.value;
    final intent = p.intentRevision;
    _preview?.cancel();
    final preview = _preview = SegmentPreview(
      listen: p.addPositionListener,
      unlisten: p.removePositionListener,
      seek: p.seekTo,
      valid: () => !isClosed && original == cid.value &&
          epoch == p.outputEpoch.value && !_isControlledVerification,
      resume: () async {
        if (!p.enginePlaying && p.intentRevision == intent) await p.play();
      },
    );
    await preview.start(item.segment.first, item.segment.second);
  }

  void onBlock(BuildContext context) {
    if (postList.isEmpty) {
      postList.add(PostSegmentModel.at(plPlayerController.positionInMilliseconds / 1000));
    }
    if (plPlayerController.isFullScreen.value || showVideoSheet) {
      final child = PostPanel(
        enableSlide: false,
        videoDetailController: this,
        plPlayerController: plPlayerController,
      );
      PageUtils.showVideoBottomSheet(
        context,
        child: plPlayerController.darkVideoPage
            ? Theme(data: ThemeUtils.darkTheme, child: child)
            : child,
      );
    } else {
      childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => PostPanel(
          videoDetailController: this,
          plPlayerController: plPlayerController,
        ),
      );
    }
  }

  late final showVP = true.obs;
  late final viewPointList = <ViewPointSegment>[].obs;

  final RxList<Subtitle> subtitles = RxList<Subtitle>();
  final Map<int, SubtitleData> vttSubtitles = {};
  late final vttSubtitlesIndex = (-1).obs;
  // 无纹理 iOS 输出使用的 Flutter 字幕数据；正偏移让字幕延后显示。
  final Rx<SubtitleDocument?> subtitleDocument = Rx<SubtitleDocument?>(null);
  final RxInt subtitleDelayMs = 0.obs;
  final Map<int, SubtitleDocument> _parsedSubtitles = {};
  int _subtitleRequestId = 0;

  void setSubtitleDelay(Duration delay) {
    final value = delay.inMilliseconds;
    if (value == subtitleDelayMs.value) return;
    subtitleDelayMs.value = value;
    plPlayerController.setSubtitleDelay(Duration(milliseconds: value));
  }

  Future<SubtitleData?> loadFileSubtitle({
    required String path,
    required String fileName,
  }) async {
    if (_isControlledVerification) return null;
    SubtitleData? data;
    final length = subtitles.length;
    final content = cid.value;
    final verification = _localVerificationSessionId;
    bool current() =>
        !isClosed &&
        content == cid.value &&
        verification == _localVerificationSessionId &&
        !_isControlledVerification;
    if (SubtitleUtils.isJson(fileName)) {
      final file = File(path);
      final stream = file.openRead().transform(utf8.decoder);
      final buffer = StringBuffer();
      await for (final chunk in stream) {
        if (!current()) return null;
        buffer.write(chunk);
      }
      if (!current()) return null;
      String sub = buffer.toString();
      sub = await compute<List, String>(
        SubtitleUtils.json2Vtt,
        jsonDecode(sub)['body'],
      );
      if (!current()) return null;
      data = (isData: true, id: sub);
      vttSubtitles[length] = data;
    } else {
      if (!current()) return null;
      data = (isData: false, id: path);
      vttSubtitles[length] = data;
    }
    return data;
  }

  // 设定字幕轨道
  Future<void> setSubtitle(int index) async {
    if (_isControlledVerification) return;
    if (index > 0 && index > subtitles.length) return;
    final requestId = ++_subtitleRequestId;
    final content = cid.value;
    final verification = _localVerificationSessionId;
    bool current() =>
        !isClosed &&
        content == cid.value &&
        verification == _localVerificationSessionId &&
        requestId == _subtitleRequestId &&
        !_isControlledVerification;
    if (index <= 0) {
      if (!_usesFlutterSubtitleDocument) {
        await plPlayerController.videoPlayerController?.setSubtitleTrack(.no());
      }
      if (!current()) return;
      subtitleDocument.value = null;
      vttSubtitlesIndex.value = index;
      return;
    }

    var subtitle = vttSubtitles[index - 1];
    if (subtitle == null) {
      final rawSub = subtitles[index - 1];
      if (rawSub is LocalSubtitle) {
        subtitle = await loadFileSubtitle(
          path: rawSub.path,
          fileName: PathUtils.subtitleExt,
        );
      } else {
        final result = await VideoHttp.getSubtitles(
          subtitles[index - 1].subtitleUrl!,
        );
        if (current() && result != null) {
          subtitle = (isData: true, id: result);
          vttSubtitles[index - 1] = subtitle;
        } else {
          return;
        }
      }
    }
    if (subtitle == null || !current()) return;
    await _setSub(index, subtitle, requestId);
  }

  Future<void> _setSub(
    int index,
    SubtitleData subtitle,
    int requestId,
  ) async {
    if (_isControlledVerification) return;
    final content = cid.value;
    final verification = _localVerificationSessionId;
    final sub = subtitles[index - 1];
    bool current() =>
        !isClosed &&
        content == cid.value &&
        verification == _localVerificationSessionId &&
        requestId == _subtitleRequestId &&
        !_isControlledVerification;

    final needsDocument = _usesFlutterSubtitleDocument;
    var document = needsDocument ? _parsedSubtitles[index - 1] : null;
    if (needsDocument && document == null) {
      document = await _parseSubtitleDocument(subtitle);
      if (!current()) return;
      if (document != null) {
        _parsedSubtitles[index - 1] = document;
      }
    }
    if (!current()) return;
    if (!needsDocument) {
      String subUri = subtitle.id;
      if (subtitle.isData) {
        subUri = 'memory://$subUri';
      }
      await plPlayerController.videoPlayerController?.setSubtitleTrack(
        SubtitleTrack(subUri, sub.lanDoc, sub.lan, uri: true),
      );
      if (!current()) return;
      plPlayerController.applySubtitleDelay();
    }
    vttSubtitlesIndex.value = index;
    subtitleDocument.value = needsDocument ? document : null;
  }

  bool get _usesFlutterSubtitleDocument {
    final player = plPlayerController;
    if (player.isLive || _isControlledVerification) return false;
    final backend = player.playbackBackend;
    return backend == PlaybackBackend.avPlayerFormal ||
        backend == PlaybackBackend.iosMpvEdr ||
        (backend == PlaybackBackend.iosMpvSdr && player.iosPresentationEngine != null);
  }

  Future<SubtitleDocument?> _parseSubtitleDocument(
    SubtitleData subtitle,
  ) async {
    try {
      if (subtitle.isData) {
        return SubtitleDocument.parse(subtitle.id);
      }
      final content = await File(subtitle.id).readAsString();
      return SubtitleDocument.parse(content);
    } on Object {
      return null;
    }
  }

  // interactive video
  int? graphVersion;
  EdgeInfoData? steinEdgeInfo;
  late final RxBool showSteinEdgeInfo = false.obs;
  int _edgeRevision = 0;

  bool get hasIosControls {
    plPlayerController.outputEpoch.value;
    return IosPlayerOptions.current.useControls &&
        plPlayerController.iosPresentationEngine != null &&
        plPlayerController.iosViewport != null && !isLocalVerificationActive;
  }

  List<Choice> get interactiveChoices => showSteinEdgeInfo.value
      ? steinEdgeInfo?.edges?.questions?.firstOrNull?.choices ?? const []
      : const [];

  Future<void> selectInteractiveChoice(Choice choice) async {
    if (!interactiveChoices.contains(choice)) return;
    final revision = _edgeRevision;
    showSteinEdgeInfo.value = false;
    final changed = await ugcIntroCtr.onChangeEpisode(choice, isStein: true);
    if (isClosed) return;
    if (!changed) {
      if (_edgeRevision == revision) showSteinEdgeInfo.value = true;
      return;
    }
    if ((choice.cid == null || cid.value == choice.cid) &&
        _edgeRevision == revision + 1) {
      await getSteinEdgeInfo(choice.id);
    }
  }

  Future<void> getSteinEdgeInfo([int? edgeId]) async {
    final revision = ++_edgeRevision;
    final source = cid.value;
    steinEdgeInfo = null;
    try {
      final res = await Request().get(
        '/x/stein/edgeinfo_v2',
        queryParameters: {
          'bvid': bvid,
          'graph_version': graphVersion,
          'edge_id': ?edgeId,
        },
      );
      if (isClosed || source != cid.value || revision != _edgeRevision) return;
      if (res.data['code'] == 0) {
        steinEdgeInfo = EdgeInfoData.fromJson(res.data['data']);
      } else {
        if (kDebugMode) {
          debugPrint('getSteinEdgeInfo 请求失败');
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('getSteinEdgeInfo 异常');
    }
  }

  late bool continuePlayingPart = Pref.continuePlayingPart;

  Future<void> _queryPlayInfo() async {
    final content = cid.value;
    final currentAid = aid;
    final currentBvid = bvid;
    final verification = _localVerificationSessionId;
    bool current() =>
        !isClosed &&
        content == cid.value &&
        currentAid == aid &&
        currentBvid == bvid &&
        verification == _localVerificationSessionId;
    ++_subtitleRequestId;
    _parsedSubtitles.clear();
    subtitleDocument.value = null;
    vttSubtitles.clear();
    vttSubtitlesIndex.value = 0;
    if (plPlayerController.showViewPoints) {
      viewPointList.clear();
    }
    final res = await VideoHttp.playInfo(
      bvid: currentBvid,
      cid: content,
      seasonId: seasonId,
      epId: epId,
    );
    if (!current()) return;
    if (res case Success(:final response)) {
      // interactive video
      if (isUgc && graphVersion == null) {
        try {
          if (ugcIntroCtr.videoDetail.value.rights?.isSteinGate == 1) {
            graphVersion = response.interaction?.graphVersion;
            getSteinEdgeInfo();
          }
        } catch (e) {
          if (kDebugMode) debugPrint('处理互动视频失败');
        }
      }

      if (isUgc && continuePlayingPart) {
        continuePlayingPart = false;
        final lastCid = response.lastPlayCid;
        if (lastCid != null && lastCid != 0 && lastCid != cid.value) {
          try {
            final pages = ugcIntroCtr.videoDetail.value.pages;
            if (pages != null && pages.length > 1) {
              final index = pages.indexWhere((item) => item.cid == lastCid);
              if (index != -1) {
                onAddItem(index);
              }
            }
          } catch (_) {}
        }
      }

      if (plPlayerController.showViewPoints &&
          response.viewPoints?.firstOrNull?.type == 2) {
        try {
          final duration = (data.timeLength! / 1000);
          viewPointList.value = response.viewPoints!
              .map((e) => e.toSegment(duration))
              .toList();
        } catch (_) {}
      }

      if (response.subtitle?.subtitles case final sub? when (sub.isNotEmpty)) {
        _setSubtitle(sub);
      } else if (!Accounts.main.isLogin) {
        final res = await DmGrpc.dmView(currentAid, content);
        if (!current()) return;
        if (res case Success(:final response)) {
          if (DmGrpc.dmViewToSubtitle(response) case final sub?
              when (sub.isNotEmpty)) {
            _setSubtitle(sub);
          }
        } else {
          res.toast();
        }
      }
    }
  }

  Future<void> _setSubtitle(List<Subtitle> sub) async {
    if (_isControlledVerification) return;
    final content = cid.value;
    final currentBvid = bvid;
    final verification = _localVerificationSessionId;
    final requestId = _subtitleRequestId;
    final idx = switch (Pref.subtitlePreferenceV2) {
      .off => 0,
      .on => 1,
      .withoutAi => sub.first.lan.startsWith('ai') ? 0 : 1,
      .auto =>
        !sub.first.lan.startsWith('ai') ||
                (PlatformUtils.isMobile &&
                    (await FlutterVolumeController.getVolume() ?? 0.0) <= 0.0)
            ? 1
            : 0,
    };
    if (isClosed ||
        content != cid.value ||
        currentBvid != bvid ||
        verification != _localVerificationSessionId ||
        requestId != _subtitleRequestId ||
        _isControlledVerification) {
      return;
    }
    subtitles.value = sub;
    await setSubtitle(idx);
  }

  void updateMediaListHistory(int aid) {
    if (args['sortField'] != null) {
      VideoHttp.medialistHistory(
        desc: _mediaDesc ? 1 : 0,
        oid: aid,
        upperMid: args['mediaId'],
      );
    }
  }

  void makeHeartBeat() {
    if (_isControlledVerification) {
      return;
    }
    if (plPlayerController.enableHeart &&
        !plPlayerController.playerStatus.isCompleted &&
        playedTime != null) {
      try {
        plPlayerController.makeHeartBeat(
          data.timeLength != null
              ? (data.timeLength! - playedTime!.inMilliseconds).abs() <= 1000
                    ? -1
                    : playedTime!.inSeconds
              : playedTime!.inSeconds,
          type: HeartBeatType.completed,
          isManual: true,
          aid: aid,
          bvid: bvid,
          cid: cid.value,
          epid: isUgc ? null : epId,
          seasonId: isUgc ? null : seasonId,
          pgcType: isUgc ? null : pgcType,
          videoType: videoType,
        );
      } catch (_) {}
    }
  }

  @override
  void onClose() {
    _preview?.cancel();
    final wasVerification = _isControlledVerification;
    _pageShown = false;
    _iosPipSwitching = false;
    ++_iosPipRequestId;
    _activeIosPipAutoRequest = 0;
    plPlayerController.removeStatusLister(_onPlaybackStatusChanged);
    if (Platform.isIOS) {
      plPlayerController.clearIosPipHandlers(this);
      plPlayerController.iosDisplay?.removeListener(
        _onIosDisplayCapabilitiesChanged,
      );
    }
    _iosCapabilityTimer?.cancel();
    _iosCapabilityTimer = null;
    _cancelPendingPlayback();
    cid.close();
    if (isFileSource && !wasVerification) {
      cacheLocalProgress();
    }
    introScrollCtr?.dispose();
    introScrollCtr = null;
    tabCtr.dispose();
    _scrollCtr?.dispose();
    animController
      ?..removeListener(_animListener)
      ..dispose();
    ++_subtitleRequestId;
    _parsedSubtitles.clear();
    subtitleDocument.value = null;
    subtitles.clear();
    vttSubtitles.clear();
    _iosCapabilityVersionIds.clear();
    super.onClose();
  }

  void _cancelPendingPlayback() {
    ++_pageHiddenTick;
    ++_localVerificationRequestId;
    ++_localVerificationSessionId;
    _clearDashVerificationHandoff();
    _cancelIosRecovery(reason: '页面或选集已切换');
    final verification = _localVerification;
    _localVerification = null;
    if (verification != null) {
      _restoreVerificationTransientState(verification);
      playedTime = verification.position ?? playedTime;
      defaultST = verification.position ?? defaultST;
      if (plPlayerController.systemFor(videoPlayerKey) != null &&
          (plPlayerController.isVerificationSession ||
              plPlayerController.isLocalVerification)) {
        unawaited(plPlayerController.stopHdrOutput());
      }
    }
    ++_queryId;
    ++_selectionId;
    ++_playbackId;
    _playbackIntent = false;
    _playbackStarted = false;
    isQuerying = false;
    _clearManualQualityBaseline();
    plPlayerController.cancelOpening(videoPlayerKey);
  }

  void onReset({bool isStein = false}) {
    _preview?.cancel();
    postList.clear();
    final wasVerification = _isControlledVerification;
    _cancelPendingPlayback();
    _resetTrackState();
    if (isFileSource && !wasVerification) {
      cacheLocalProgress();
    }

    playedTime = null;
    defaultST = null;
    videoUrl = null;
    audioUrl = null;

    // Clear buttons that refer to the previous CID before opening a new one.
    while (listData.isNotEmpty) {
      onRemoveItem(listData.length - 1, listData.last);
    }

    // danmaku
    savedDanmaku = null;

    // subtitle
    ++_subtitleRequestId;
    _parsedSubtitles.clear();
    subtitleDocument.value = null;
    subtitles.clear();
    vttSubtitlesIndex.value = -1;
    vttSubtitles.clear();

    // sponsor block
    if (blockConfig.enableBlock) {
      resetBlock();
    }

    // view point
    if (plPlayerController.showViewPoints) {
      viewPointList.clear();
    }

    // volume
    volume = null;

    if (!isFileSource) {
      // language
      languages.value = null;
      currLang.value = null;

      // dm trend
      if (plPlayerController.showDmChart) {
        dmTrend.value = null;
      }

      // interactive video
      if (!isStein) {
        graphVersion = null;
      }
      ++_edgeRevision;
      steinEdgeInfo = null;
      showSteinEdgeInfo.value = false;
    }
  }

  late final Rx<LoadingState<List<double>>?> dmTrend =
      Rx<LoadingState<List<double>>?>(null);
  late final RxBool showDmTrendChart = true.obs;

  Future<void> _getDmTrend() async {
    final content = cid.value;
    final currentAid = aid;
    final currentBvid = bvid;
    final verification = _localVerificationSessionId;
    bool current() =>
        !isClosed &&
        content == cid.value &&
        currentAid == aid &&
        currentBvid == bvid &&
        verification == _localVerificationSessionId;
    dmTrend.value = LoadingState<List<double>>.loading();
    try {
      final res = await Request().get(
        'https://bvc.bilivideo.com/pbp/data',
        queryParameters: {
          'aid': currentAid,
          'bvid': currentBvid,
          'cid': content,
          'r': 'loader',
        },
        options: Options(
          headers: {
            'user-agent': BrowserUa.pc,
            'origin': 'https://www.bilibili.com',
            'referer': 'https://www.bilibili.com/video/$currentBvid',
          },
        ),
      );
      if (!current()) return;
      dynamic json;
      try {
        json = (res.data['modules'] as List).first['params']['data'];
      } catch (_) {
        json = res.data;
      }
      final data = PbpData.fromJson(json);
      final stepSec = data.stepSec ?? 0;
      if (!current()) return;
      if (stepSec != 0 && data.events?.eDefault?.isNotEmpty == true) {
        dmTrend.value = Success(data.events!.eDefault!);
        return;
      }
      dmTrend.value = const Error(null);
    } catch (e) {
      if (current()) dmTrend.value = const Error(null);
      if (kDebugMode) debugPrint('获取弹幕趋势失败');
    }
  }

  void showNoteList(BuildContext context) {
    String? title;
    try {
      title = ugcIntroCtr.videoDetail.value.title;
    } catch (_) {}
    if (plPlayerController.isFullScreen.value || showVideoSheet) {
      final child = NoteListPage(
        oid: aid,
        enableSlide: false,
        heroTag: heroTag,
        isStein: graphVersion != null,
        title: title,
      );
      PageUtils.showVideoBottomSheet(
        context,
        child: plPlayerController.darkVideoPage
            ? Theme(data: ThemeUtils.darkTheme, child: child)
            : child,
      );
    } else {
      childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => NoteListPage(
          oid: aid,
          heroTag: heroTag,
          isStein: graphVersion != null,
          title: title,
        ),
      );
    }
  }

  @pragma('vm:notify-debugger-on-exception')
  bool onSkipSegment() {
    try {
      if (plPlayerController.enableBlock) {
        if (listData.lastOrNull case final SegmentModel item) {
          onSkip(item);
          onRemoveItem(listData.indexOf(item), item);
          return true;
        }
      }
    } catch (_) {
      Utils.reportError('跳过片段失败');
    }
    return false;
  }

  void toAudioPage() {
    int? id;
    int? extraId;
    PlaylistSource from = PlaylistSource.UP_ARCHIVE;
    if (isPlayAll) {
      id = args['mediaId'];
      extraId = sourceType.extraId;
      from = sourceType.playlistSource!;
    } else if (isUgc) {
      try {
        id = ugcIntroCtr.videoDetail.value.ugcSeason?.id;
        if (id != null) {
          extraId = 8;
          from = PlaylistSource.MEDIA_LIST;
        }
      } catch (_) {}
    }
    AudioPage.toAudioPage(
      itemType: 1,
      id: id,
      oid: aid,
      subId: [cid.value],
      from: from,
      heroTag: _autoPlay.value ? heroTag : null,
      start: playedTime,
      audioUrl: audioUrl,
      extraId: extraId,
    );
  }

  Future<void> onDownload(
    BuildContext context, {
    Future<void> Function(VideoDownloads)? present,
  }) async {
    final source = cid.value;
    VideoDetailData? videoDetail;
    List<ugc.BaseEpisodeItem>? episodes;
    PgcInfoModel? pgcItem;
    if (isUgc) {
      try {
        videoDetail = ugcIntroCtr.videoDetail.value;
        if (videoDetail.ugcSeason?.sections case final sections?) {
          episodes = <ugc.BaseEpisodeItem>[];
          for (final i in sections) {
            if (i.episodes case final e?) {
              episodes.addAll(e);
            }
          }
        } else {
          episodes = videoDetail.pages;
        }
      } catch (_) {
        if (kDebugMode) {
          debugPrint('读取下载信息失败（UGC）');
        }
      }
    } else {
      try {
        pgcItem = pgcIntroCtr.pgcItem;
        episodes = pgcItem.episodes;
      } catch (_) {
        if (kDebugMode) {
          debugPrint('读取下载信息失败（PGC）');
        }
      }
    }
    if (episodes != null && episodes.isNotEmpty) {
      final downloadService = Get.find<DownloadService>();
      await downloadService.waitForInitialization;
      if (!context.mounted) {
        return;
      }
      final Set<int> cidSet = downloadService.downloadList
          .followedBy(downloadService.waitDownloadQueue)
          .map((e) => e.cid)
          .toSet();
      final targetCid = isUgc ? ugcIntroCtr.seasonCid ?? cid.value : cid.value;
      final index = episodes.indexWhere((e) => e.cid == targetCid);

      if (source != cid.value || isClosed) return;
      final selection = VideoDownloads(
        service: downloadService,
        index: index,
        videoDetail: videoDetail,
        pgcItem: pgcItem,
        episodes: episodes,
        cidSet: cidSet,
      );
      if (present != null) return present(selection);
      showModalBottomSheet(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        constraints: BoxConstraints(
          maxWidth: min(640, MediaQuery.shortestSideOf(context)),
        ),
        builder: (context) {
          final maxChildSize =
              PlatformUtils.isMobile && !MediaQuery.isPortraitOf(context)
              ? 1.0
              : 0.7;
          return DraggableScrollableSheet(
            snap: true,
            expand: false,
            minChildSize: 0,
            snapSizes: [maxChildSize],
            maxChildSize: maxChildSize,
            initialChildSize: maxChildSize,
            builder: (context, scrollController) => DownloadPanel(
              selection: selection,
              scrollController: scrollController,
              ugcIntroController: isUgc ? ugcIntroCtr : null,
            ),
          );
        },
      );
    }
  }

  void editPlayUrl() {
    String videoUrl = this.videoUrl ?? '';
    String audioUrl = this.audioUrl ?? '';
    Widget textField({
      required String label,
      required String initialValue,
      required ValueChanged<String> onChanged,
    }) => TextFormField(
      minLines: 1,
      maxLines: 3,
      onChanged: onChanged,
      initialValue: initialValue,
      decoration: InputDecoration(
        label: Text(label),
        border: const OutlineInputBorder(),
      ),
    );
    showDialog(
      context: Get.context!,
      builder: (context) => AlertDialog(
        constraints: Style.dialogFixedConstraints,
        title: const Text('播放地址'),
        content: Column(
          spacing: 20,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            textField(
              label: 'Video Url',
              initialValue: videoUrl,
              onChanged: (value) => videoUrl = value,
            ),
            textField(
              label: 'Audio Url',
              initialValue: audioUrl,
              onChanged: (value) => audioUrl = value,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Get.back();
              this.videoUrl = videoUrl;
              this.audioUrl = audioUrl;
              playerInit();
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  @pragma('vm:notify-debugger-on-exception')
  Future<void> onCast() async {
    if (_isControlledVerification) {
      SmartDialog.showToast('验证中不可投屏');
      return;
    }
    SmartDialog.showLoading();
    final res = await VideoHttp.tvPlayUrl(
      cid: cid.value,
      objectId: epId ?? aid,
      playurlType: epId != null ? 2 : 1,
      qn: currentVideoQa.value?.code,
    );
    SmartDialog.dismiss();
    if (res case Success(:final response)) {
      final first = response.durl?.firstOrNull;
      if (first == null || first.playUrls.isEmpty) {
        SmartDialog.showToast('不支持投屏');
        return;
      }
      final url = VideoUtils.getCdnUrl(first.playUrls);

      String? title;
      try {
        if (isUgc) {
          title = Get.find<UgcIntroController>(
            tag: heroTag,
          ).videoDetail.value.title;
        } else {
          title = Get.find<PgcIntroController>(
            tag: heroTag,
          ).videoDetail.value.title;
        }
      } catch (_) {}
      if (kDebugMode) {
        debugPrint('投屏信息已准备');
      }
      Get.toNamed(
        '/dlna',
        parameters: {
          'url': url,
          'title': ?title,
        },
      );
    } else {
      res.toast();
    }
  }
}
