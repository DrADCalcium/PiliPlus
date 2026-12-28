import 'dart:async'
    show Completer, StreamSubscription, TimeoutException, Timer, unawaited;
import 'dart:convert' show ascii, utf8;
import 'dart:io' show File, Platform;
import 'dart:math' show max, min;
import 'dart:ui' as ui;

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_shot/data.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/backend_feature_bounds.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/diagnostics_sanitizer.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dynamic_range_mode.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/ios_audio_lifecycle.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/ios_display.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/ios_surface.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_report.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/recovery_ledger.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/system_hdr.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/system_sdr.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/foreground_recovery.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/mpv_player.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/options.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/playback_route.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/performance.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/sdr_output.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/viewport.dart';
import 'package:PiliPlus/plugin/pl_player/models/dash_source.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/verification_matrix.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/windows_geometry.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/windows_output.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/double_tap_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/duration.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_system_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/selected_dash_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/fmp4.dart';
import 'package:PiliPlus/plugin/pl_player/output/ios_preroll.dart';
import 'package:PiliPlus/plugin/pl_player/output/ios_video_mount.dart';
import 'package:PiliPlus/plugin/pl_player/output/mpv_output_host.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_player.dart';
import 'package:PiliPlus/plugin/pl_player/utils/danmaku_options.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/android_helper.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/asset_utils.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/box_ext.dart';
import 'package:PiliPlus/utils/extension/native_geometry_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:archive/archive.dart' show getCrc32;
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart'
    show DeviceOrientation, HapticFeedback, KeyDownEvent, PlatformException;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:native_device_orientation/native_device_orientation.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi show Size, Rectangle;
import 'package:path/path.dart' as path;
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/window_manager.dart';

typedef PlayCallback = Future<void>? Function();
typedef PlayOwner = ({String tag, Type? type});
typedef IosPipRestoreConfirm =
    Future<bool> Function(SystemPlayerSession system, int requestId);
typedef IosPipEnterFromEdr = Future<bool> Function({required bool autoEnter});

class PlPlayerController
    with BlockConfigMixin, AudioNormalizationMixin
    implements PlayPauseController {
  Player? _videoPlayerController;
  VideoController? _videoController;

  static PlPlayerController? _instance;

  PlayerStatus playerStatus = .paused;

  final Rx<DataStatus> dataStatus = Rx(.none);

  Duration? seekToPos;
  bool hasToasted = false;
  final RxBool isSeeking = false.obs;

  final RxInt position = RxInt(0);
  final RxInt seekPosition = RxInt(0);
  int get progress =>
      isSeeking.value && hoverDx == null ? seekPosition.value : position.value;

  int get positionInMilliseconds =>
      currentPosition.inMilliseconds;

  final RxInt buffered = RxInt(0);

  final RxInt duration = RxInt(0);

  int durationInMilliseconds = 0;

  void updateDuration(Duration value) {
    duration.value = value.inSeconds;
    durationInMilliseconds = value.inMilliseconds;
  }

  int _playerCount = 0;

  late double lastPlaybackSpeed = 1.0;
  final RxDouble _playbackSpeed = Pref.playSpeedDefault.obs;
  late final RxDouble _longPressSpeed = Pref.longPressSpeedDefault.obs;

  final RxDouble volume = RxDouble(
    PlatformUtils.isDesktop ? Pref.desktopVolume : 1.0,
  );
  final setSystemBrightness = Pref.setSystemBrightness;

  final RxDouble brightness = (-1.0).obs;

  final RxBool showControls = false.obs;

  final RxBool showBrightnessStatus = false.obs;

  final RxBool longPressStatus = false.obs;

  final RxBool controlsLock = false.obs;

  final RxBool isFullScreen = false.obs;
  bool isLive = false;

  bool _isVertical = false;

  final iosRotation = 0.obs;
  VoidCallback? iosOpenSettings;
  Future<Map?> Function()? iosOverlayStats;
  IosPlaybackMetrics? _iosMetrics;
  bool get hasIosMetrics => _iosMetrics != null;

  Future<String?> iosPerformance() async {
    final metrics = _iosMetrics;
    if (metrics == null || isVerificationSession) return null;
    final session = _session;
    final backend = playbackBackend;
    final system = _system;
    final player = _videoPlayerController;
    Future<Map?> tryRead(Future<Map?> Function()? request) async {
      if (request == null) return null;
      try {
        return await request().timeout(const Duration(milliseconds: 750));
      } on Object {
        return null;
      }
    }

    final result = await Future.wait([
      tryRead(system?.performance ?? (player is IosMpvPlayer ? player.performance : null)),
      tryRead(iosOverlayStats),
    ]);
    if (_session != session || !identical(_iosMetrics, metrics) ||
        !identical(_system, system) || !identical(player, _videoPlayerController)) {
      return null;
    }
    return metrics.report(
      backend: backend,
      fallbacks: _reportContext?.fallbackReasons.length ?? 0,
      engine: result[0], overlay: result[1],
    );
  }

  bool Function()? iosDismissPanel;
  int? get iosPresentationEngine {
    if (!IosPlayerOptions.current.useOverlays || isVerificationSession) return null;
    if (_system case final system?) return system.id;
    final player = _videoPlayerController;
    return player is IosMpvPlayer ? player.handle : null;
  }

  IosViewport? get iosViewport {
    final video = _videoController;
    if (video is IosSdrOutput) return video.viewport;
    return _iosMount?.viewport ?? _system?.viewport;
  }

  Widget iosSurface(Widget child, {Alignment alignment = Alignment.center}) {
    final viewport = iosViewport;
    if (viewport == null) {
      return Transform.flip(
        flipX: flipX.value,
        flipY: flipY.value,
        child: child,
      );
    }
    viewport.configure(
      fit: videoFit.value.name,
      angle: iosRotation.value,
      flipX: flipX.value,
      flipY: flipY.value,
      shrink: enableShrinkVideoSize,
      alignment: alignment,
    );
    return child;
  }

  final Rx<VideoFitType> videoFit = Rx(.contain);

  late final RxBool continuePlayInBackground =
      Pref.continuePlayInBackground.obs;

  bool _autoPlay = false;

  // 记录历史记录
  int? _aid;
  String? _bvid;
  int? cid;
  int? _epid;
  int? _seasonId;
  int? _pgcType;
  VideoType _videoType = VideoType.ugc;
  int _heartDuration = 0;
  int? width;
  int? height;

  late final tryLook = !Accounts.get(AccountType.video).isLogin && Pref.p1080;

  late DataSource dataSource;

  Timer? _timer;

  Box setting = GStorage.setting;

  // final Durations durations;

  String get bvid => _bvid!;

  /// 视频播放速度
  double get playbackSpeed => _playbackSpeed.value;

  // 长按倍速
  double get longPressSpeed => _longPressSpeed.value;

  /// [videoPlayerController] instance of Player
  Player? get videoPlayerController => _videoPlayerController;

  /// [videoController] instance of Player
  VideoController? get videoController => _videoController;

  bool isMuted = false;

  /// 听视频
  late final RxBool onlyPlayAudio = false.obs;

  /// 镜像
  late final RxBool flipX = false.obs;

  late final RxBool flipY = false.obs;

  final RxBool isBuffering = true.obs;

  /// 全屏方向
  // ignore: unnecessary_getters_setters
  bool get isVertical => _isVertical;

  set isVertical(bool value) {
    _isVertical = value;
  }

  /// 弹幕开关
  late final RxBool enableShowDanmaku = Pref.enableShowDanmaku.obs;
  late final RxBool enableShowLiveDanmaku = Pref.enableShowLiveDanmaku.obs;
  RxBool get enableShowDanmakuAdaptive =>
      isLive ? enableShowLiveDanmaku : enableShowDanmaku;

  late final bool autoPiP = Pref.autoPiP;
  bool get isPipMode =>
      (Platform.isAndroid && AndroidHelper.isPipMode) ||
      (PlatformUtils.isDesktop && isDesktopPip);
  late bool isDesktopPip = false;
  late nativeapi.Rectangle _lastWindowBounds;
  static nativeapi.Rectangle? _lastPipBounds;

  nativeapi.Rectangle _adjustPipBounds(
    nativeapi.Rectangle lastRect,
    nativeapi.Size size,
    double aspectRatio,
  ) {
    final lastSize = lastRect.size;
    final lastOrientation = lastSize.orientation;
    final orientation = size.orientation;

    if (lastOrientation != orientation) {
      final double width, height;
      switch (orientation) {
        case .portrait:
          if (lastSize.width > size.height) {
            height = min(lastSize.width, _lastWindowBounds.size.height);
            width = height * aspectRatio;
          } else {
            height = size.height;
            width = size.width;
          }
        case .landscape:
          if (lastSize.height > size.width) {
            width = lastSize.height;
            height = width / aspectRatio;
          } else {
            height = size.height;
            width = size.width;
          }
      }

      return _lastPipBounds = nativeapi.Rectangle(
        x: lastRect.x,
        y: lastRect.y,
        width: width,
        height: height,
      );
    }
    return _lastPipBounds = nativeapi.Rectangle(
      x: lastRect.x,
      y: lastRect.y,
      width: lastSize.width,
      height: lastSize.width / aspectRatio,
    );
  }

  bool updatePipBounds(Window window) {
    if (isDesktopPip) {
      _lastPipBounds = window.bounds;
      return true;
    }
    return false;
  }

  late final showWindowTitleBar = Pref.showWindowTitleBar;
  late final RxBool isAlwaysOnTop = false.obs;
  void setAlwaysOnTop(bool value, {Window? window}) {
    window ??= WindowController.instance.window;
    if (window == null) return;

    isAlwaysOnTop.value = value;
    window.isAlwaysOnTop = value;
  }

  void exitDesktopPip() {
    final window = WindowController.instance.window;
    if (window == null) return;

    isDesktopPip = false;
    if (showWindowTitleBar) window.titleBarStyle = .normal;
    window
      ..minimumSize = DeviceUtils.desktopMinSize
      ..bounds = _lastWindowBounds
      ..aspectRatio = 0;
    setAlwaysOnTop(false, window: window);
  }

  void enterDesktopPip() {
    final window = WindowController.instance.window;
    if (window == null) return;

    if (isFullScreen.value) return;

    isDesktopPip = true;

    _lastWindowBounds = window.bounds;

    if (showWindowTitleBar) window.titleBarStyle = .hidden;

    const shortSide = 280.0;
    const minShortSide = 160.0;
    final nativeapi.Size size;
    final nativeapi.Size minimumSize;
    final state = _videoPlayerController?.state;
    int width = state?.width ?? 0;
    int height = state?.height ?? 0;
    if (width == 0) width = this.width ?? 16;
    if (height == 0) height = this.height ?? 9;
    final aspectRatio = width / height;
    if (height > width) {
      size = nativeapi.Size(width: shortSide, height: shortSide / aspectRatio);
      minimumSize = nativeapi.Size(
        width: minShortSide,
        height: minShortSide / aspectRatio,
      );
    } else {
      size = nativeapi.Size(width: shortSide * aspectRatio, height: shortSide);
      minimumSize = nativeapi.Size(
        width: minShortSide * aspectRatio,
        height: minShortSide,
      );
    }

    window.minimumSize = minimumSize;
    setAlwaysOnTop(true, window: window);
    if (_lastPipBounds != null) {
      window.bounds = _adjustPipBounds(_lastPipBounds!, size, aspectRatio);
    } else {
      window.contentSize = size;
    }
    window.aspectRatio = aspectRatio;
  }

  void toggleDesktopPip() {
    if (isDesktopPip) {
      exitDesktopPip();
    } else {
      enterDesktopPip();
    }
  }

  late bool _isAutoEnterPip = false;
  bool get isAutoEnterPip => _isAutoEnterPip;

  static bool get _isCurrVideoPage {
    final routing = Get.routing;
    if (routing.route is! GetPageRoute) {
      return false;
    }
    return _isVideoPage(routing.current);
  }

  static bool _isVideoPage(String routeName) {
    return routeName == '/videoV' || routeName == '/liveRoom';
  }

  bool get isCurrentVideoPage => _isCurrVideoPage;

  void enterPip({bool autoEnter = false}) {
    if (Platform.isIOS) {
      unawaited(_enterIosPip(autoEnter: autoEnter));
      return;
    }
    if (videoPlayerController case NativePlayer(:final state)) {
      PageUtils.enterPip(
        autoEnter: autoEnter,
        width: state.width == 0 ? width : state.width,
        height: state.height == 0 ? height : state.height,
        isLive: isLive,
        isPlaying: playerStatus.isPlaying,
      );
    }
  }

  void togglePip() {
    final system = _system;
    if (Platform.isIOS &&
        system != null &&
        (system.state.pipActive || system.state.pipRequested)) {
      unawaited(stopIosSystemPip(system));
      return;
    }
    enterPip();
  }

  void _disableAutoEnterPip() {
    if (Platform.isIOS) {
      _iosSystemAutoPipArmed = false;
      _iosEdrAutoPipArmed = false;
      if (_isAutoEnterPip) IOSPipHelper.disableAutoEnter();
    } else if (_isAutoEnterPip) {
      PiliAndroidHelper.disableAutoEnterPip();
    }
  }

  Future<void> _enterIosPip({required bool autoEnter}) async {
    if (!Platform.isIOS || _playerCount == 0) return;
    if (_isIosEdrPrerolling) return;
    if (isVerificationSession || isLocalVerification) {
      if (!autoEnter && visible) {
        SmartDialog.showToast('验证播放不支持画中画');
      }
      return;
    }
    final backend = playbackBackend;
    if (backend == PlaybackBackend.avPlayerFormal) {
      final system = _system;
      if (system == null || system.released) return;
      if (autoEnter) {
        if (_isCurrVideoPage) _iosSystemAutoPipArmed = true;
        return;
      }
      if (!IOSPipHelper.isAvailable) {
        if (visible) SmartDialog.showToast('此设备不支持画中画');
        return;
      }
      await startIosSystemPip(system);
      return;
    }
    if (backend == PlaybackBackend.iosMpvEdr) {
      // 无纹理 EDR 不能读取旧纹理画中画，只能切到已验证的系统兼容输出。
      if (autoEnter) {
        if (_isCurrVideoPage) _iosEdrAutoPipArmed = true;
        return;
      }
      await _requestIosEdrPip(autoEnter: false);
      return;
    }
    if (backend == PlaybackBackend.texture ||
        backend == PlaybackBackend.iosMpvSdr) {
      if (videoPlayerController case final NativePlayer player) {
        final state = player.state;
        final source = player is IosMpvPlayer
            ? player.handle
            : videoController?.id.value;
        if (source case final textureId?) {
          IOSPipHelper.enter(
            textureId,
            width: state.width == 0 ? width : state.width,
            height: state.height == 0 ? height : state.height,
            autoEnter: autoEnter,
            state: _iosPipState(state),
          );
        }
      }
    }
  }

  Future<bool> _requestIosEdrPip({required bool autoEnter}) async {
    if (!Platform.isIOS || playbackBackend != PlaybackBackend.iosMpvEdr) {
      return false;
    }
    final handler = _iosPipEnterFromEdrHandler;
    if (handler == null) {
      if (!autoEnter && visible) {
        SmartDialog.showToast('当前画质没有已验证的画中画兼容路径，已保持主画面播放');
      }
      return false;
    }
    try {
      return await handler(autoEnter: autoEnter);
    } on Object {
      if (!autoEnter && visible) {
        SmartDialog.showToast('切换画中画兼容输出失败，已保持主画面播放');
      }
      return false;
    }
  }

  Future<bool> startIosSystemPip(
    SystemPlayerSession system, {
    bool autoEnter = false,
  }) async {
    if (!Platform.isIOS || _playerCount == 0) return false;
    if (!identical(system, _system) || system.released) return false;
    if (isVerificationSession || isLocalVerification) {
      if (!autoEnter && visible) {
        SmartDialog.showToast('验证播放不支持画中画');
      }
      return false;
    }
    if (playbackBackend != PlaybackBackend.avPlayerFormal) return false;
    if (system.state.pipActive || system.state.pipRequested) return true;
    if (!IOSPipHelper.isAvailable) {
      if (!autoEnter && visible) SmartDialog.showToast('此设备不支持画中画');
      return false;
    }
    // 纹理画中画与系统画中画互斥；切换后端时先释放旧纹理会话。
    IOSPipHelper.dispose();
    final accepted = await system.startPip();
    if (!identical(system, _system) || system.released) return false;
    if (!accepted) {
      if (!autoEnter &&
          visible &&
          system.state.lastPipErrorMessage == null) {
        SmartDialog.showToast('画中画暂不可用');
      }
      return false;
    }
    return true;
  }

  Future<void> stopIosSystemPip(SystemPlayerSession system) async {
    if (!Platform.isIOS) return;
    if (!identical(system, _system) || system.released) return;
    await system.stopPip();
  }

  void setIosPipHandlers({
    required Object owner,
    IosPipRestoreConfirm? restore,
    IosPipEnterFromEdr? enterFromEdr,
  }) {
    _iosPipHandlerOwner = owner;
    _iosPipRestoreHandler = restore;
    _iosPipEnterFromEdrHandler = enterFromEdr;
  }

  void clearIosPipHandlers(Object owner) {
    if (!identical(_iosPipHandlerOwner, owner)) return;
    _iosPipHandlerOwner = null;
    _iosPipRestoreHandler = null;
    _iosPipEnterFromEdrHandler = null;
  }

  Map<String, Object> _iosPipState(PlayerState state, [Duration? position]) {
    return {
      'isPlaying': playerStatus.isPlaying,
      'isBuffering': isBuffering.value,
      'isLive': isLive,
      'position': (position ?? state.position).inMilliseconds,
      'duration': durationInMilliseconds,
      'speed': state.rate,
    };
  }

  void _updateIOSPip([Duration? position]) {
    if (_isIosEdrPrerolling) return;
    if (Platform.isIOS && IOSPipHelper.needsUpdate) {
      if (_videoPlayerController case final player?) {
        IOSPipHelper.update(_iosPipState(player.state, position));
      }
    }
  }

  bool _iosSystemAutoPipArmed = false;
  bool _iosEdrAutoPipArmed = false;
  bool _iosAutoPipTriggered = false;
  bool _iosAutoPipAttempting = false;
  bool _observedIosSystemPipActive = false;
  bool _lastIosSystemPlaying = false;
  bool _iosAudioInterrupted = false;
  int? _iosBackgroundPauseSession;
  int? _iosManualPauseSession;
  int? _iosInterruptSession;
  int _iosIntentRevision = 0;
  int? _iosPrerollSession;
  bool _iosPrerollPausedByUser = false;
  bool _iosPlayIntentDeferred = false;
  PlayOwner? _iosPrerollOwner;
  int _iosAutoPipRequestSeq = 0;
  int? _iosActiveAutoPipRequest;
  AppLifecycleState? _lastIosLifecycleState;
  IosAudioLifecycleMonitor? _iosAudioMonitor;
  final List<StreamSubscription<dynamic>> _iosAudioSubscriptions = [];
  IosPipRestoreConfirm? _iosPipRestoreHandler;
  IosPipEnterFromEdr? _iosPipEnterFromEdrHandler;
  Object? _iosPipHandlerOwner;

  /// 当前仍有效的自动进入画中画请求编号；页面用它排除已回前台或被取代的旧回调。
  int? get iosAutoPipRequestId => _iosActiveAutoPipRequest;
  bool isIosAutoPipRequestCurrent(int? requestId) =>
      requestId != null && _iosActiveAutoPipRequest == requestId;

  /// 系统或纹理画中画已显示/即将显示；后台暂停逻辑据此保留播放。
  bool get isIosPipActive =>
      Platform.isIOS &&
      (IOSPipHelper.isActive || _system?.state.pipActive == true);

  bool get isIosPipHolding =>
      Platform.isIOS &&
      (_iosAutoPipAttempting ||
          _iosActiveAutoPipRequest != null ||
          IOSPipHelper.isActive ||
          _system?.state.pipActive == true ||
          _system?.state.pipRequested == true);

  /// 统一作废一次自动进入画中画请求。传入 [requestId] 时只清理仍是当前
  /// 请求的凭据，避免旧异步回调清掉新请求；不触碰已激活的画中画状态。
  void _clearIosAutoPipAttempt({int? requestId}) {
    if (requestId != null && _iosActiveAutoPipRequest != requestId) return;
    _iosActiveAutoPipRequest = null;
    _iosAutoPipAttempting = false;
  }

  bool get isIosSystemPipActive =>
      Platform.isIOS && _system?.state.pipActive == true;

  bool get _isIosEdrPrerolling =>
      _iosPrerollSession == _session && _playerCount > 0;

  bool get _iosPrerollPageActive =>
      visible && _isCurrVideoPage && _iosPrerollOwner == _playOwner;

  void _resetIosPrerollTracking() {
    _iosPrerollSession = null;
    _iosPrerollOwner = null;
    _iosPrerollPausedByUser = false;
    _iosPlayIntentDeferred = false;
  }

  // Until the verified frame is restored, _autoPlay holds the latest user
  // intent. A temporary audio interruption must not replace that intent.
  Future<void> _applyDeferredIosPlayIntent() async {
    if (!_iosPlayIntentDeferred || _processing || _iosAudioInterrupted) return;
    if (!_autoPlay ||
        !hasEngine ||
        _playerCount == 0 ||
        _iosPrerollOwner != _playOwner ||
        !_isCurrVideoPage) {
      _resetIosPrerollTracking();
      return;
    }
    if (!visible) return;
    _resetIosPrerollTracking();
    await (playIfExists() ?? play());
  }

  void startIosAudioMonitor() {
    if (!Platform.isIOS || _iosAudioMonitor != null) return;
    final monitor = _iosAudioMonitor = IosAudioLifecycleMonitor();
    _iosAudioSubscriptions.add(
      monitor.interruptions.listen(
        _onIosAudioInterruption,
        onError: (Object _) {},
      ),
    );
    _iosAudioSubscriptions.add(
      monitor.routeChanges.listen(_onIosAudioRouteChange, onError: (Object _) {}),
    );
    unawaited(monitor.start());
  }

  void _onIosAudioInterruption(IosAudioInterruptionEvent event) {
    if (event.begin) {
      _iosReturn?.invalidate();
      _iosAudioInterrupted = true;
      _clearIosAutoPipAttempt();
      if (event.type != IosAudioInterruptionType.duck) {
        // 新中断开始后，旧的后台暂停与中断恢复凭据都不再作数。
        _iosBackgroundPauseSession = null;
        _iosInterruptSession = null;
      }
      return;
    }
    _iosAudioInterrupted = false;
    if (event.type != IosAudioInterruptionType.duck) {
      ++_iosIntentRevision;
      if (!event.shouldResume &&
          (_isIosEdrPrerolling || _iosPlayIntentDeferred)) {
        _autoPlay = false;
        _iosPlayIntentDeferred = false;
        _iosBackgroundPauseSession = null;
      }
    }
    if (!event.shouldResume) {
      _iosInterruptSession = null;
      if (event.type != IosAudioInterruptionType.duck) {
        _iosReturn?.wantsPlay = false;
        _iosManualPauseSession = _session;
      }
    }
    unawaited(_handleIosInterruptionEnded(event.shouldResume));
    if (!event.shouldResume && event.type == IosAudioInterruptionType.duck) {
      unawaited(_applyDeferredIosPlayIntent());
    }
  }

  void _onIosAudioRouteChange(IosAudioRouteChangeEvent event) {
    if (event.noisy) {
      _iosManualPauseSession = _session;
      _iosReturn?.wantsPlay = false;
      _iosBackgroundPauseSession = null;
      _iosInterruptSession = null;
      return;
    }
    if (enginePlaying || playerStatus.isPlaying) {
      unawaited(audioSessionHandler?.setActive(true) ?? Future.value());
    }
  }

  Future<void> _handleIosInterruptionEnded(bool shouldResume) async {
    if (iosDisplay case final monitor?) {
      unawaited(monitor.refresh(force: true).then<void>((_) {}));
    }
    if (_playerCount == 0 || !hasEngine) return;
    if (_iosReturn case final pending? when pending.backgrounded || pending.failed) {
      _iosInterruptSession = null;
      if (visible) return _recoverIosReturn(pending);
      return;
    }
    if (enginePlaying || playerStatus.isPlaying) {
      unawaited(audioSessionHandler?.setActive(true) ?? Future.value());
      return;
    }
    if (!shouldResume) return;
    if (_iosPlayIntentDeferred) return _applyDeferredIosPlayIntent();
    // 现有 AudioSessionHandler 会调用同一保护入口；先调用或后调用都只会恢复一次。
    if (videoPlayerServiceHandler?.onPlay == null) {
      resumeAfterInterruption();
    }
  }

  Future<void>? resumeAfterInterruption() {
    if (!Platform.isIOS) return play();
    if (_iosAudioInterrupted || _isIosEdrPrerolling) return null;
    final token = _iosInterruptSession;
    if (token == null || token != _session) {
      _iosInterruptSession = null;
      return null;
    }
    _iosInterruptSession = null;
    if (_playerCount == 0 || !hasEngine || _processing) return null;
    if (!_isCurrVideoPage) return null;
    if (!visible && !isIosPipHolding && !continuePlayInBackground.value) {
      // 通话结束时仍在后台：先记录恢复意图，等回到前台且会话未变再播放。
      _iosBackgroundPauseSession = _session;
      return null;
    }
    if (enginePlaying || playerStatus.isPlaying) {
      unawaited(audioSessionHandler?.setActive(true) ?? Future.value());
      return null;
    }
    unawaited(audioSessionHandler?.setActive(true) ?? Future.value());
    return play();
  }

  bool Function(Duration position, bool play)? _iosReopen;
  IosForegroundRecovery? _iosReturn;
  // A display refresh must not cancel an in-flight open or its stable ticket.
  bool get isRecoveringIosForeground =>
      _iosReturn?.checkingPlayback == true || (_processing && _iosReopen != null);

  void _discardIosReturn() {
    _iosReturn?.invalidate();
    _iosReturn = null;
  }

  // An explicit command takes precedence over the captured play intent. A
  // latched failure still needs a fresh item even if the user now wants pause.
  void _updateIosReturnIntent({bool? play, Duration? seek}) {
    final pending = _iosReturn;
    if (pending == null) return;
    if (play != null) pending.wantsPlay = play;
    if (seek != null) pending.position = seek;
    if (!visible) return;
    if (!pending.failed) {
      _discardIosReturn();
    } else {
      unawaited(_recoverIosReturn(pending));
    }
  }

  void _rememberIosReturn(AppLifecycleState state) {
    if (_iosReopen == null || _processing || _playerCount == 0 ||
        (_system == null && _iosMount == null) || !_isCurrVideoPage ||
        isVerificationSession || _isIosEdrPrerolling || _iosPlayIntentDeferred ||
        _completionReported || playerStatus.isCompleted || isLive ||
        onlyPlayAudio.value || isIosPipActive) {
      return;
    }
    // Inactive may arrive before the system pauses AVPlayer. Only arm the
    // watchdog once we actually leave the foreground, not for Control Center.
    (_iosReturn ??= IosForegroundRecovery(
      session: _session,
      position: currentPosition,
      wantsPlay: _iosManualPauseSession != _session &&
          (_wantsPlaybackContinue ||
              _iosInterruptSession == _session ||
              _iosBackgroundPauseSession == _session),
    )).leave(hidden: state != AppLifecycleState.inactive);
  }

  bool _deferIosReturnFailure() {
    final pending = _iosReturn;
    if (pending == null || pending.session != _session ||
        _processing || isIosPipActive || !_isCurrVideoPage) {
      return false;
    }
    pending
      ..remember(currentPosition)
      ..fail();
    return true;
  }

  Future<void> _recoverIosReturn(IosForegroundRecovery pending) async {
    final reopen = _iosReopen;
    final owner = _playOwner;
    final system = _system;
    final mount = _iosMount;
    final player = _videoPlayerController;
    bool current() => identical(_iosReturn, pending) &&
        pending.session == _session && _playerCount > 0 &&
        owner == _playOwner && _isCurrVideoPage && visible &&
        !_processing && !_completionReported && !isIosPipHolding &&
        !_iosAudioInterrupted && _iosInterruptSession == null;
    if (reopen == null || !current()) return;
    // The pause command was queued before this health read. A delayed
    // acknowledgement must not re-pause or restore the item a second time.
    ++_iosIntentRevision;
    _iosBackgroundPauseSession = null;
    final action = await pending.resume(
      current: current,
      read: () async {
        if (system != null) return system.playbackHealth();
        return (
          position: currentPosition,
          playing: player?.state.playing == true,
          waiting: player?.state.buffering == true,
          ready: mount?.presented == true,
          failed: player == null || mount == null,
        );
      },
      activate: () => audioSessionHandler?.setActive(true) ?? Future.value(true),
      play: () async {
        if (system != null) {
          await system.play();
        } else {
          await player?.play();
        }
      },
    );
    if (action == .cancelled || !current()) return;
    if (action == .healthy && !pending.failed) {
      if (pending.wantsPlay && enginePlaying && !playerStatus.isPlaying) {
        // A fast pause + play may be coalesced into one native KVO update.
        playerStatus = .playing;
        _stopWakeLockTimer();
        _updatePlaybackState();
      }
      if (system != null && dataSource is NetworkSource && pending.backgrounded) {
        final late = await pending.waitForPendingRequests();
        if (late == .cancelled || !current()) return;
      }
    }
    _discardIosReturn();
    if (action == .reopen || pending.failed) {
      reopen(pending.position, pending.wantsPlay);
    }
  }

  void onIosAppLifecycle(AppLifecycleState state) {
    if (!Platform.isIOS) return;
    if (_lastIosLifecycleState == state) return;
    _lastIosLifecycleState = state;
    visible = state == AppLifecycleState.resumed;
    if (!visible) _rememberIosReturn(state);
    switch (state) {
      case AppLifecycleState.resumed:
        _clearIosAutoPipAttempt();
        _iosAutoPipTriggered = false;
        unawaited(_handleIosResumed());
      case AppLifecycleState.hidden:
        _tryStartIosAutoPip();
      case AppLifecycleState.paused:
        _tryStartIosAutoPip();
        if (!isIosPipHolding) {
          unawaited(_pauseForIosBackgroundIfNeeded());
        }
      case AppLifecycleState.detached:
        if (!isIosPipHolding) {
          unawaited(_pauseForIosBackgroundIfNeeded());
        }
      case AppLifecycleState.inactive:
        break;
    }
  }

  Future<void> _handleIosResumed() async {
    if (!Platform.isIOS) return;
    if (iosDisplay case final monitor?) {
      unawaited(monitor.refresh(force: true).then<void>((_) {}));
    }
    if (_playerCount == 0 || !hasEngine) return;
    if (isIosPipHolding) {
      if (isIosPipActive) {
        _discardIosReturn();
      } else {
        _iosReturn?.waitForPip();
      }
      if (enginePlaying || playerStatus.isPlaying) {
        unawaited(audioSessionHandler?.setActive(true) ?? Future.value());
      }
      return;
    }
    if (_iosReturn case final pending?) {
      if (pending.backgrounded || pending.failed) {
        return _recoverIosReturn(pending);
      }
      _discardIosReturn();
    }
    if (enginePlaying || playerStatus.isPlaying) {
      if (!_iosAudioInterrupted) {
        _iosBackgroundPauseSession = null;
        _iosInterruptSession = null;
      }
      unawaited(audioSessionHandler?.setActive(true) ?? Future.value());
      return;
    }
    if (_iosPlayIntentDeferred) return _applyDeferredIosPlayIntent();
    if (_iosAudioInterrupted || _iosInterruptSession != null) return;
    final token = _iosBackgroundPauseSession;
    _iosBackgroundPauseSession = null;
    if (token == null || token != _session) return;
    if (!visible || !_isCurrVideoPage || _processing) return;
    unawaited(audioSessionHandler?.setActive(true) ?? Future.value());
    await play();
  }

  Future<void> _pauseForIosBackgroundIfNeeded() async {
    if (!Platform.isIOS || _playerCount == 0 || _completionReported) return;
    if (continuePlayInBackground.value || isIosPipHolding) return;
    if (!enginePlaying && !playerStatus.isPlaying) return;
    if (_iosInterruptSession != null ||
        _iosManualPauseSession == _session ||
        _iosBackgroundPauseSession == _session) {
      return;
    }
    final session = _session;
    final revision = ++_iosIntentRevision;
    // Remember intent before the command, independently of KVO delivery.
    if (_isCurrVideoPage && !_iosAudioInterrupted) {
      _iosBackgroundPauseSession = session;
    }
    try {
      if (_system case final system?) {
        await system.pause();
      } else {
        await _videoPlayerController?.pause();
      }
    } on Object {
      if (session == _session && revision == _iosIntentRevision) {
        _deferIosReturnFailure();
      }
      return;
    }
    if (session != _session || _playerCount == 0) return;
    if (revision != _iosIntentRevision) return;
    playerStatus = .paused;
    if (_iosAudioInterrupted || _iosInterruptSession != null) return;
    final shouldRestore =
        visible || isIosPipHolding || continuePlayInBackground.value;
    if (shouldRestore) {
      if (!_isCurrVideoPage || _processing || _iosReturn?.failed == true) return;
      unawaited(audioSessionHandler?.setActive(true) ?? Future.value());
      await play();
      return;
    }
    if (!_isCurrVideoPage) return;
    audioSessionHandler?.setActive(false);
  }

  void _tryStartIosAutoPip() {
    if (!Platform.isIOS || _playerCount == 0 || !hasEngine) return;
    if (_isIosEdrPrerolling) return;
    if (!_isAutoEnterPip ||
        _iosAutoPipTriggered ||
        _iosAutoPipAttempting) {
      return;
    }
    if (_iosAudioInterrupted) return;
    if (isVerificationSession || isLocalVerification) return;
    if (isIosPipHolding || !_isCurrVideoPage) return;
    if (!enginePlaying && !playerStatus.isPlaying) return;
    final backend = playbackBackend;
    if (backend == PlaybackBackend.avPlayerFormal) {
      final system = _system;
      if (system == null || system.released || !_iosSystemAutoPipArmed) {
        return;
      }
      _iosSystemAutoPipArmed = false;
      _iosAutoPipTriggered = true;
      _iosAutoPipAttempting = true;
      final requestId = ++_iosAutoPipRequestSeq;
      _iosActiveAutoPipRequest = requestId;
      unawaited(() async {
        final accepted = await startIosSystemPip(system, autoEnter: true);
        if (_iosActiveAutoPipRequest != requestId) return;
        if (!identical(system, _system) || system.released) {
          _clearIosAutoPipAttempt(requestId: requestId);
          return;
        }
        final holding =
            system.state.pipActive || system.state.pipRequested;
        _clearIosAutoPipAttempt(requestId: requestId);
        if (!accepted || !holding) {
          if (!visible &&
              !isIosPipHolding &&
              !continuePlayInBackground.value) {
            await _pauseForIosBackgroundIfNeeded();
          }
        }
      }());
      return;
    }
    if (backend == PlaybackBackend.iosMpvEdr) {
      if (!_iosEdrAutoPipArmed) return;
      _iosEdrAutoPipArmed = false;
      _iosAutoPipTriggered = true;
      _iosAutoPipAttempting = true;
      final handler = _iosPipEnterFromEdrHandler;
      final requestId = ++_iosAutoPipRequestSeq;
      _iosActiveAutoPipRequest = requestId;
      if (handler == null) {
        _clearIosAutoPipAttempt(requestId: requestId);
        return;
      }
      unawaited(() async {
        var started = false;
        try {
          started = await handler(autoEnter: true);
        } on Object {
          started = false;
        }
        if (_iosActiveAutoPipRequest != requestId) return;
        _clearIosAutoPipAttempt(requestId: requestId);
        if (!started &&
            !visible &&
            !isIosPipHolding &&
            !continuePlayInBackground.value) {
          await _pauseForIosBackgroundIfNeeded();
        }
      }());
    }
  }

  // 弹幕相关配置
  late final enableTapDm = PlatformUtils.isMobile && Pref.enableTapDm;
  late RuleFilter filters = Pref.danmakuFilterRule;
  // 关联弹幕控制器
  DanmakuController<DanmakuExtra>? danmakuController;
  bool showDanmaku = true;
  Set<int> dmState = <int>{};
  late final mergeDanmaku = Pref.mergeDanmaku;
  late final String midHash = getCrc32(
    ascii.encode(Accounts.main.mid.toString()),
    0,
  ).toRadixString(16);
  late final RxDouble danmakuOpacity = Pref.danmakuOpacity.obs;

  late List<double> speedList = Pref.speedList;
  late bool enableAutoLongPressSpeed = Pref.enableAutoLongPressSpeed;
  late final showControlDuration = Pref.enableLongShowControl
      ? const Duration(seconds: 30)
      : const Duration(seconds: 3);
  // 字幕
  late double subtitleFontScale = Pref.subtitleFontScale;
  late double subtitleFontScaleFS = Pref.subtitleFontScaleFS;
  late int subtitlePaddingH = Pref.subtitlePaddingH;
  int? tmpSubtitlePaddingB;
  late int subtitlePaddingB = Pref.subtitlePaddingB;
  late double subtitleBgOpacity = Pref.subtitleBgOpacity;
  final bool showVipDanmaku = Pref.showVipDanmaku; // loop unswitching
  late double subtitleStrokeWidth = Pref.subtitleStrokeWidth;
  late int subtitleFontWeight = Pref.subtitleFontWeight;

  // settings
  late final showFSActionItem = Pref.showFSActionItem;
  late final enableShrinkVideoSize = Pref.enableShrinkVideoSize;
  late final darkVideoPage = Pref.darkVideoPage;
  late final enableSlideVolumeBrightness = Pref.enableSlideVolumeBrightness;
  late final enableSlideFS = Pref.enableSlideFS;
  late final enableScrollVolume = Pref.enableScrollVolume;
  late final enableDragSubtitle = Pref.enableDragSubtitle;
  late final fastForBackwardInSeconds = Pref.fastForBackwardDuration;
  late final fastForBackwardDuration = Duration(
    seconds: fastForBackwardInSeconds,
  );

  late final horizontalSeasonPanel = Pref.horizontalSeasonPanel;
  late final preInitPlayer = Pref.preInitPlayer;
  late final showRelatedVideo = Pref.showRelatedVideo;
  late final showVideoReply = Pref.showVideoReply;
  late final showBangumiReply = Pref.showBangumiReply;
  late final reverseFromFirst = Pref.reverseFromFirst;
  late final horizontalPreview = Pref.horizontalPreview;
  late final showDmChart = Pref.showDmChart;
  late final showViewPoints = Pref.showViewPoints;
  late final showFsScreenshotBtn = Pref.showFsScreenshotBtn;
  late final showFsLockBtn = Pref.showFsLockBtn;
  late final keyboardControl = Pref.keyboardControl;
  late final uiScale = Pref.uiScale;

  late final bool autoEnterFullScreen = Pref.autoEnterFullScreen;
  late final bool autoExitFullscreen = Pref.autoExitFullscreen;
  late final bool autoPlayEnable = Pref.autoPlayEnable;
  late final bool enableVerticalExpand = Pref.enableVerticalExpand;
  late final bool pipNoDanmaku = Pref.pipNoDanmaku;

  late final bool tempPlayerConf = Pref.tempPlayerConf;

  late int? cacheVideoQa = PlatformUtils.isMobile || Platform.isLinux
      ? null
      : Pref.defaultVideoQa;
  late int cacheAudioQa = Pref.defaultAudioQa;
  bool enableHeart = true;
  late final String? hwdec = Pref.enableHA ? Pref.hardwareDecoding : null;

  late final progressType = Pref.btmProgressBehavior;
  late final enableQuickDouble = Pref.enableQuickDouble;
  late final fullScreenGestureReverse = Pref.fullScreenGestureReverse;

  late final isRelative = Pref.useRelativeSlide;
  late final offset = isRelative
      ? Pref.sliderDuration / 100
      : Pref.sliderDuration * 1000;

  num get sliderScale => isRelative ? durationInMilliseconds * offset : offset;

  // 播放顺序相关
  late PlayRepeat playRepeat = Pref.playRepeat;

  TextStyle get subTitleStyle => TextStyle(
    height: 1.5,
    fontSize:
        16 * (isFullScreen.value ? subtitleFontScaleFS : subtitleFontScale),
    letterSpacing: 0.1,
    wordSpacing: 0.1,
    color: Colors.white,
    fontWeight: FontWeight.values[subtitleFontWeight],
    backgroundColor: subtitleBgOpacity == 0
        ? null
        : Colors.black.withValues(alpha: subtitleBgOpacity),
  );

  late final Rx<SubtitleViewConfiguration> subtitleConfig = getSubConfig.obs;

  SubtitleViewConfiguration get getSubConfig {
    final subTitleStyle = this.subTitleStyle;
    return SubtitleViewConfiguration(
      style: subTitleStyle,
      strokeStyle: subtitleBgOpacity == 0
          ? subTitleStyle.copyWith(
              color: null,
              background: null,
              backgroundColor: null,
              foreground: Paint()
                ..color = Colors.black
                ..style = PaintingStyle.stroke
                ..strokeWidth = subtitleStrokeWidth,
            )
          : null,
      padding: EdgeInsets.only(
        left: subtitlePaddingH.toDouble(),
        right: subtitlePaddingH.toDouble(),
        bottom: subtitlePaddingB.toDouble(),
      ),
      textScaleFactor: 1,
    );
  }

  void updateSubtitleStyle() {
    subtitleConfig.value = getSubConfig;
  }

  Duration _subtitleDelay = Duration.zero;
  Duration get subtitleDelay => _subtitleDelay;

  /// 同时保存无纹理路径使用的偏移，并同步到 mpv 纹理路径的 sub-delay。
  void setSubtitleDelay(Duration delay) {
    if (_subtitleDelay == delay) return;
    _subtitleDelay = delay;
    applySubtitleDelay();
  }

  /// 在重建播放器或重新设置字幕轨道后重新应用当前偏移。
  void applySubtitleDelay() {
    final player = _videoPlayerController;
    if (player == null) return;
    final seconds = _subtitleDelay.inMilliseconds / 1000;
    try {
      player.setProperty('sub-delay', seconds.toStringAsFixed(3));
    } on Object {
      // 播放器可能已在切换后端时释放；新会话会重新应用偏移。
    }
  }

  void onUpdatePadding(EdgeInsets padding) {
    tmpSubtitlePaddingB = null;
    subtitlePaddingB = padding.bottom.round().clamp(0, 200);
    updateSubtitleStyle();
    putSubtitleSettings();
  }

  static PlPlayerController? get instance => _instance;

  static bool instanceExists() {
    return _instance != null;
  }

  static void setPlayCallBack(
    PlayCallback? playCallBack, {
    PlayOwner? playOwner,
  }) {
    _playCallBack = playCallBack;
    _playOwner = playOwner;
  }

  static PlayOwner? _playOwner;
  static PlayOwner? get playOwner => _playOwner;
  static PlayCallback? _playCallBack;

  static Future<void>? playIfExists() {
    return _playCallBack?.call();
  }

  // try to get PlayerStatus
  static PlayerStatus? getPlayerStatusIfExists() {
    return _instance?.playerStatus;
  }

  static Future<void>? pauseIfExists({
    bool notify = true,
    bool isInterrupt = false,
  }) {
    final instance = _instance;
    if (instance == null) return null;
    if (instance._isIosEdrPrerolling ||
        instance._iosPlayIntentDeferred ||
        instance.playerStatus.isPlaying) {
      return instance.pause(notify: notify, isInterrupt: isInterrupt);
    }
    return null;
  }

  static Future<void>? seekToIfExists(Duration position) {
    return _instance?.seekTo(position);
  }

  static double? getVolumeIfExists() {
    return _instance?.volume.value;
  }

  static Future<void>? setVolumeIfExists(
    double volumeNew, {
    bool showIndicator = true,
  }) {
    return _instance?.setVolume(volumeNew, showIndicator: showIndicator);
  }

  Box video = GStorage.video;

  bool visible = true;

  DeviceOrientation? _orientation;
  late final checkIsAutoRotate = Platform.isAndroid && mode != .gravity;
  StreamSubscription<OrientationParams>? _orientationListener;

  void _stopOrientationListener() {
    _orientationListener?.cancel();
    _orientationListener = null;
  }

  void _onOrientationChanged(OrientationParams param) {
    _orientation = param.orientation;
    if (Platform.isIOS && !visible) return;
    if (controlsLock.value) return;
    final orientation = param.orientation;
    final isFullScreen = this.isFullScreen.value;
    if (checkIsAutoRotate &&
        param.isAutoRotate != true &&
        (!isFullScreen ||
            _isVertical ||
            orientation == .portraitUp ||
            orientation == .portraitDown)) {
      return;
    }
    switch (orientation) {
      case .portraitUp:
        if (!horizontalScreen && !_isVertical && isFullScreen) {
          if (!isManualFS) {
            triggerFullScreen(status: false, orientation: orientation);
          }
        } else {
          portraitUpMode();
        }
      case .portraitDown:
        if (!horizontalScreen) return;
        portraitDownMode();
      case .landscapeLeft:
        if (!horizontalScreen && !isFullScreen) {
          triggerFullScreen(orientation: orientation, isManualFS: false);
        } else {
          landscapeLeftMode();
        }
      case .landscapeRight:
        if (!horizontalScreen && !isFullScreen) {
          triggerFullScreen(orientation: orientation, isManualFS: false);
        } else {
          landscapeRightMode();
        }
    }
  }

  final iosDisplay = Platform.isIOS ? IosDisplayMonitor() : null;

  /// 生产默认注入空验证矩阵；只有调用方显式提供真机验证记录时才可放行
  /// 系统原生路线。绝不在运行时虚构设备或系统版本记录。
  VerificationMatrix verificationMatrix = VerificationMatrix.empty;

  String? _iosDeviceModel;
  Future<String?>? _iosDeviceModelFuture;
  String? get iosDeviceModel => _iosDeviceModel;

  /// 使用 `iosInfo.utsname.machine` 作为精确验证的设备型号，不含唯一标识。
  /// 读取失败保持 null，能力匹配退化为未知。
  Future<String?> resolveIosDeviceModel() {
    if (!Platform.isIOS) return Future<String?>.value();
    return _iosDeviceModelFuture ??= _loadIosDeviceModel();
  }

  Future<String?> _loadIosDeviceModel() async {
    try {
      _iosDeviceModel = await IosDisplayInfo.deviceModel();
    } on Object {
      _iosDeviceModel = null;
    }
    return _iosDeviceModel;
  }

  /// 当前 iOS 能力快照。固定按在线 DASH fMP4 封装查询 mpv 能力；系统
  /// AVPlayer 路线在 [PlaybackPolicy] 内部固定按 HLS fMP4 单独匹配。
  PlaybackCapabilities iosCapabilities({
    VerificationContainer container = VerificationContainer.dashFmp4,
  }) {
    final info = iosDisplay?.value ?? IosDisplayInfo.fromEvent(null);
    return info.capabilities(
      verification: verificationMatrix,
      device: _iosDeviceModel,
      container: container,
    );
  }

  PlPlayerController._() {
    iosDisplay?.start();
    startIosAudioMonitor();
    if (PlatformUtils.isMobile && !DeviceUtils.isChromeOS) {
      _orientationListener = NativeDeviceOrientationPlatform.instance
          .onOrientationChanged(
            checkIsAutoRotate: checkIsAutoRotate,
            angleDegrees: Platform.isAndroid ? Pref.angleDegrees : null,
          )
          .listen(_onOrientationChanged);
    }

    if (!Accounts.heartbeat.isLogin || Pref.historyPause) {
      enableHeart = false;
    }

    if (Platform.isAndroid && autoPiP) {
      if (DeviceUtils.sdkInt < 31) {
        final func = Runnable.implement($Runnable(run: _onUserLeaveHint));
        AndroidHelper$ToDart.onUserLeaveHint = func;
        func.release();
      } else {
        _isAutoEnterPip = true;
      }
    } else if (Platform.isIOS && autoPiP && IOSPipHelper.isAvailable) {
      _isAutoEnterPip = true;
    }
  }

  void _onUserLeaveHint() {
    if (playerStatus.isPlaying && _isCurrVideoPage) {
      enterPip();
    }
  }

  // 获取实例 传参
  static PlPlayerController getInstance({bool isLive = false}) {
    // 如果实例尚未创建，则创建一个新实例
    return (_instance ??= PlPlayerController._())
      ..isLive = isLive
      .._playerCount += 1;
  }

  bool _processing = false;
  bool get processing => _processing;

  // offline
  bool get isFileSource => dataSource is FileSource;

  int _session = 0;
  // A closing controller and its replacement share the same native audio
  // session. Never create the replacement until the previous close finishes.
  static Future<void> _pendingOpen = Future.value();
  Object? _openingOwner;

  void cancelOpening(Object owner) {
    // Also close an already-open system session owned by the page, so
    // switching away stops AVPlayer at once instead of waiting for the next
    // open to replace it.
    final system = _system;
    if (!IosPlaybackRoute.canCancel(
      owner: owner,
      openingOwner: _openingOwner,
      systemOwner: system == null || system.released ? null : system.owner,
    )) {
      return;
    }
    _openingOwner = null;
    ++_session;
    _queueClose();
  }

  IosVideoMount? _iosMount;
  bool get hasIosMount => _iosMount != null;
  bool isIosGeometryReady(IosVideoOutput output) {
    final mount = _iosMount;
    return identical(output, _videoController) &&
        mount != null &&
        mount.session == _session &&
        mount.presented;
  }

  IosVideoMount? mountFor(Object owner) {
    final mount = _iosMount;
    return mount != null && identical(mount.owner, owner) ? mount : null;
  }

  /// The AVPlayer verification session. Mutually exclusive with mpv: while it
  /// is set, `_videoPlayerController` is null and no mpv instance exists.
  SystemPlayerSession? _system;
  SystemPlayerSession? get systemSession => _system;
  Map<Object?, Object?> _systemEvidence = const {};
  String? _systemDiagnostics;
  StreamSubscription<String>? _systemSubscription;
  SystemPlayerSession? _systemFailureSession;
  void Function(String reason)? _systemFailureHandler;
  void Function(String reason, RecoveryFailure failure)? _systemRecoveryHandler;
  RecoveryFailure? _systemFailureRecovery;
  // Controlled verification sessions must not drive page listeners such as
  // history, progress or episode completion, even for online content inputs.
  bool _systemVerificationSession = false;
  SystemPlayerSession? systemFor(Object owner) {
    final system = _system;
    return system != null && identical(system.owner, owner) ? system : null;
  }

  /// P8 local sample check: the system session plays a user-chosen file that
  /// is not the page's video. Page listeners (history, heartbeat, progress,
  /// completion, danmaku) are not notified; only engine UI listeners are.
  /// A P9 content input reports false and drives the page listeners.
  bool get isLocalVerification => _system?.input.isLocalVerification == true;

  /// Releases a system session that is being replaced, so its pending open
  /// stops at once and does not hold `_pendingOpen` until its timeout.
  void _abandonSystem() {
    if (_system case final system?) unawaited(system.release());
  }

  /// Engine-neutral reads for controls that previously assumed mpv.
  Duration get currentPosition => _isIosEdrPrerolling
      ? (_openedSeek ?? Duration.zero)
      : _system?.state.position ??
            _videoPlayerController?.state.position ??
            Duration.zero;
  Duration get currentDuration =>
      _system?.state.duration ??
      _videoPlayerController?.state.duration ??
      Duration.zero;
  @override
  bool get enginePlaying =>
      !_isIosEdrPrerolling &&
      (_system?.state.playing ?? _videoPlayerController?.state.playing ?? false);
  bool get hasEngine => _system != null || _videoPlayerController != null;

  /// 当前播放会话编号；切集、重新打开或关闭都会递增。
  int get playbackSessionId => _session;
  int get intentRevision => _iosIntentRevision;
  bool mayResumeAfterInput(int revision) =>
      revision == _iosIntentRevision && !_iosAudioInterrupted &&
      _iosInterruptSession == null && _iosBackgroundPauseSession == null &&
      !enginePlaying;

  int _seekGeneration = 0;
  int get seekGeneration => _seekGeneration;

  /// P8 本地样片和 P9 在线双轨受控验证都属于受控验证会话。
  bool get isVerificationSession =>
      playbackBackend == PlaybackBackend.avPlayerVerification;

  Timer? _networkRetry;
  bool _retried = false;
  bool _completionReported = false;
  bool _completedHeartBeatSent = false;
  final outputEpoch = 0.obs;
  late final windowsGeometry = WindowsGeometryStore();
  late final iosGeometry = WindowsGeometryStore.zoomPanOnly(
    allowShrink: enableShrinkVideoSize,
  );
  bool get nativeHdr =>
      _videoController is WindowsOutput || _iosMount != null || _system != null;

  /// 当前实际承接画面的后端。系统播放器还要区分在线正式播放和受控验证。
  PlaybackBackend get playbackBackend {
    final system = _system;
    if (system != null) {
      final verification =
          _systemVerificationSession || system.input.isLocalVerification;
      return verification
          ? PlaybackBackend.avPlayerVerification
          : PlaybackBackend.avPlayerFormal;
    }
    final output = _videoController;
    if (output is WindowsOutput) return PlaybackBackend.windowsNative;
    if (output is IosSdrOutput) return PlaybackBackend.iosMpvSdr;
    if (_iosMount != null || output is IosVideoOutput) {
      return PlaybackBackend.iosMpvEdr;
    }
    if (_videoPlayerController != null || output != null) {
      return PlaybackBackend.texture;
    }
    return PlaybackBackend.none;
  }

  BackendFeatureBounds get backendBounds {
    final backend = playbackBackend;
    final bool hdrActive;
    if (backend == PlaybackBackend.iosMpvEdr) {
      // iOS EDR 在首帧证据确认安全 SDR 之前都按 HDR 暂挂未验证着色器。
      final state = outputState;
      hdrActive = !(state.safeOutput && state.confirmed == ConfirmedOutput.sdr);
    } else {
      hdrActive = outputState.hdrConfirmed == true;
    }
    return BackendFeatureBounds.resolve(
      backend: backend,
      audioOnly: onlyPlayAudio.value,
      hdrActive: hdrActive,
      nativeGeometry: iosViewport != null,
      systemSdrCapture: _system?.supportsSdrCapture == true,
      audioNormalizationEnabled: Platform.isAndroid && enableAudioNormalization,
    );
  }

  String? _outputFailure;
  Duration? _openedSeek;
  bool _playbackStarted = false;
  DolbyPlayback? _activeDolbyMode;
  String? _dolbyFallbackReason;
  int _reportAttempt = 0;
  PlaybackReportContext? _reportContext;
  bool _reportContextExternal = false;
  bool _reportAttemptInitialized = false;
  String? _reportCandidateLabel;
  DataSource? _reportDataSource;
  TrackSelection? _reportSelection;
  PlaybackBackend? _reportAttemptedBackend;
  VideoOutputKind? _reportOutputKind;
  DolbyPlayback? _reportPlannedDolbyMode;
  bool _reportOutputBound = false;
  String? _reportInputLabel;
  bool _reportLocalVerification = false;
  final List<String> _reportDecisionLines = [];
  Duration _lastRecoveryPosition = Duration.zero;
  bool _lastRecoveryPlaying = false;
  Duration get recoveryPosition => _lastRecoveryPosition;
  bool get recoveryWasPlaying => _lastRecoveryPlaying;

  void _rememberRecoveryPlaybackState({
    Duration? position,
    required bool playing,
  }) {
    final p = position ?? currentPosition;
    if (p > Duration.zero) _lastRecoveryPosition = p;
    _lastRecoveryPlaying = playing;
  }

  RecoveryFailure _classifyRecoveryFailure(
    Object? error,
    String reason, {
    DashFailureKind? kind,
    int? statusCode,
  }) {
    if (kind != null) {
      switch (kind) {
        case DashFailureKind.renewalFailed:
          return RecoveryFailure.renewal;
        // 上游重定向、Range、响应截断/长度变化和请求头/授权失败都是取流
        // 故障，不能记为封装格式不支持而淘汰候选组合。
        case DashFailureKind.contentMismatch:
        case DashFailureKind.invalidResponse:
        case DashFailureKind.requestInvalid:
        case DashFailureKind.upstreamTimeout:
        case DashFailureKind.upstreamUnavailable:
        case DashFailureKind.upstreamStatus:
          if (statusCode == 401 ||
              statusCode == 403 ||
              statusCode == 404 ||
              statusCode == 410) {
            return RecoveryFailure.expired;
          }
          return RecoveryFailure.network;
        // 本地资源读取或播放器准备阶段的解析校验失败仍属于封装/格式问题。
        case DashFailureKind.resource:
          return RecoveryFailure.container;
        case DashFailureKind.limit:
        case DashFailureKind.localServer:
        case DashFailureKind.closed:
        case DashFailureKind.cancelled:
          return RecoveryFailure.network;
      }
    }
    if (reason.contains('续期') || reason.contains('刷新授权地址')) {
      return RecoveryFailure.renewal;
    }
    if (reason.contains('过期') ||
        reason.contains('401') ||
        reason.contains('403')) {
      return RecoveryFailure.expired;
    }
    if (reason.contains('分轨资源') ||
        reason.contains('资源读取') ||
        reason.contains('fMP4') ||
        reason.contains('封装') ||
        reason.contains('格式') ||
        reason.contains('清单') ||
        reason.contains('容器')) {
      return RecoveryFailure.container;
    }
    if (reason.contains('分轨') ||
        reason.contains('上游') ||
        reason.contains('分片内容') ||
        reason.contains('分片请求') ||
        reason.contains('网络') ||
        reason.contains('传输中断') ||
        reason.contains('链接') ||
        reason.contains('准备超时')) {
      return RecoveryFailure.network;
    }
    if (reason.contains('输入') ||
        reason.contains('解析') ||
        reason.contains('轨道')) {
      return RecoveryFailure.container;
    }
    if (reason.contains('解码') ||
        reason.contains('Codec') ||
        reason.contains('codec')) {
      return RecoveryFailure.decode;
    }
    if (_isMappingEvidenceFailure(reason) ||
        reason.contains('色彩') ||
        reason.contains('传递函数') ||
        reason.contains('重塑') ||
        reason.contains('杜比视界')) {
      return RecoveryFailure.display;
    }
    return RecoveryFailure.output;
  }

  Duration? get openedSeek => _openedSeek;
  bool get _wantsPlaybackContinue {
    if (_isIosEdrPrerolling) return _autoPlay;
    if (enginePlaying) return true;
    if (playerStatus.isPlaying) return true;
    // Auto-play was requested but the first playing event has not arrived yet.
    return !_playbackStarted && _autoPlay;
  }

  String _dashFailureReason(DashFailureKind kind, int? statusCode) =>
      switch (kind) {
        DashFailureKind.renewalFailed => '分轨地址续期失败',
        DashFailureKind.contentMismatch => '分片内容不一致',
        DashFailureKind.requestInvalid => '分片请求无效',
        DashFailureKind.invalidResponse => '上游响应无效',
        DashFailureKind.upstreamTimeout => '上游分片读取超时',
        DashFailureKind.upstreamUnavailable => '上游分片暂不可用',
        DashFailureKind.upstreamStatus =>
          statusCode == 401 ||
                  statusCode == 403 ||
                  statusCode == 404 ||
                  statusCode == 410
              ? '播放地址已过期或无效'
              : '上游分片请求失败',
        DashFailureKind.resource => '分轨资源读取失败',
        DashFailureKind.limit =>
          statusCode == 503 ? '本地分轨服务繁忙' : '分轨读取超出限制',
        DashFailureKind.localServer => '本地分轨服务异常',
        DashFailureKind.closed => '分轨传输已关闭',
        DashFailureKind.cancelled => '会话已取消',
      };

  bool _isMappingEvidenceFailure(String? reason) {
    if (reason == null || reason.isEmpty) return false;
    const infrastructure = [
      '原生视频图层未绑定',
      '尚未确认输出',
      '视频宿主已被替换',
      'Host cancelled',
      'Host not ready',
      'Surface rejected',
      '视频输出未启动',
      'Output not started',
      '视频轨道加载超时',
      'No media tracks',
      '原生视频图层配置失败',
      '应用不在前台',
    ];
    if (infrastructure.any(reason.contains)) return false;
    const evidence = [
      '重塑',
      '杜比视界',
      '滤镜后',
      '渲染目标',
      'EDR',
      '扩展动态范围',
      '色域',
      '传递函数',
      '扩展线性',
      '像素格式',
      '视频帧',
      '色深',
    ];
    return evidence.any(reason.contains);
  }

  String _reportCleanLine(String? value) {
    if (value == null) return '';
    final cleaned = DiagnosticsSanitizer.sanitize(value)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return '';
    return cleaned.length > 160 ? '${cleaned.substring(0, 160)}…' : cleaned;
  }

  String _safeMpvLogLevel(String level) =>
      const {'fatal', 'error', 'warn', 'warning', 'info', 'verbose', 'debug', 'trace'}
              .contains(level)
          ? level
          : 'other';

  void _appendReportDecisionLines(Iterable<String> lines) {
    for (final raw in lines) {
      for (final line in raw.split(RegExp(r'\r?\n'))) {
        final cleaned = _reportCleanLine(line);
        if (cleaned.isEmpty || _reportDecisionLines.contains(cleaned)) {
          continue;
        }
        _reportDecisionLines.add(cleaned);
        if (_reportDecisionLines.length >= 12) return;
      }
    }
  }

  /// 绑定新的在线恢复报告上下文。切内容、新选择进入前调用，旧上下文不再被读取。
  void bindPlaybackReportContext(PlaybackReportContext context) {
    if (identical(_reportContext, context)) return;
    _reportContext = context;
    _reportContextExternal = true;
    _reportAttempt = 0;
    _reportAttemptInitialized = false;
    _reportCandidateLabel = null;
    _reportDataSource = null;
    _reportSelection = null;
    _reportAttemptedBackend = null;
    _reportOutputKind = null;
    _reportPlannedDolbyMode = null;
    _reportOutputBound = false;
    _reportInputLabel = null;
    _reportLocalVerification = false;
    _reportDecisionLines.clear();
  }

  void _resetPlaybackReport({
    required PlaybackReportContext context,
    required bool external,
    int? attemptNumber,
    String? candidateLabel,
    PlaybackBackend? backend,
    VideoOutputKind? outputKind,
    RecoveryAddressPhase addressPhase = RecoveryAddressPhase.initial,
    String? fallbackReason,
    RecoveryFailure? fallbackFailure,
    PlaybackFallbackReason? fallbackCategory,
    PlaybackAttemptStage fallbackStage = PlaybackAttemptStage.startup,
  }) {
    _reportContext = context;
    final options = IosPlayerOptions.current;
    _iosMetrics = options.enabled ? IosPlaybackMetrics(stage: options.stage) : null;
    _reportContextExternal = external;
    _reportAttemptInitialized = false;
    _reportDataSource = null;
    _reportSelection = null;
    _reportAttemptedBackend = null;
    _reportOutputKind = null;
    _reportPlannedDolbyMode = null;
    _reportOutputBound = false;
    _reportInputLabel = null;
    _reportLocalVerification = false;
    _reportDecisionLines.clear();
    final cleanedLabel = _reportCleanLine(candidateLabel);
    _reportCandidateLabel = cleanedLabel.isEmpty ? null : cleanedLabel;
    if (attemptNumber != null) {
      _reportAttempt = attemptNumber;
      context.updateActiveAttempt(
        backend: backend,
        outputKind: outputKind,
        candidateLabel: candidateLabel,
      );
    } else {
      _reportAttempt = context.beginAttempt(
        backend: backend,
        outputKind: outputKind,
        candidateLabel: candidateLabel,
        addressPhase: addressPhase,
      );
    }
    if (fallbackReason != null && fallbackReason.trim().isNotEmpty) {
      _recordPlaybackFailure(
        fallbackReason,
        failure: fallbackFailure,
        overrideReason: fallbackCategory,
        stage: fallbackStage,
        recordAttempt: false,
      );
    }
  }

  PlaybackBackend _playbackBackendForOutput(VideoOutputKind output) =>
      switch (output) {
        VideoOutputKind.texture => (isLive
                ? IosPlayerOptions.current.includeLive
                : IosPlayerOptions.current.includeSdr)
            ? PlaybackBackend.iosMpvSdr : PlaybackBackend.texture,
        VideoOutputKind.windowsD3d11 => PlaybackBackend.windowsNative,
        VideoOutputKind.iosEdr => PlaybackBackend.iosMpvEdr,
        VideoOutputKind.avPlayerLayer => PlaybackBackend.avPlayerFormal,
      };

  void _markReportAttemptInitialized() {
    _reportAttemptInitialized = true;
    _reportContext?.freezeOpenDuration();
    _iosMetrics?.bound(
      playbackBackend,
      nativeMpv: _videoPlayerController is IosMpvPlayer,
      listening: onlyPlayAudio.value,
    );
  }

  void _recordPlaybackFallback(
    PlaybackFallbackReason reason, {
    String? detail,
  }) {
    _reportContext?.recordFallback(
      reason,
      detail: _reportCleanLine(detail),
    );
  }

  PlaybackFallbackReason _reportReasonForText(
    String text, {
    RecoveryFailure? failure,
  }) {
    final lower = text.toLowerCase();
    if (lower.contains('强制 sdr') ||
        lower.contains('强制sdr') ||
        lower.contains('forcesdr')) {
      return PlaybackFallbackReason.userForcedSdr;
    }
    if (lower.contains('surfacerejected') ||
        lower.contains('surface rejected') ||
        lower.contains('host cancelled') ||
        text.contains('宿主已被替换') ||
        text.contains('宿主已取消') ||
        text.contains('画面宿主') ||
        text.contains('被拒绝') ||
        text.contains('拒绝此输入') ||
        text.contains('未绑定')) {
      return PlaybackFallbackReason.surfaceRejected;
    }
    if (text.contains('超时') ||
        lower.contains('timeout') ||
        text.contains('未就绪') ||
        lower.contains('host not ready') ||
        lower.contains('no media tracks') ||
        text.contains('未启动') ||
        text.contains('未呈现') ||
        text.contains('输出或帧信息未确认') ||
        lower.contains('output not started')) {
      return PlaybackFallbackReason.outputTimeout;
    }
    if (text.contains('屏幕') ||
        text.contains('显示器') ||
        text.contains('显示模式') ||
        text.contains('显示能力') ||
        text.contains('渲染目标') ||
        text.contains('色彩空间') ||
        text.contains('动态映射已中断') ||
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
          break;
      }
    }
    if (text.contains('格式') ||
        text.contains('封装') ||
        text.contains('Profile') ||
        lower.contains('profile') ||
        text.contains('不支持') ||
        text.contains('解码') ||
        text.contains('杜比视界') ||
        text.contains('色彩') ||
        text.contains('传递函数') ||
        text.contains('重塑') ||
        text.contains('兼容层') ||
        text.contains('容器') ||
        text.contains('轨道')) {
      return PlaybackFallbackReason.profileUnsupported;
    }
    if (text.contains('网络') ||
        text.contains('地址') ||
        text.contains('过期') ||
        text.contains('续期') ||
        text.contains('授权') ||
        text.contains('分轨') ||
        text.contains('资源') ||
        text.contains('输入') ||
        text.contains('CDN') ||
        text.contains('上游') ||
        text.contains('片源') ||
        text.contains('视频源')) {
      return PlaybackFallbackReason.sourceUnavailable;
    }
    if (failure == RecoveryFailure.output) {
      return PlaybackFallbackReason.surfaceRejected;
    }
    return PlaybackFallbackReason.sourceUnavailable;
  }

  void _recordPlaybackFailure(
    String? reason, {
    RecoveryFailure? failure,
    DashFailureKind? kind,
    int? statusCode,
    PlaybackFallbackReason? overrideReason,
    PlaybackAttemptStage? stage,
    bool recordAttempt = true,
  }) {
    final detail = _reportCleanLine(reason);
    if (detail == '已取消' || detail == '打开已取消' || detail == '会话已取消') {
      return;
    }
    if (detail.isEmpty && failure == null && overrideReason == null) return;
    final resolvedFailure =
        failure ??
        (detail.isEmpty
            ? null
            : _classifyRecoveryFailure(
                null,
                detail,
                kind: kind,
                statusCode: statusCode,
              ));
    final mapped =
        overrideReason ??
        _reportReasonForText(detail, failure: resolvedFailure);
    final context = _reportContext;
    if (context == null) return;
    if (!recordAttempt) {
      context.recordFallback(mapped, detail: detail.isEmpty ? null : detail);
      if (detail.isNotEmpty) context.recordLatestFailure(detail);
      return;
    }
    final attemptStage =
        stage ??
        (_reportAttemptInitialized
            ? PlaybackAttemptStage.runtime
            : PlaybackAttemptStage.startup);
    context.recordFailure(
      PlaybackFailedAttempt(
        attemptNumber: _reportAttempt,
        failure: resolvedFailure,
        fallbackReason: mapped,
        stage: attemptStage,
        addressPhase: context.activeAddressPhase,
        backend: _reportAttemptedBackend ?? context.activeBackend,
        outputKind: _reportOutputKind ?? context.activeOutputKind,
        candidateLabel:
            _reportCandidateLabel ?? context.activeCandidateLabel,
        detail: detail.isEmpty ? null : detail,
      ),
    );
    if (_iosMount?.observation case final observation? when Platform.isIOS) {
      context.lastOutputEvidence = DiagnosticsSanitizer.sanitize(
        observation.report,
      );
      unawaited(LoggerUtils.recordPlaybackFailure(context));
    }
    if (!_reportContextExternal) {
      context.freezeOpenDuration();
    }
  }

  void _notifyRecoveryFailure(
    DataSource dataSource,
    String reason,
    RecoveryFailure failure, {
    required bool legacyNative,
  }) {
    final cleaned = _reportCleanLine(reason);
    final safeReason = cleaned.isEmpty ? '播放失败' : cleaned;
    final recovery = dataSource.onRecoveryFailure;
    if (recovery != null) {
      try {
        recovery(safeReason, failure);
      } on Object {
        // 页面已失效或不接受回调时不影响播放器自身清理。
      }
      return;
    }
    if (legacyNative) dataSource.onHdrFailure?.call(safeReason);
  }

  List<PlaybackCandidate> _constrainCandidates(
    List<PlaybackCandidate> candidates, {
    VideoOutputKind? forceOutput,
    DolbyPlayback? forceDolbyMode,
  }) => candidates.where((e) {
    if (forceOutput != null && e.output != forceOutput) return false;
    if (forceDolbyMode != null) {
      if (e.dolbyMode != forceDolbyMode) return false;
      // 兼容旧调用：未指定输出时强制杜比模式仍只作用于 mpv EDR。
      if (forceOutput == null && e.output != VideoOutputKind.iosEdr) {
        return false;
      }
    }
    return true;
  }).toList();

  // Transient settings are scoped to this engine. A new session restores
  // the stored preference even when the previous gain was temporary.
  double? _appliedIosGain;
  double get iosPlayerGain => _appliedIosGain ?? Pref.playerVolume;

  bool get allowIosSystemHdr => IosPlayerOptions.current.preferSystemHdr &&
      Pref.playerVolume <= 100 && !onlyPlayAudio.value && !isLive;

  bool get _allowIosSystemSdr =>
      IosPlayerOptions.current.preferSystemSdr && !kDebugMode && Pref.enableHA &&
      Pref.playerVolume <= 100 && !onlyPlayAudio.value && !isLive;

  bool canPrepareSystemTrack(
    TrackSelection selection,
    PlaybackCapabilities capabilities,
    DashSource? dash,
  ) {
    if (!Platform.isIOS || dash == null || !dash.isValid || isLive || onlyPlayAudio.value) {
      return false;
    }
    if (IosPlayerOptions.current.useNativeMpv && Pref.playerVolume > 100) {
      return false;
    }
    if (!selection.requiresHdrOutput) {
      return _allowIosSystemSdr && SystemSdr.canProbe(selection, capabilities) &&
          SystemSdr.acceptsSource(selection, dash);
    }
    final mode = selection.dolbyMode;
    if (mode == null) {
      return allowIosSystemHdr &&
          SystemHdr.canProbe(selection, capabilities) &&
          SystemHdr.acceptsSource(selection, dash);
    }
    return !mode.useBaseLayer &&
        (mode == DolbyPlayback.profile5 || selection.metadata?.hasVerifiedBaseLayer == true) &&
        capabilities.allowsNative(mode, container: VerificationContainer.hlsFmp4);
  }

  bool _shouldPrepareNormalSystemRoute(
    DataSource dataSource,
    TrackSelection? selection,
    PlaybackCapabilities capabilities, {
    VideoOutputKind? forceOutput,
    DolbyPlayback? forceDolbyMode,
  }) {
    if (!Platform.isIOS || isLive || onlyPlayAudio.value) return false;
    if (!dataSource.allowSystemRoute) return false;
    if (dataSource is! NetworkSource) return false;
    if (selection == null) return false;
    if (forceOutput != null && forceOutput != VideoOutputKind.avPlayerLayer) {
      return false;
    }
    if (forceDolbyMode != null && forceDolbyMode != selection.dolbyMode) return false;
    return canPrepareSystemTrack(selection, capabilities, dataSource.dash);
  }

  bool _preparedMatchesSystemSelection(
    DashSystemPrepareResult prepared,
    TrackSelection selection,
    DolbyPlayback mode,
  ) {
    final video = prepared.videoTrack;
    final audio = prepared.audioTrack;
    if (!video.isVideo || audio.isVideo) return false;
    if (video.segments.isEmpty || audio.segments.isEmpty) return false;
    if (video.codec.trim().isEmpty || audio.codec.trim().isEmpty) return false;
    if ((video.bitDepth ?? 0) < 10) return false;
    final meta = selection.metadata;
    final expectedRange = mode.transfer == 'hlg' ? 'HLG' : 'PQ';
    if (video.videoRange != expectedRange) return false;
    switch (mode) {
      case DolbyPlayback.profile5:
        if (video.dolbyProfile != 5 || video.compatibilityId != 0) {
          return false;
        }
      case DolbyPlayback.profile81:
        if (video.dolbyProfile != 8 || video.compatibilityId != 1) {
          return false;
        }
      case DolbyPlayback.profile84:
        if (video.dolbyProfile != 8 || video.compatibilityId != 4) {
          return false;
        }
      case DolbyPlayback.hdr10:
      case DolbyPlayback.hlg:
        return false;
    }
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
    } else {
      final declared = StreamMetadata.fromCodec(selection.video.codecs);
      if (declared.dvProfile != null &&
          video.dolbyProfile != declared.dvProfile) {
        return false;
      }
    }
    return true;
  }

  Future<void> _openNormalSystemPlayback(
    SystemPlaybackInput input,
    DataSource dataSource,
    Duration? start,
    Object owner,
    bool Function() current, {
    required String diagnostics,
  }) async {
    var created = false;
    try {
      await _openSystem(
        input,
        start,
        owner,
        diagnostics,
        current,
        null,
        onAdopted: () {
          created = true;
        },
        verification: false,
        onRecoveryFailure: (reason, failure) {
          _dolbyFallbackReason = reason;
          _recordPlaybackFailure(reason, failure: failure);
          _notifyRecoveryFailure(
            dataSource,
            reason,
            failure,
            legacyNative: true,
          );
        },
      );
      if (!current()) throw StateError('打开已取消');
    } catch (_) {
      if (!created) await _disposeSystemInput(input);
      rethrow;
    }
  }

  Future<({
    DashSystemPrepareResult? result,
    String? error,
    bool cancelled,
    DashFailureKind? failureKind,
    int? failureStatusCode,
  })>
  _prepareNormalSystemInput(
    NetworkSource source,
    TrackSelection selection,
    PlaybackCapabilities capabilities,
    bool Function() current,
  ) async {
    final dash = source.dash;
    final mode = selection.dolbyMode;
    if (dash == null || !canPrepareSystemTrack(selection, capabilities, dash)) {
      return (
        result: null,
        error: '系统播放输入无效',
        cancelled: false,
        failureKind: DashFailureKind.resource,
        failureStatusCode: null,
      );
    }
    // 仅准备失败或超时时置 true；正常完成后保持 false，使传输层取消检查
    // 仍按 current()/dash.isValid 生效至所属播放会话结束。
    var cancelled = false;
    Future<DashSystemPrepareResult>? pending;
    try {
      pending = prepareSelectedDashInput(
        dash,
        isCancelled: () => cancelled || !current(),
        useSwift: IosPlayerOptions.current.useSwiftDash,
      );
      final prepared = await pending.timeout(const Duration(seconds: 10));
      if (!current() || !dash.isValid) {
        await prepared.input.dispose();
        return (
          result: null,
          error: null,
          cancelled: true,
          failureKind: null,
          failureStatusCode: null,
        );
      }
      final matches = mode != null
          ? _preparedMatchesSystemSelection(prepared, selection, mode)
          : selection.requiresHdrOutput
          ? SystemHdr.confirmedInput(selection, capabilities, prepared.input)
          : SystemSdr.confirmedInput(selection, capabilities, prepared.input);
      if (!matches) {
        await prepared.input.dispose();
        return (
          result: null,
          error: '系统播放输入与所选轨道不一致',
          cancelled: false,
          failureKind: DashFailureKind.resource,
          failureStatusCode: null,
        );
      }
      return (
        result: prepared,
        error: null,
        cancelled: false,
        failureKind: null,
        failureStatusCode: null,
      );
    } on TimeoutException {
      cancelled = true;
      final future = pending;
      if (future != null) {
        unawaited(
          future.then<void>(
            (result) async {
              await result.input.dispose();
            },
            onError: (Object _) {},
          ),
        );
      }
      if (!current()) {
        return (
          result: null,
          error: null,
          cancelled: true,
          failureKind: null,
          failureStatusCode: null,
        );
      }
      return (
        result: null,
        error: '系统播放输入准备超时',
        cancelled: false,
        failureKind: DashFailureKind.upstreamTimeout,
        failureStatusCode: null,
      );
    } on Fmp4CancelledException {
      cancelled = true;
      return (
        result: null,
        error: null,
        cancelled: true,
        failureKind: null,
        failureStatusCode: null,
      );
    } on FormatException {
      cancelled = true;
      if (!current()) {
        return (
          result: null,
          error: null,
          cancelled: true,
          failureKind: null,
          failureStatusCode: null,
        );
      }
      return (
        result: null,
        error: '系统播放输入格式无法解析',
        cancelled: false,
        failureKind: DashFailureKind.resource,
        failureStatusCode: null,
      );
    } on DashTransportException catch (error) {
      cancelled = true;
      if (error.kind == DashFailureKind.cancelled) {
        return (
          result: null,
          error: null,
          cancelled: true,
          failureKind: null,
          failureStatusCode: null,
        );
      }
      if (!current()) {
        return (
          result: null,
          error: null,
          cancelled: true,
          failureKind: null,
          failureStatusCode: null,
        );
      }
      return (
        result: null,
        error: _dashFailureReason(error.kind, error.statusCode),
        cancelled: false,
        failureKind: error.kind,
        failureStatusCode: error.statusCode,
      );
    } on Object {
      cancelled = true;
      if (!current()) {
        return (
          result: null,
          error: null,
          cancelled: true,
          failureKind: null,
          failureStatusCode: null,
        );
      }
      return (
        result: null,
        error: '系统播放输入准备失败',
        cancelled: false,
        failureKind: DashFailureKind.resource,
        failureStatusCode: null,
      );
    }
  }

  PlaybackOutputState get outputState {
    final output = _videoController;
    final failure = _outputFailure;
    final mount = _iosMount;
    final observation = mount?.observation;
    final player = _videoPlayerController;
    String? prop(String key) {
      if (player == null) return null;
      final value = player.getProperty(key);
      return value.isEmpty ? null : value;
    }

    final sourcePixelFormat =
        observation?.sourcePixelFormat ?? prop('video-params/pixelformat');
    final filterPixelFormat =
        observation?.filterPixelFormat ?? prop('video-out-params/pixelformat');
    final sourceBitDepth =
        observation?.sourceBitDepth ?? pixelFormatBitDepth(sourcePixelFormat);
    final filterBitDepth =
        observation?.filterBitDepth ?? pixelFormatBitDepth(filterPixelFormat);
    if (mount != null) {
      final safe =
          observation?.safe == true &&
          failure == null &&
          mount.stage == OutputStage.firstFrame;
      final confirmed = safe
          ? observation!.confirmed
          : ConfirmedOutput.unknown;
      final hdrConfirmed = switch (confirmed) {
        ConfirmedOutput.pqBt2020 ||
        ConfirmedOutput.hlg ||
        ConfirmedOutput.edrMapped => true,
        ConfirmedOutput.sdr => false,
        ConfirmedOutput.unknown => null,
      };
      return (
        session: _session,
        output: VideoOutputKind.iosEdr,
        stage: failure != null || mount.stage == OutputStage.failed
            ? OutputStage.failed
            : mount.stage,
        hdrConfirmed: safe ? hdrConfirmed : null,
        safeOutput: safe,
        confirmed: confirmed,
        failure:
            failure ??
            (mount.stage == OutputStage.failed ? observation?.failure : null),
        sourcePrimaries:
            observation?.sourcePrimaries ?? prop('video-params/primaries'),
        sourceGamma: observation?.sourceGamma ?? prop('video-params/gamma'),
        filterPrimaries:
            observation?.filterPrimaries ??
            prop('video-out-params/primaries'),
        filterGamma:
            observation?.filterGamma ?? prop('video-out-params/gamma'),
        targetPrimaries:
            observation?.targetPrimaries ??
            prop('video-target-params/primaries'),
        targetGamma:
            observation?.targetGamma ?? prop('video-target-params/gamma'),
        decoder: observation?.decoder ?? prop('hwdec-current'),
        sourcePixelFormat: sourcePixelFormat,
        filterPixelFormat: filterPixelFormat,
        sourceBitDepth: sourceBitDepth,
        filterBitDepth: filterBitDepth,
        layerPixelFormat: observation?.layerPixelFormat,
        layerColorspace: observation?.layerColorspace,
        layerEdr: observation?.layerEdr,
        framePresented: observation?.framePresented,
        reshapingVerified: observation?.reshapingVerified,
      );
    }
    if (_system case final system?) {
      final ready = system.state.itemReady && system.state.layerReady;
      final failed = system.state.error != null || system.released;
      // 系统播放器就绪只代表条目和图层可显示，不能据此宣称原生杜比视界
      // 已生效；实际输出色彩保持未确认。
      return (
        session: _session,
        output: VideoOutputKind.avPlayerLayer,
        stage: failed
            ? OutputStage.failed
            : ready
            ? OutputStage.firstFrame
            : system.state.itemReady
            ? OutputStage.started
            : OutputStage.attached,
        hdrConfirmed: null,
        safeOutput: false,
        confirmed: ConfirmedOutput.unknown,
        failure: system.state.error,
        sourcePrimaries: null,
        sourceGamma: null,
        filterPrimaries: null,
        filterGamma: null,
        targetPrimaries: null,
        targetGamma: null,
        decoder: null,
        sourcePixelFormat: null,
        filterPixelFormat: null,
        sourceBitDepth: null,
        filterBitDepth: null,
        layerPixelFormat: null,
        layerColorspace: null,
        layerEdr: null,
        framePresented: null,
        reshapingVerified: null,
      );
    }
    final windows = output is WindowsOutput ? output : null;
    final ready = windows?.ready.value == true;
    final windowsHdr = windows != null
        ? windows.target == 'HDR' && windows.display['hdrActive'] == true
        : null;
    final confirmed = ready
        ? (windowsHdr == true
              ? ConfirmedOutput.pqBt2020
              : windowsHdr == false
              ? ConfirmedOutput.sdr
              : ConfirmedOutput.unknown)
        : ConfirmedOutput.unknown;
    return (
      session: _session,
      hdrConfirmed: windows != null && ready ? windowsHdr : null,
      output: switch (output) {
        null => null,
        WindowsOutput() => VideoOutputKind.windowsD3d11,
        _ => VideoOutputKind.texture,
      },
      stage: switch (output) {
        _ when failure != null => OutputStage.failed,
        null => OutputStage.detached,
        WindowsOutput() when output.ready.value => OutputStage.firstFrame,
        _
            when dataStatus.value == DataStatus.loaded &&
                !onlyPlayAudio.value &&
                _videoPlayerController?.getProperty('vo-configured') == 'yes' =>
          OutputStage.started,
        _ => OutputStage.attached,
      },
      safeOutput: windows != null && ready,
      confirmed: confirmed,
      failure: failure,
      sourcePrimaries: prop('video-params/primaries'),
      sourceGamma: prop('video-params/gamma'),
      filterPrimaries: prop('video-out-params/primaries'),
      filterGamma: prop('video-out-params/gamma'),
      targetPrimaries: prop('video-target-params/primaries'),
      targetGamma: prop('video-target-params/gamma'),
      decoder: prop('hwdec-current'),
      sourcePixelFormat: sourcePixelFormat,
      filterPixelFormat: filterPixelFormat,
      sourceBitDepth: sourceBitDepth,
      filterBitDepth: filterBitDepth,
      layerPixelFormat: null,
      layerColorspace: null,
      layerEdr: null,
      framePresented: windows != null && ready ? true : null,
      reshapingVerified: windows?.reshapingVerified,
    );
  }

  String _reportValue(String? value, {int max = 80}) {
    final cleaned = _reportCleanLine(value);
    if (cleaned.isEmpty) return '';
    return cleaned.length > max ? '${cleaned.substring(0, max)}…' : cleaned;
  }

  String? _reportCodecToken(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (RegExp(r'^[A-Za-z0-9._+:@/-]{1,64}$').hasMatch(trimmed)) return trimmed;
    final cleaned = _reportValue(trimmed, max: 64);
    return cleaned.isEmpty ? null : cleaned;
  }

  String? _reportColorText(
    String? primaries,
    String? gamma,
    String? pixelFormat,
    int? bits, {
    String? hwPixelFormat,
  }) {
    final parts = <String>[];
    final p = _reportValue(primaries);
    if (p.isNotEmpty) parts.add(p);
    final g = _reportValue(gamma);
    if (g.isNotEmpty) parts.add(g);
    final format = _reportValue(pixelFormat);
    if (format.isNotEmpty) parts.add(format);
    final hwFormat = _reportValue(hwPixelFormat);
    if (hwFormat.isNotEmpty) parts.add('hw-pixelformat $hwFormat');
    if (bits != null) parts.add('$bits bit');
    return parts.isEmpty ? null : parts.join(' / ');
  }

  String? _reportDecoderLabel(String? value) {
    final cleaned = _reportValue(value, max: 48);
    if (cleaned.isEmpty) return null;
    return cleaned == 'no' ? '软件解码 (no)' : cleaned;
  }

  String _reportFlag(bool? value) => switch (value) {
    true => '是',
    false => '否',
    null => '未确认',
  };

  String? _reportCompatibility(DolbyVisionCompatibility? value) =>
      switch (value) {
        null => null,
        DolbyVisionCompatibility.unknown => '未确认',
        DolbyVisionCompatibility.none => '无兼容基础层',
        DolbyVisionCompatibility.hdr10 => 'HDR10 兼容',
        DolbyVisionCompatibility.sdr => 'SDR 兼容',
        DolbyVisionCompatibility.hlg => 'HLG 兼容',
      };

  String? _reportBaseLayer(DolbyVisionBaseLayer? value) => switch (value) {
    null => null,
    DolbyVisionBaseLayer.none => '无可用基础层',
    DolbyVisionBaseLayer.unknown => '未确认',
    DolbyVisionBaseLayer.sdr => 'SDR 基础层',
    DolbyVisionBaseLayer.hdr10 => 'HDR10 基础层',
    DolbyVisionBaseLayer.hlg => 'HLG 基础层',
  };

  String? _reportTransferName(HdrTransferFunction? value) => switch (value) {
    null => null,
    HdrTransferFunction.unknown => '未确认',
    HdrTransferFunction.sdr => 'SDR',
    HdrTransferFunction.pq => 'PQ',
    HdrTransferFunction.hlg => 'HLG',
    HdrTransferFunction.other => '其他',
  };

  String _reportDisplaySummary() {
    final monitor = iosDisplay;
    if (monitor != null) {
      final info = monitor.value;
      if (!info.reported) return 'iOS 显示能力 未确认（尚未取得系统快照）';
      final screen = switch (info.screenName) {
        'Built-in Display' => '内置屏',
        'External Display' => '外接屏',
        _ => '屏幕类型未确认',
      };
      return 'iOS $screen · 前台 ${_reportFlag(info.active)} · '
          'AVPlayer HDR 资格 ${_reportFlag(info.eligible)} · '
          'HDR10 ${_reportFlag(info.hdr10)} · HLG ${_reportFlag(info.hlg)} · '
          '杜比视界 ${_reportFlag(info.dolbyVision)}';
    }
    final controller = _reportOutputBound ? _videoController : null;
    if (controller is WindowsOutput) {
      final display = controller.display;
      final hdrValue = display['hdrActive'];
      final hdr = hdrValue is bool ? hdrValue : null;
      final colorSpace = _reportValue(
        display['colorSpace']?.toString(),
        max: 64,
      );
      final bits = display['bitsPerColor'];
      final bitsText = bits is num ? '${bits.toInt()} bpc' : '位深未确认';
      return 'Windows 显示 HDR ${_reportFlag(hdr)} · '
          '色彩空间 ${colorSpace.isEmpty ? '未确认' : colorSpace} · $bitsText';
    }
    return '未确认';
  }

  String _reportDisplayHeadroom(
    PlaybackBackend backend, {
    IosVideoMount? mount,
  }) {
    final layer = mount?.observation.layer;
    if (layer != null) {
      final current = layer.edrHeadroom;
      final potential = layer.potentialHeadroom;
      if (current != null || potential != null) {
        return 'EDR 当前 ${current?.toStringAsFixed(2) ?? '未确认'} / '
            '潜在 ${potential?.toStringAsFixed(2) ?? '未确认'}'
            '（图层实时倍率，非尼特）';
      }
    }
    final monitor = iosDisplay;
    if (monitor != null) {
      final info = monitor.value;
      if (!info.reported) return '未确认';
      final current = info.current;
      final potential = info.potential;
      if (current == null && potential == null) return '未确认';
      return 'EDR 当前 ${current?.toStringAsFixed(2) ?? '未确认'} / '
          '潜在 ${potential?.toStringAsFixed(2) ?? '未确认'}'
          '（显示监视器缓存）';
    }
    final controller = _reportOutputBound ? _videoController : null;
    if (controller is WindowsOutput) {
      return switch (controller.target) {
        'HDR' => 'Windows 渲染目标 HDR（无 EDR 余量接口）',
        'SDR' => 'Windows 渲染目标 SDR',
        _ => 'Windows 渲染目标未确认',
      };
    }
    if (backend.isAvPlayer) return '系统显示余量未确认';
    return '未确认';
  }

  String _reportPipSummary(
    PlaybackBackend backend, {
    required bool verification,
  }) {
    final parts = <String>[];
    final system = _reportOutputBound ? _system : null;
    if (Platform.isIOS) {
      parts.add('iOS 画中画 ${isIosPipActive ? '已激活' : '未激活'}');
      if (isIosPipHolding) parts.add('保持中');
      if (_isAutoEnterPip) parts.add('自动进入已开启');
      if (system != null) {
        final state = system.state;
        final pipState = _reportCodecToken(state.pipState) ?? '未确认';
        parts.add(
          '系统图层 可用 ${_reportFlag(state.pipAvailable)} · '
          '可进入 ${_reportFlag(state.pipPossible)} · '
          '已请求 ${_reportFlag(state.pipRequested)} · 状态 $pipState',
        );
        if (state.pipConflict) parts.add('存在冲突');
      } else if (backend == PlaybackBackend.iosMpvEdr) {
        parts.add(
          _iosPipEnterFromEdrHandler == null
              ? 'EDR 兼容画中画处理器未提供'
              : 'EDR 画中画需切换已验证的系统兼容输出',
        );
      } else if (backend == PlaybackBackend.iosMpvSdr) {
        parts.add('原生视频缓冲区画中画');
      } else if (backend == PlaybackBackend.texture) {
        parts.add('使用纹理画中画');
      }
    } else if (Platform.isAndroid || PlatformUtils.isDesktop) {
      parts
        ..add('画中画 ${isPipMode ? '已进入' : '未进入'}')
        ..add('自动进入 ${_isAutoEnterPip ? '已开启' : '未开启'}');
    } else {
      parts.add('画中画 未确认');
    }
    if (verification) {
      parts.add('受控验证不支持画中画');
    }
    return parts.join(' · ');
  }

  List<String> _reportCapabilitySummary(BackendFeatureBounds bounds) {
    final fits = bounds.supportedFits.isEmpty
        ? '无'
        : bounds.supportedFits.map((e) => e.desc).join('/');
    return [
      '画面比例 $fits',
      if (_videoPlayerController case final IosMpvPlayer mpv)
        mpv.hasAudioLimiter ? '增益限幅 alimiter' : '增益 mpv 软件音量（未内置限幅器）',
      '翻转 ${bounds.supportsFlip ? '可用' : '不可用'}',
      '旋转 ${bounds.supportsRotation ? '可用' : '不可用'}',
      '缩放平移 ${bounds.supportsZoomPan ? '可用' : '不可用'}',
      '音量上限 ${bounds.maxGainPercent.toInt()}%',
      '音量均衡 ${bounds.audioNormalization.supported ? '可用' : '不可用'}',
      '超分辨率 ${bounds.anime4kAvailableNow ? '可用' : '不可用'}',
      '截图 ${bounds.screenshot.supported ? '可用' : '不可用'}',
      '动态 WebP ${bounds.webpExport(sourceHdr: _reportSourceIsHdr()).supported ? '可用' : '不可用'}',
    ];
  }

  bool _reportSourceIsHdr() =>
      _reportSelection?.requiresHdrOutput == true ||
      _reportSelection?.metadata?.isDolbyVision == true;

  List<String> _reportRestrictedCapabilities(
    BackendFeatureBounds bounds,
    PlaybackBackend backend, {
    required bool verification,
  }) {
    final restricted = <String>[];
    final fits = bounds.supportedFits;
    if (fits.length < VideoFitType.values.length) {
      restricted.add(
        '画面比例仅 ${fits.isEmpty ? '无' : fits.map((e) => e.desc).join('/')}',
      );
    }
    if (!bounds.supportsFlip) {
      restricted.add(bounds.flipBlockedReason ?? '翻转不可用');
    }
    if (!bounds.supportsRotation) {
      restricted.add(bounds.rotationBlockedReason ?? '旋转不可用');
    }
    if (!bounds.supportsZoomPan) {
      restricted.add(bounds.zoomPanBlockedReason ?? '缩放平移不可用');
    }
    if (!bounds.supportsGainBoost) {
      restricted.add(bounds.gainLimitHint);
    }
    final normalization = bounds.audioNormalization;
    if (!normalization.supported && normalization.reason != null) {
      restricted.add(normalization.reason!);
    }
    final shaderReason = bounds.anime4kUnavailableReason;
    if (!bounds.anime4kAvailableNow &&
        shaderReason != null &&
        shaderReason.isNotEmpty) {
      restricted.add('超分辨率：$shaderReason');
    }
    final screenshot = bounds.screenshot;
    if (!screenshot.supported && screenshot.reason != null) {
      restricted.add('截图：${screenshot.reason}');
    }
    final webp = bounds.webpExport(sourceHdr: _reportSourceIsHdr());
    if (!webp.supported && webp.reason != null) {
      restricted.add('动态 WebP：${webp.reason}');
    }
    if (onlyPlayAudio.value) restricted.add('纯音频模式不创建视频图层');
    if (Platform.isIOS) {
      if (verification) {
        restricted.add('受控验证不支持画中画');
      } else if (backend == PlaybackBackend.iosMpvEdr) {
        restricted.add(
          _iosPipEnterFromEdrHandler == null
              ? 'iOS mpv EDR 画中画缺少经确认的兼容输出路径'
              : 'iOS mpv EDR 画中画需切换已验证的系统兼容输出',
        );
      }
    }
    return restricted;
  }

  /// 统一播放报告。同步返回，任何时刻都可用；不包含地址、凭据或本地路径。
  PlaybackReport get playbackReport {
    final selection = _reportSelection;
    final source = _reportDataSource;
    final video = selection?.video;
    final reportContext = _reportContext;
    final reportAttempt = reportContext?.activeAttemptNumber ?? _reportAttempt;
    final failedAttempts =
        reportContext?.failedAttempts ?? const <PlaybackFailedAttempt>[];
    final fallbackReasons =
        reportContext?.fallbackReasons ?? const <PlaybackReportReason>[];
    final openDurationMs = reportContext?.openDurationMs;
    final failureSummary = reportContext?.latestFailure;
    final attemptCandidateLabel = _reportCandidateLabel;
    final finalCandidateLabel =
        attemptCandidateLabel != null && attemptCandidateLabel.isNotEmpty
        ? attemptCandidateLabel
        : reportContext?.activeCandidateLabel;
    final bound = _reportOutputBound;
    final currentBackend = bound ? playbackBackend : PlaybackBackend.none;
    final backend = currentBackend != PlaybackBackend.none
        ? currentBackend
        : (_reportAttemptedBackend ?? PlaybackBackend.none);
    final localPlayback = _reportLocalVerification || source is FileSource;
    final verification =
        backend == PlaybackBackend.avPlayerVerification ||
        _reportLocalVerification;
    final boundOutput = bound ? outputState : null;
    final iosMount =
        bound &&
            backend == PlaybackBackend.iosMpvEdr &&
            _videoController is IosVideoOutput
        ? _iosMount
        : null;
    final observation = iosMount?.observation;
    final system = bound ? _system : null;
    final controller = bound ? _videoController : null;
    final windowsOutput = controller is WindowsOutput ? controller : null;
    final activeMode =
        windowsOutput?.mode ?? (bound ? _activeDolbyMode : null);
    final plannedMode = _reportPlannedDolbyMode ?? activeMode;
    final effectiveMode = activeMode ?? plannedMode;
    final meta = selection?.metadata;
    final declared = video == null
        ? null
        : StreamMetadata.fromCodec(video.codecs);
    final dvMeta = meta ?? declared;
    final isDv =
        dvMeta?.isDolbyVision == true ||
        (video != null && TrackSelection.dolby(video));
    bool? dolbyVisionReport;
    if (video != null || dvMeta != null) {
      dolbyVisionReport = isDv;
    } else if (verification &&
        _reportDecisionLines.any(
          (line) =>
              line.contains('DV ') ||
              line.contains('杜比视界') ||
              line.contains('Profile '),
        )) {
      dolbyVisionReport = true;
    } else {
      dolbyVisionReport = null;
    }
    final requestedQuality =
        reportContext?.requestedQuality ?? selection?.requested;
    final actualQuality = video?.id;
    final actualCodec = _reportCodecToken(video?.codecs);
    final sourceFormat = switch (dvMeta?.format) {
      VideoDecodeFormatType.DVH1 => 'DVH1（杜比视界封装）',
      VideoDecodeFormatType.HEVC => 'HEVC',
      VideoDecodeFormatType.AV1 => 'AV1',
      VideoDecodeFormatType.AVC => 'AVC',
      _ => null,
    };
    String? container;
    if (system != null) {
      final input = system.input;
      if (input is LocalSystemInput) {
        container = '本地 MP4/MOV 文件';
      } else if (input is RegisteredManifestSystemInput) {
        container = 'HLS fMP4 本地清单';
      } else {
        container = '受控验证输入';
      }
    } else if (source is FileSource) {
      container = source.isMp4 ? 'MP4 本地缓存' : '分轨缓存';
    } else if (source is NetworkSource) {
      container = source.dash != null
          ? 'DASH fMP4'
          : (isLive ? '直播流' : '网络流');
    }
    final inspectedVideo = switch (system?.input) {
      RegisteredManifestSystemInput(:final video) => video,
      _ => null,
    };
    final sourceEvidence = inspectedVideo != null
        ? '双轨初始化段、SIDX 与首段预检'
        : video != null
        ? (meta != null ? '轨道元数据/初始化段' : '编码声明（未读取完整初始化段）')
        : (system != null ? '受控验证输入摘要' : null);
    final compatibility = isDv
        ? _reportCompatibility(dvMeta?.compatibility)
        : null;
    final baseLayer = isDv ? _reportBaseLayer(dvMeta?.baseLayer) : null;
    final configMeta = dvMeta?.hasDvConfigEvidence == true ? dvMeta : null;
    final dvConfig = isDv
        ? (configMeta != null
              ? 'RPU ${_reportFlag(configMeta.rpuPresentFlag)} · '
                    'BL ${_reportFlag(configMeta.blPresentFlag)} · '
                    'EL ${_reportFlag(configMeta.elPresentFlag)}'
                    '（仅配置声明，不是实际应用证据）'
              : '未确认（未读取完整 DV 配置）')
        : null;
    final transferLabel = inspectedVideo?.videoRange ?? _reportTransferName(dvMeta?.transferFunction);
    final sourceBitDepth = inspectedVideo?.bitDepth ?? boundOutput?.sourceBitDepth;

    String colorProcessing;
    if (plannedMode != null) {
      if (activeMode != null && activeMode != plannedMode) {
        colorProcessing =
            '${activeMode.label}（由 ${plannedMode.label} 切换兼容处理）';
      } else if (activeMode != null) {
        colorProcessing = activeMode.label;
      } else {
        colorProcessing = '计划 ${plannedMode.label}（尚未确认生效）';
      }
      if (plannedMode.useBaseLayer || activeMode?.useBaseLayer == true) {
        colorProcessing = '$colorProcessing · 播放兼容基础层，未应用动态元数据';
      }
    } else if (verification && dolbyVisionReport == true) {
      colorProcessing = '系统播放器杜比视界候选（受控验证，实际处理未确认）';
    } else if (isDv) {
      colorProcessing = '已识别杜比视界，但未建立可确认的处理路径';
    } else if (selection?.requiresHdrOutput == true) {
      colorProcessing = switch (backend) {
        PlaybackBackend.windowsNative => 'Windows D3D11 HDR 输出（目标待确认）',
        PlaybackBackend.iosMpvEdr => 'iOS mpv EDR HDR 输出（待帧证据）',
        PlaybackBackend.avPlayerFormal ||
        PlaybackBackend.avPlayerVerification => '系统播放器 HDR 候选（实际处理未确认）',
        _ => '普通纹理输出（HDR 未确认）',
      };
    } else if (onlyPlayAudio.value) {
      colorProcessing = '纯音频（无视频颜色处理）';
    } else {
      colorProcessing = '普通 SDR 路径（未确认具体颜色转换）';
    }

    String dynamicMetadataStatus;
    if (effectiveMode == null) {
      if (verification && dolbyVisionReport == true) {
        dynamicMetadataStatus = '未确认（受控验证，DV 动态元数据应用未验证）';
      } else if (isDv) {
        dynamicMetadataStatus = '未应用（未确认杜比视界处理路径）';
      } else if (selection?.requiresHdrOutput == true) {
        dynamicMetadataStatus = '不适用（非杜比视界片源）';
      } else {
        dynamicMetadataStatus = '不适用（普通 SDR 片源）';
      }
    } else if (effectiveMode.useBaseLayer) {
      dynamicMetadataStatus = '未应用动态元数据（播放兼容基础层）';
    } else if (backend.isAvPlayer) {
      dynamicMetadataStatus = '未确认（系统播放，DV 动态元数据应用尚未验证）';
    } else if (boundOutput?.safeOutput == true &&
        boundOutput?.reshapingVerified == true) {
      dynamicMetadataStatus = '已确认动态元数据重塑（mpv 映射，不宣称原生杜比视界）';
    } else if (boundOutput?.safeOutput == true &&
        boundOutput?.reshapingVerified == false) {
      dynamicMetadataStatus = '未确认（未观察到新鲜的重塑处理）';
    } else {
      dynamicMetadataStatus = '待确认（尚未取得帧证据）';
    }

    final confirmedOutput = boundOutput?.confirmed ?? ConfirmedOutput.unknown;
    final outputConfirmed = boundOutput?.safeOutput ?? false;
    final hdrConfirmed = boundOutput?.hdrConfirmed;
    final sourceColor = _reportColorText(
      boundOutput?.sourcePrimaries,
      boundOutput?.sourceGamma,
      boundOutput?.sourcePixelFormat,
      boundOutput?.sourceBitDepth,
      hwPixelFormat: observation?.sourceHwPixelFormat,
    );
    final filterColor = _reportColorText(
      boundOutput?.filterPrimaries,
      boundOutput?.filterGamma,
      boundOutput?.filterPixelFormat,
      boundOutput?.filterBitDepth,
      hwPixelFormat: observation?.filterHwPixelFormat,
    );
    final targetColor = _reportColorText(
      boundOutput?.targetPrimaries,
      boundOutput?.targetGamma,
      null,
      null,
    );
    final decoderText = _reportDecoderLabel(boundOutput?.decoder);
    final framePresented = boundOutput?.framePresented;
    final reshapingVerified = boundOutput?.reshapingVerified;
    final reshapingStatus = iosMount != null
        ? observation?.reshapingStatus
        : null;

    String? layerSummary;
    if (iosMount != null) {
      final layer = observation?.layer;
      final reshaping =
          reshapingStatus != null &&
              reshapingStatus != IosReshapingStatus.notApplicable
          ? ' · 动态重塑 ${reshapingStatus.label}'
          : '';
      layerSummary = layer != null
          ? 'iOS 原生${DiagnosticsSanitizer.sanitize(layer.report)}$reshaping'
          : 'iOS 原生图层证据未确认$reshaping';
    } else if (windowsOutput != null) {
      layerSummary =
          'Windows D3D11 交换链 · 渲染目标 ${windowsOutput.target ?? '未确认'}';
    } else if (system != null) {
      layerSummary =
          'AVPlayerLayer 条目就绪 ${_reportFlag(system.state.itemReady)} · '
          '图层可显示 ${_reportFlag(system.state.layerReady)}'
          '（实际色彩未确认）';
    } else if (backend.isMpv) {
      layerSummary = 'Flutter 纹理（无原生合成色域证据）';
    }

    final displaySummary = _reportDisplaySummary();
    final displayHeadroom = _reportDisplayHeadroom(
      backend,
      mount: iosMount,
    );
    final bounds = bound && backend == playbackBackend
        ? backendBounds
        : BackendFeatureBounds.resolve(
            backend: backend,
            audioOnly: onlyPlayAudio.value,
            hdrActive: backend == PlaybackBackend.iosMpvEdr
                ? !(boundOutput != null &&
                    boundOutput.safeOutput &&
                    boundOutput.confirmed == ConfirmedOutput.sdr)
                : (boundOutput?.hdrConfirmed == true),
            audioNormalizationEnabled:
                Platform.isAndroid && enableAudioNormalization,
          );
    final capabilitySummary = _reportCapabilitySummary(bounds);
    final restrictedCapabilities = _reportRestrictedCapabilities(
      bounds,
      backend,
      verification: verification,
    );
    final pipActive =
        isPipMode ||
        isIosPipActive ||
        system?.state.pipActive == true;
    final pipHolding = isIosPipHolding;
    final pipSummary = _reportPipSummary(backend, verification: verification);

    final evidenceSources = <String>[];
    if (bound && _videoPlayerController != null) {
      evidenceSources.add(
        'mpv 当前属性（video-params / video-out-params / hwdec-current / target）',
      );
    }
    if (iosMount != null) {
      evidenceSources.add('iOS 原生图层与当前帧评估');
    }
    if (windowsOutput != null) {
      evidenceSources.add('Windows DXGI 显示查询与 gpu-next 渲染结果');
    }
    if (system != null) {
      evidenceSources.add('AVPlayerItem/图层就绪状态（不提供输出色彩证明）');
    }
    if (selection?.metadata != null) {
      evidenceSources.add('轨道初始化段元数据');
    }
    if (source != null) {
      evidenceSources.add(
        source is FileSource ? '本地文件信息（不含路径）' : '在线流信息（不含地址）',
      );
    }
    if (evidenceSources.isEmpty) evidenceSources.add('尚无可确认输出证据');

    final unconfirmed = <String>[];
    void addUnconfirmed(String value) {
      if (!unconfirmed.contains(value)) unconfirmed.add(value);
    }

    if (selection == null || video == null) addUnconfirmed('实际轨道');
    if (boundOutput == null) {
      addUnconfirmed('实际输出阶段与画面证据');
    } else {
      if (!boundOutput.safeOutput ||
          boundOutput.confirmed == ConfirmedOutput.unknown) {
        addUnconfirmed('已确认输出');
      }
      if (boundOutput.hdrConfirmed == null) addUnconfirmed('HDR 输出确认');
      if (!onlyPlayAudio.value &&
          backend != PlaybackBackend.none &&
          boundOutput.framePresented != true) {
        addUnconfirmed('已呈现帧');
      }
      if (sourceColor == null) addUnconfirmed('源色彩证据');
      if (filterColor == null) addUnconfirmed('滤镜后色彩证据');
      if (targetColor == null) addUnconfirmed('目标色彩证据');
      if (!onlyPlayAudio.value &&
          backend != PlaybackBackend.none &&
          decoderText == null) {
        addUnconfirmed('实际解码器');
      }
      if (layerSummary == null) addUnconfirmed('图层证据');
    }
    if (dolbyVisionReport == true && meta == null) {
      addUnconfirmed('杜比视界完整配置与逐帧 RPU 证据');
    }
    if (dolbyVisionReport == true &&
        effectiveMode != null &&
        !effectiveMode.useBaseLayer &&
        boundOutput?.reshapingVerified != true) {
      addUnconfirmed('杜比视界动态元数据应用');
    }
    if (backend.isAvPlayer) {
      addUnconfirmed(dolbyVisionReport == true
          ? '系统播放实际动态范围与原生杜比视界生效'
          : '系统播放实际显示动态范围');
    }
    if (plannedMode != null && activeMode == null) {
      addUnconfirmed('候选杜比视界处理是否生效');
    }
    if (displaySummary == '未确认') addUnconfirmed('显示能力');
    if (displayHeadroom == '未确认') addUnconfirmed('显示余量');
    if (openDurationMs == null) addUnconfirmed('单次打开耗时');
    if (finalCandidateLabel == null || finalCandidateLabel.isEmpty) {
      addUnconfirmed('最终候选');
    }

    final notes = <String>[
      '仅按已取得证据记录，没有数据的字段标为未确认',
      if (verification) '受控验证结果不代表已验证，不写入正式能力',
      if (backend == PlaybackBackend.avPlayerFormal)
        dolbyVisionReport == true
            ? '系统播放就绪不代表原生杜比视界生效'
            : '条目和图层就绪，实际显示动态范围待真机验证',
      if (dolbyVisionReport == true) 'DV 配置声明不等于逐帧动态元数据已应用',
      if (plannedMode != null && activeMode != null && activeMode != plannedMode)
        '当前输出已从 ${plannedMode.label} 切换为 ${activeMode.label}',
      if (source is FileSource) '本地播放不包含任何地址或路径',
      if (onlyPlayAudio.value) '纯音频模式不创建视频图层',
      if (openDurationMs != null)
        '打开耗时使用单调时钟，在打开成功或失败时冻结，不包含播放时长',
      if (failedAttempts.isNotEmpty) '失败尝试仅包含枚举、受限脱敏文本和尝试编号',
    ];

    return PlaybackReport(
      sessionId: reportContext?.sessionId ?? _session,
      attemptNumber: reportAttempt,
      backend: backend,
      outputKind: boundOutput?.output ?? _reportOutputKind,
      outputStage: boundOutput?.stage,
      verification: verification,
      localPlayback: localPlayback,
      live: isLive,
      audioOnly: onlyPlayAudio.value,
      verificationInputLabel: _reportInputLabel,
      requestedQuality: requestedQuality,
      actualQuality: actualQuality,
      actualCodec: actualCodec,
      sourceFormat: sourceFormat,
      container: container,
      sourceEvidence: sourceEvidence,
      dolbyVision: dolbyVisionReport,
      dolbyProfileLabel: dvMeta?.dolbyVisionProfileLabel,
      dolbyLevel: dvMeta?.dvLevel,
      dolbyCompatibility: compatibility,
      dolbyBaseLayer: baseLayer,
      dvConfigSummary: dvConfig,
      transferLabel: transferLabel,
      sourceBitDepth: sourceBitDepth,
      colorProcessing: colorProcessing,
      dynamicMetadataStatus: dynamicMetadataStatus,
      confirmedOutput: confirmedOutput,
      outputConfirmed: outputConfirmed,
      hdrConfirmed: hdrConfirmed,
      sourceColor: sourceColor,
      filterColor: filterColor,
      targetColor: targetColor,
      decoder: decoderText,
      layerSummary: layerSummary,
      framePresented: framePresented,
      reshapingVerified: reshapingVerified,
      displaySummary: displaySummary,
      displayHeadroom: displayHeadroom,
      failureSummary: failureSummary,
      finalCandidateLabel: finalCandidateLabel,
      openDurationMs: openDurationMs,
      failedAttempts: List.unmodifiable(failedAttempts),
      fallbackReasons: List.unmodifiable(fallbackReasons),
      unconfirmedItems: unconfirmed,
      pipSummary: pipSummary,
      pipActive: pipActive,
      pipHolding: pipHolding,
      restrictedCapabilities: restrictedCapabilities,
      capabilitySummary: capabilitySummary,
      evidenceSources: evidenceSources,
      decisionLines: List.unmodifiable(_reportDecisionLines),
      notes: notes,
    );
  }

  String? get dynamicRangeReport {
    if (_systemReport case final report?) {
      return '$report\n${backendBounds.report}';
    }
    final player = _videoPlayerController;
    if (player == null || onlyPlayAudio.value) return null;
    if (iosDisplay case final monitor?) {
      final observation = _iosMount?.observation;
      final selected = dataSource.selection;
      final mode = _activeDolbyMode;
      return [
        monitor.value.report,
        if (selected != null) ...[
          '会话 $_session · 请求 ${selected.requested} → 实际 ${selected.video.id}',
          ...selected.diagnostics,
          if (mode != null)
            '${mode.label}'
                '${mode.useBaseLayer ? ' · 未应用动态元数据' : ' · 杜比视界动态映射（需帧证据）'}',
          if (_dolbyFallbackReason != null) '回退原因 $_dolbyFallbackReason',
        ],
        if (observation != null) observation.report,
        backendBounds.report,
      ].join('\n');
    }
    if (!Platform.isWindows) return null;
    final source = dataSource;
    if (source.selection == null) return null;
    final selected = source.selection!;
    String property(String key) {
      final value = player.getProperty(key);
      return value.isEmpty ? '未确认' : value;
    }

    final controller = _videoController;
    final output = controller is WindowsOutput ? controller : null;
    final mode = output?.mode;
    return [
      '会话 $_session · 请求 ${selected.requested} → 实际 ${selected.video.id}',
      ...selected.diagnostics,
      '输入 ${property('video-params/primaries')} / ${property('video-params/gamma')}',
      if (mode != null)
        '${mode.label} · ${output!.reshapingVerified
            ? "已验证 RPU 重塑"
            : mode.useBaseLayer
            ? "未应用动态元数据"
            : "重塑待确认"}',
      if (mode != null)
        '滤镜后 ${property('video-out-params/gamma')} / ${property('video-out-params/colormatrix')}',
      '渲染 ${property('current-vo')} · '
          '${_reportDecoderLabel(player.getProperty('hwdec-current')) ?? '未确认'}',
      if (output != null) ...[
        'DXGI ${output.display['colorSpace'] ?? "未知"} · ${output.display['bitsPerColor'] ?? "?"} bpc',
        'D3D11 → ${output.target ?? "待确认"} · ${property('video-target-params/primaries')} / ${property('video-target-params/gamma')}',
      ] else if (controller is IosSdrOutput)
        'Swift libmpv · AVSampleBufferDisplayLayer · SDR 输出'
      else
        'Flutter 纹理 · SDR 输出',
      backendBounds.report,
    ].join('\n');
  }

  /// Controlled verification through AVPlayer/AVPlayerLayer. Used by the P8
  /// local single-file sample and the P9 converted online dual-track input.
  /// No mpv instance is created. Success follows the P6 contract: [onInit]
  /// only after the item is ready and the layer has a displayable frame.
  /// Nothing here claims native DV.
  Future<void> openSystemVerification(
    SystemPlaybackInput input, {
    required Object videoOwner,
    required String diagnostics,
    Duration? start,
    bool autoplay = true,
    VoidCallback? onInit,
    void Function(String reason)? onFailure,
    // The page's own request validity. When it lapses the open fails and
    // this session releases what it created, so a stale sample never plays.
    bool Function()? isWanted,
  }) async {
    if (!Platform.isIOS) {
      await _disposeSystemInput(input);
      return;
    }
    final session = ++_session;
    _discardIosReturn();
    _iosReopen = null;
    _resetIosPrerollTracking();
    final previousSelection = _reportSelection;
    final previousSource = _reportDataSource;
    final carryOnline =
        !input.isLocalVerification && input is RegisteredManifestSystemInput;
    _resetPlaybackReport(
      context: PlaybackReportContext(
        sessionId: session,
        requestedQuality: carryOnline ? previousSelection?.requested : null,
      ),
      external: false,
      outputKind: VideoOutputKind.avPlayerLayer,
      backend: PlaybackBackend.avPlayerVerification,
    );
    if (carryOnline) {
      // 在线双轨受控验证沿用当前所选轨道；本地样片不保留上一会话标签。
      _reportSelection = previousSelection;
      _reportDataSource = previousSource;
      if (previousSelection != null) {
        _appendReportDecisionLines(previousSelection.diagnostics);
      }
    }
    _reportAttemptedBackend = PlaybackBackend.avPlayerVerification;
    _reportLocalVerification = input.isLocalVerification;
    _reportInputLabel = input is LocalSystemInput
        ? '本地单文件'
        : input is RegisteredManifestSystemInput
        ? (input.isLocalVerification ? '本地清单' : '在线双轨受控验证')
        : '受控验证输入';
    _appendReportDecisionLines([diagnostics]);
    _openingOwner = videoOwner;
    _iosMount?.cancel();
    _abandonSystem();
    _removeListeners();
    _stopWakeLockTimer();
    final previous = _pendingOpen;
    final done = Completer<void>();
    _pendingOpen = done.future;
    bool current() => _playerCount > 0 && _session == session;
    void checkWanted() {
      if (isWanted?.call() == false) {
        throw StateError(
          input.isLocalVerification ? '本地验证请求已失效' : '验证请求已失效',
        );
      }
    }

    var adopted = false;
    try {
      await previous;
      if (!current()) return;
      checkWanted();
      _processing = true;
      if (_videoPlayerController?.state.playing == true) {
        await pause(notify: false);
      }
      if (!current()) return;
      checkWanted();
      // Never keep mpv open next to AVPlayer: that would play audio twice.
      await _releaseOutput();
      if (!current()) return;
      _outputFailure = null;
      _playbackStarted = false;
      _openedSeek = null;
      _activeDolbyMode = null;
      _dolbyFallbackReason = null;
      _reportInputLabel = input is LocalSystemInput
          ? '本地单文件'
          : input is RegisteredManifestSystemInput
          ? (input.isLocalVerification ? '本地清单' : '在线双轨受控验证')
          : '受控验证输入';
      _reportLocalVerification = input.isLocalVerification;
      _appendReportDecisionLines([diagnostics]);
      _autoPlay = autoplay;
      isLive = false;
      dataStatus.value = DataStatus.loading;
      await _openSystem(
        input,
        start,
        videoOwner,
        diagnostics,
        () => current() && isWanted?.call() != false,
        onFailure,
        onAdopted: () => adopted = true,
      );
      if (!current()) return;
      checkWanted();
      dataStatus.value = .loaded;
      _initVideoFit();
      await _syncSystemFit();
      if (playbackSpeed != 1) await setPlaybackSpeed(playbackSpeed);
      if (!current()) return;
      checkWanted();
      _throwIfSystemFailed();
      if (autoplay) await play();
      if (!current()) return;
      checkWanted();
      // Errors raised while `_processing` were not handled by the event
      // handler; they must fail the open instead of reaching onInit.
      _throwIfSystemFailed();
      _markReportAttemptInitialized();
      onInit?.call();
    } catch (err) {
      if (!current()) return;
      final rawReason = err is StateError
          ? err.message
          : err is TimeoutException
          ? (err.message ?? '系统播放器打开超时')
          : (err is PlatformException && err.message?.isNotEmpty == true)
          ? err.message!
          : '系统播放器初始化失败';
      final cleanedReason = _reportCleanLine(rawReason);
      final reason = cleanedReason.isEmpty ? '系统播放器初始化失败' : cleanedReason;
      _outputFailure = reason;
      _recordPlaybackFailure(
        reason,
        failure: _classifyRecoveryFailure(err, reason),
      );
      await _releaseOutput();
      if (!current()) return;
      dataStatus.value = DataStatus.error;
      onFailure?.call(reason);
      if (kDebugMode) debugPrint('AVPlayer $session: $reason');
    } finally {
      if (!adopted) await _disposeSystemInput(input);
      if (_session == session) _openingOwner = null;
      _processing = false;
      done.complete();
    }
  }

  /// Releases an input that was never adopted by a system session. The
  /// input's dispose is idempotent, and a slow cleanup must not throw out of
  /// a cancelled verification request.
  Future<void> _disposeSystemInput(SystemPlaybackInput input) async {
    try {
      await input.dispose();
    } on Object {
      // The page already has a recovery path for a failed verification.
    }
  }

  Future<void> _openSystem(
    SystemPlaybackInput input,
    Duration? start,
    Object owner,
    String diagnostics,
    bool Function() current,
    void Function(String reason)? onFailure, {
    VoidCallback? onAdopted,
    bool verification = true,
    void Function(String reason, RecoveryFailure failure)? onRecoveryFailure,
  }) async {
    assert(_videoPlayerController == null && _system == null);
    isBuffering.value = false;
    playerStatus = .paused;
    _completionReported = false;
    _completedHeartBeatSent = false;
    _heartDuration = 0;
    danmakuController?.clear();
    final system = _system = SystemPlayerSession.create(input, owner);
    _systemVerificationSession = verification;
    _reportOutputBound = true;
    _reportAttemptedBackend = verification || input.isLocalVerification
        ? PlaybackBackend.avPlayerVerification
        : PlaybackBackend.avPlayerFormal;
    if (verification || input.isLocalVerification) {
      _reportLocalVerification = input.isLocalVerification;
      _reportInputLabel = input is LocalSystemInput
          ? '本地单文件'
          : input is RegisteredManifestSystemInput
          ? (input.isLocalVerification ? '本地清单' : '在线双轨受控验证')
          : '受控验证输入';
    } else {
      _reportInputLabel ??= '系统播放输入';
    }
    _appendReportDecisionLines([diagnostics]);
    _observedIosSystemPipActive = false;
    _lastIosSystemPlaying = false;
    _iosSystemAutoPipArmed = false;
    _iosAutoPipTriggered = false;
    _clearIosAutoPipAttempt();
    onAdopted?.call();
    _systemDiagnostics = diagnostics;
    _systemFailureSession = system;
    _systemFailureHandler = onFailure;
    _systemRecoveryHandler = onRecoveryFailure;
    _systemFailureRecovery = null;
    bool active() => current() && identical(system, _system);
    _systemSubscription = system.changes.listen((name) {
      if (active()) _onSystemEvent(system, name, active);
    });
    outputEpoch.value++;
    await system.open(start: start);
    if (!active()) throw StateError('打开已取消');
    _iosMetrics?.frame(IosFramePoint.avLayer);
    if (Platform.isIOS &&
        !verification &&
        !system.input.isLocalVerification) {
      unawaited(system.queryPipState());
    }
    await system.setVolume(
      backendBounds.clampGain(
        PlatformUtils.isDesktop ? volume.value :
            (IosPlayerOptions.current.enabled ? Pref.playerVolume / 100 : 1.0),
      ),
    );
    if (!active()) throw StateError('打开已取消');
    _systemEvidence = await system.evidence();
    if (!active()) throw StateError('打开已取消');
    _throwIfSystemFailed();
    updateDuration(system.state.duration);
    position.value = system.state.position.inSeconds;
    buffered.value = system.state.buffer.inSeconds;
    width = system.state.width > 0 ? system.state.width : width;
    height = system.state.height > 0 ? system.state.height : height;
    if (!isVerificationSession) {
      for (final element in _positionListeners.toList()) {
        element(system.state.position);
      }
    }
    outputEpoch.value++;
  }

  void _throwIfSystemFailed() {
    final system = _system;
    if (system == null || system.released) {
      throw StateError('打开已取消');
    }
    if (system.state.error case final error?) throw StateError(error);
  }

  Future<void> _syncSystemFit() async {
    final system = _system;
    if (system == null) return;
    // AVPlayerLayer has three gravities; other fits fall back to contain.
    final fit = backendBounds.effectiveFit(videoFit.value);
    await system.setFit(switch (fit) {
      VideoFitType.fill => 'fill',
      VideoFitType.cover => 'cover',
      _ => 'contain',
    });
  }

  /// 同一会话只上报一次完播，避免旧回调或重复事件触发多次心跳、下一集。
  void _reportCompleted({required bool notifyPage}) {
    if (_isIosEdrPrerolling) return;
    if (_completionReported) return;
    _completionReported = true;
    if (Platform.isIOS) {
      // A background pause may acknowledge after completion and foreground
      // entry. Retire it before notifying listeners that can start the next episode.
      ++_iosIntentRevision;
      _discardIosReturn();
      _iosBackgroundPauseSession = null;
      _iosInterruptSession = null;
    }
    playerStatus = .completed;
    _startWakeLockTimer();
    for (final element in _engineStatusListeners.toList()) {
      element(.completed);
    }
    if (!notifyPage) return;
    for (final element in _statusListeners.toList()) {
      element(.completed);
    }
    makeHeartBeat(-1, type: .completed);
  }

  /// Maps AVPlayer events to the same reactive state and listeners that the
  /// mpv stream subscriptions drive.
  void _onSystemEvent(
    SystemPlayerSession system,
    String name,
    bool Function() active,
  ) {
    final state = system.state;
    // P8 本地样片和 P9 在线双轨受控验证都不能触达页面监听：否则会把样片或
    // 验证进度写进历史、发送心跳、触发下一集或操作原视频的弹幕字幕。
    // 正式系统播放必须保持 notifyPage 为 true。
    final notifyPage =
        !system.input.isLocalVerification &&
        !_systemVerificationSession &&
        identical(system, _system) &&
        playbackBackend != PlaybackBackend.avPlayerVerification;
    void status(PlayerStatus value) {
      for (final element in _engineStatusListeners.toList()) {
        element(value);
      }
      if (!notifyPage) return;
      for (final element in _statusListeners.toList()) {
        element(value);
      }
    }

    switch (name) {
      case 'playing':
        final playing = state.playing;
        if (playing && state.pipActive) _iosManualPauseSession = null;
        final wasSystemPlaying = _lastIosSystemPlaying;
        _lastIosSystemPlaying = playing;
        if (playing) {
          _playbackStarted = true;
          playerStatus = .playing;
          if (visible || isIosPipActive) {
            _iosBackgroundPauseSession = null;
            _iosInterruptSession = null;
          }
          _stopWakeLockTimer();
          _updatePlaybackState();
          WakelockPlus.enable();
          if (Platform.isIOS && !_systemVerificationSession &&
              !system.input.isLocalVerification) {
            if (_isAutoEnterPip && _isCurrVideoPage) {
              _iosSystemAutoPipArmed = true;
            }
            unawaited(audioSessionHandler?.setActive(true) ?? Future.value());
          }
          status(.playing);
          if (notifyPage) {
            final seconds = state.position.inSeconds;
            if (seconds != 0) makeHeartBeat(seconds, type: .status);
          }
        } else {
          if (Platform.isIOS) {
            _iosSystemAutoPipArmed = false;
            // 通话中断期间用户在画中画里再次暂停时，清除待恢复意图。
            if (wasSystemPlaying && playerStatus.isPlaying) {
              _iosInterruptSession = null;
            }
          }
          if (!playerStatus.isCompleted) {
            playerStatus = .paused;
            _startWakeLockTimer();
            status(.paused);
          }
        }
      case 'completed':
        _iosSystemAutoPipArmed = false;
        _reportCompleted(notifyPage: notifyPage);
      case 'position':
        // The progress bar and time label read [position] directly.
        position.value = state.position.inSeconds;
        _iosReturn?.remember(state.position);
        if (!notifyPage) return;
        for (final element in _positionListeners.toList()) {
          element(state.position);
        }
        if (state.playing) {
          makeHeartBeat(state.position.inSeconds);
        }
      case 'duration':
        updateDuration(state.duration);
      case 'buffer':
        buffered.value = state.buffer.inSeconds;
      case 'buffering':
        isBuffering.value = state.buffering;
        _updatePlaybackState();
      case 'size':
        if (state.width > 0) width = state.width;
        if (state.height > 0) height = state.height;
      case 'layer' || 'tracks':
        outputEpoch.value++;
      case 'pip':
        _onSystemPipEvent(system);
      case 'pipError':
        _onSystemPipError(system);
      case 'pipRestore':
        final requestId = state.pipRestoreRequestId;
        if (requestId != null) {
          unawaited(_handleSystemPipRestore(system, requestId));
        }
      case 'error':
        final cleanedError = _reportCleanLine(state.error);
        final reason = cleanedError.isEmpty ? '系统播放器错误' : cleanedError;
        // During open the awaiting caller reports the failure itself.
        if (_processing || _deferIosReturnFailure()) return;
        _outputFailure = reason;
        final failure = identical(system, _systemFailureSession)
            ? _systemFailureHandler
            : null;
        final recovery = identical(system, _systemFailureSession)
            ? _systemRecoveryHandler
            : null;
        _systemFailureRecovery = _classifyRecoveryFailure(
          null,
          reason,
          kind: state.failureKind,
          statusCode: state.failureStatusCode,
        );
        _recordPlaybackFailure(
          reason,
          failure: _systemFailureRecovery,
          kind: state.failureKind,
          statusCode: state.failureStatusCode,
        );
        if (failure != null || recovery != null) {
          unawaited(
            _handleSystemFailure(system, failure, recovery, reason),
          );
        } else {
          SmartDialog.showToast(reason);
          unawaited(stopHdrOutput());
        }
    }
  }

  void _onSystemPipEvent(SystemPlayerSession system) {
    if (!identical(system, _system)) return;
    if (_systemVerificationSession || system.input.isLocalVerification) {
      _observedIosSystemPipActive = false;
      return;
    }
    final wasActive = _observedIosSystemPipActive;
    final active = system.state.pipActive;
    _observedIosSystemPipActive = active;
    if (active || system.state.pipRequested) {
      _clearIosAutoPipAttempt();
    }
    if (active) {
      _discardIosReturn();
      _iosSystemAutoPipArmed = false;
      _iosEdrAutoPipArmed = false;
    }
    outputEpoch.value++;
    if (wasActive && !active) {
      unawaited(
        _handleIosSystemPipStopped(system, closed: system.state.pipClosed),
      );
      return;
    }
    if (visible && !isIosPipHolding && system.state.pipState == 'idle' &&
        _iosReturn?.takePipFallback() == true) {
      unawaited(_handleIosResumed());
      return;
    }
    if (!active &&
        system.state.pipState == 'idle' &&
        (_iosAutoPipAttempting || (_iosAutoPipTriggered && !visible))) {
      _clearIosAutoPipAttempt();
      if (!visible && !isIosPipHolding && !continuePlayInBackground.value) {
        unawaited(_pauseForIosBackgroundIfNeeded());
      }
    }
  }

  void _onSystemPipError(SystemPlayerSession system) {
    if (!identical(system, _system)) return;
    _clearIosAutoPipAttempt();
    if (_systemVerificationSession || system.input.isLocalVerification) return;
    final cleanedMessage = _reportCleanLine(
      system.state.lastPipErrorMessage,
    );
    final message = cleanedMessage.isEmpty ? '画中画启动失败' : cleanedMessage;
    if (visible) {
      SmartDialog.showToast(message);
    }
    if (!visible && !isIosPipHolding && !continuePlayInBackground.value) {
      unawaited(_pauseForIosBackgroundIfNeeded());
    }
  }

  Future<void> _handleSystemPipRestore(
    SystemPlayerSession system,
    int requestId,
  ) async {
    if (!Platform.isIOS || !identical(system, _system) || system.released) {
      return;
    }
    if (system.state.pipRestoreRequestId != requestId) return;
    final handler = _iosPipRestoreHandler;
    var restored = false;
    if (handler != null) {
      try {
        restored = await handler(system, requestId);
      } on Object {
        restored = false;
      }
    }
    if (!identical(system, _system) || system.released) return;
    if (system.state.pipRestoreRequestId != requestId) return;
    await system.confirmPipRestore(requestId, restored: restored);
  }

  Future<void> _handleIosSystemPipStopped(
    SystemPlayerSession system, {
    required bool closed,
  }) async {
    if (!identical(system, _system) || system.released) return;
    _iosAutoPipTriggered = false;
    _clearIosAutoPipAttempt();
    if (iosDisplay case final monitor?) {
      unawaited(monitor.refresh(force: true).then<void>((_) {}));
    }
    if (_systemVerificationSession || system.input.isLocalVerification) {
      return;
    }
    final session = _session;
    final allowBackground = continuePlayInBackground.value;
    final playingNow = enginePlaying || playerStatus.isPlaying;
    final wasPlaying = _lastIosSystemPlaying || playingNow;
    final interrupted = _iosAudioInterrupted || _iosInterruptSession != null;
    // 恢复请求仍在等待确认时，旧 didStop 不能按成功恢复处理。
    final restorePending = system.state.pipRestoreRequestId != null;
    final notRestored = closed || restorePending;

    Future<void> stopWithoutResume({required bool keepInterrupt}) async {
      if (session != _session) return;
      _iosBackgroundPauseSession = null;
      if (!keepInterrupt) {
        _iosInterruptSession = null;
      }
      if (enginePlaying || playerStatus.isPlaying) {
        await pause(isInterrupt: keepInterrupt);
      }
    }

    if (!visible && !allowBackground) {
      // 后台结束画中画且未允许后台播放：无论是否恢复失败都不可出声。
      await stopWithoutResume(keepInterrupt: false);
      return;
    }
    if (!_isCurrVideoPage) {
      await stopWithoutResume(keepInterrupt: interrupted && !notRestored);
      return;
    }
    if (interrupted) {
      // 通话等音频中断期间不因画中画结束抢播；只有成功退出才保留中断恢复意图。
      if (notRestored) {
        await stopWithoutResume(keepInterrupt: false);
      } else if (enginePlaying || playerStatus.isPlaying) {
        await pause(isInterrupt: true);
      }
      return;
    }
    if (notRestored && !(!visible && allowBackground)) {
      // 恢复被拒绝、超时或前台关闭：不自动出声，也不保留旧恢复凭据。
      await stopWithoutResume(keepInterrupt: false);
      return;
    }
    if (_processing) return;
    if (wasPlaying) {
      unawaited(audioSessionHandler?.setActive(true) ?? Future.value());
      if (!enginePlaying) {
        await play();
      }
    } else if (enginePlaying || playerStatus.isPlaying) {
      await pause();
    }
    if (session != _session ||
        !identical(system, _system) ||
        system.released) {
      return;
    }
    if (_isAutoEnterPip &&
        _isCurrVideoPage &&
        !isVerificationSession &&
        !isLocalVerification &&
        (enginePlaying || playerStatus.isPlaying)) {
      if (playbackBackend == PlaybackBackend.avPlayerFormal) {
        _iosSystemAutoPipArmed = true;
      } else if (playbackBackend == PlaybackBackend.iosMpvEdr) {
        _iosEdrAutoPipArmed = true;
      }
    }
  }

  /// 运行期错误先停止并释放当前系统会话；若期间没有被其他打开或关闭
  /// 取代，再通知发起验证或正常恢复流程的页面一次，避免重复提示、释放
  /// 或恢复播放。
  Future<void> _handleSystemFailure(
    SystemPlayerSession system,
    void Function(String reason)? onFailure,
    void Function(String reason, RecoveryFailure failure)? onRecovery,
    String reason,
  ) async {
    if (!identical(system, _systemFailureSession)) return;
    _systemFailureSession = null;
    _systemFailureHandler = null;
    _systemRecoveryHandler = null;
    final recovery =
        _systemFailureRecovery ??
        _classifyRecoveryFailure(
          null,
          reason,
          kind: system.state.failureKind,
          statusCode: system.state.failureStatusCode,
        );
    _systemFailureRecovery = null;
    _rememberRecoveryPlaybackState(
      position: system.state.position,
      playing:
          system.state.playing ||
          playerStatus.isPlaying ||
          _wantsPlaybackContinue,
    );
    final before = _session;
    await stopHdrOutput();
    if (_session != before + 1 || _playerCount <= 0) return;
    if (onRecovery != null) {
      onRecovery(reason, recovery);
    } else {
      onFailure?.call(reason);
    }
  }

  List<SystemAudioTrack> get systemAudioTracks =>
      _system?.state.audioTracks ?? const [];

  Future<void> selectSystemAudio(int index) async {
    final system = _system;
    if (system == null) return;
    if (!await system.selectAudio(index) && identical(system, _system)) {
      SmartDialog.showToast('切换音轨失败');
    }
  }

  String? get _systemReport {
    final system = _system;
    if (system == null) return null;
    String flag(Object? v) => v == true ? '是' : v == false ? '否' : '未知';
    final e = _systemEvidence;
    final codecs = e['codecs'] is List ? (e['codecs'] as List).join('/') : '未知';
    final mode = !_systemVerificationSession
        ? '在线点播系统播放'
        : system.input is LocalSystemInput
        ? '本地文件受控验证'
        : system.input is RegisteredManifestSystemInput
        ? '在线双轨受控验证'
        : '受控验证';
    return [
      if (iosDisplay case final monitor?) monitor.value.report,
      '会话 $_session · AVPlayer $mode · ${system.input.label}',
      ?_systemDiagnostics,
      'AVPlayerItem 就绪 ${flag(system.state.itemReady)} · 图层可显示 ${flag(system.state.layerReady)}',
      '编码 $codecs · DV 编码 ${flag(e['dolbyVisionCodec'])} · 含 HDR 视频 ${flag(e['hdrCharacteristic'])}',
      'AVPlayer HDR 资格 ${flag(e['eligibleForHDR'])}',
      '实际显示动态范围 未确认',
    ].join('\n');
  }

  Future<void> stopHdrOutput() async {
    if (!nativeHdr) return;
    final session = ++_session;
    await _queueClose();
    if (_session == session && _playerCount > 0) {
      dataStatus.value = DataStatus.error;
    }
  }

  Future<void> _queueClose() {
    _discardIosReturn();
    _iosReopen = null;
    _openingOwner = null;
    _resetIosPrerollTracking();
    _iosMount?.cancel();
    _abandonSystem();
    _removeListeners();
    _stopWakeLockTimer();
    return _pendingOpen = _pendingOpen.then((_) => _releaseOutput()).catchError(
      (Object error, StackTrace stack) {
        if (kDebugMode) debugPrint('Output close failed');
      },
    );
  }

  Future<void> _releaseOutput() async {
    _resetIosPrerollTracking();
    _reportOutputBound = false;
    _removeListeners();
    _stopWakeLockTimer();
    final player = _videoPlayerController;
    final output = _videoController;
    final mount = _iosMount;
    final system = _system;
    _system = null;
    _systemEvidence = const {};
    _systemDiagnostics = null;
    _systemFailureSession = null;
    _systemFailureHandler = null;
    _systemRecoveryHandler = null;
    _systemFailureRecovery = null;
    _systemVerificationSession = false;
    _observedIosSystemPipActive = false;
    _lastIosSystemPlaying = false;
    _iosSystemAutoPipArmed = false;
    _iosEdrAutoPipArmed = false;
    _iosAutoPipTriggered = false;
    _clearIosAutoPipAttempt();
    _iosBackgroundPauseSession = null;
    _iosInterruptSession = null;
    _anime4kSuspendedForHdr = false;
    // Start releasing the native session before any other await so a replaced
    // session stops audio at once and is fully gone before a new open starts.
    final systemRelease = system?.release();
    await _systemSubscription?.cancel();
    _systemSubscription = null;
    if (playerStatus.isPlaying) {
      playerStatus = .paused;
      WakelockPlus.disable();
      audioSessionHandler?.setActive(false);
    }
    try {
      // Keep the platform view alive until the serial native queue lets go.
      await mount?.detach();
      await systemRelease;
    } finally {
      _iosMount = null;
      _videoController = null;
      _videoPlayerController = null;
      if ((output != null || mount != null || system != null) &&
          _playerCount > 0) {
        outputEpoch.value++;
      }
      if (output is WindowsOutput) {
        windowsGeometry.detach();
        await output.close();
      } else {
        if (output is IosVideoOutput) {
          iosGeometry
            ..detach()
            ..reset();
          output.dispose();
        }
        await player?.dispose();
      }
    }
  }

  // 初始化资源
  Future<void> setDataSource(
    DataSource dataSource, {
    Object? videoOwner,
    bool isLive = false,
    bool autoplay = true,
    // 初始化播放位置
    Duration? seekTo,
    // 初始化播放速度
    double speed = 1.0,
    int? width,
    int? height,
    Duration? duration,
    // 方向
    bool? isVertical,
    // 记录历史记录
    int? aid,
    String? bvid,
    int? cid,
    int? epid,
    int? seasonId,
    int? pgcType,
    VideoType? videoType,
    VoidCallback? onInit,
    Volume? volume,
    bool autoFullScreenFlag = false,
    int? rotate,
    PlaybackCapabilities? capabilities,
    DolbyPlayback? forceDolbyMode,
    VideoOutputKind? forceOutput,
    String? fallbackReason,
    PlaybackReportContext? reportContext,
    int? reportAttemptNumber,
    String? reportCandidateLabel,
    RecoveryFailure? fallbackFailure,
    PlaybackFallbackReason? fallbackCategory,
    PlaybackAttemptStage fallbackStage = PlaybackAttemptStage.startup,
    bool Function(Duration position, bool play)? onIosReopen,
  }) async {
    final session = ++_session;
    _discardIosReturn();
    _iosReopen = onIosReopen;
    _resetIosPrerollTracking();
    final existingContext = reportContext;
    final context =
        existingContext ??
        PlaybackReportContext(
          sessionId: session,
          requestedQuality: dataSource.selection?.requested,
        );
    _resetPlaybackReport(
      context: context,
      external: existingContext != null,
      attemptNumber: reportAttemptNumber,
      candidateLabel: reportCandidateLabel,
      outputKind: forceOutput,
      backend: switch (forceOutput) {
        null => null,
        final output => _playbackBackendForOutput(output),
      },
      fallbackReason: fallbackReason,
      fallbackFailure: fallbackFailure,
      fallbackCategory: fallbackCategory,
      fallbackStage: fallbackStage,
    );
    _reportDataSource = dataSource;
    _reportSelection = dataSource.selection;
    _appliedIosGain = null;
    _reportInputLabel = dataSource is FileSource
        ? '本地文件'
        : dataSource is NetworkSource
        ? (isLive ? '直播流' : '在线点播')
        : '播放源';
    _reportLocalVerification = false;
    _appendReportDecisionLines(
      dataSource.selection?.diagnostics ?? const <String>[],
    );
    if (Platform.isIOS &&
        dataSource is NetworkSource &&
        !isLive &&
        !onlyPlayAudio.value &&
        Pref.dynamicRangeMode == DynamicRangeMode.forceSdr) {
      _recordPlaybackFallback(
        PlaybackFallbackReason.userForcedSdr,
        detail: '视频动态范围策略为强制 SDR',
      );
    }
    _openingOwner = videoOwner;
    _iosMount?.cancel();
    _abandonSystem();
    _removeListeners();
    _stopWakeLockTimer();
    _retried = false;
    final previous = _pendingOpen;
    final done = Completer<void>();
    _pendingOpen = done.future;
    var native = false;
    SystemPlaybackInput? preparedSystemInput;
    bool current() => _playerCount > 0 && _session == session;
    try {
      await previous;
      if (!current()) return;
      _processing = true;
      _outputFailure = null;
      _playbackStarted = false;
      _openedSeek = seekTo;
      _activeDolbyMode = null;
      _dolbyFallbackReason = fallbackReason;
      _lastRecoveryPosition = Duration.zero;
      _lastRecoveryPlaying = false;
      final selection = dataSource.selection;
      final outputCapabilities =
          capabilities ??
          selection?.capabilities ??
          (Platform.isWindows
              ? PlaybackCapabilities.windowsDesktop
              : Platform.isIOS
              ? iosCapabilities()
              : PlaybackCapabilities.texture);
      var candidates = _constrainCandidates(
        PlaybackPolicy.candidates(
          selection,
          outputCapabilities,
          audioOnly: onlyPlayAudio.value,
          live: isLive,
        ).toList(),
        forceOutput: forceOutput,
        forceDolbyMode: forceDolbyMode,
      );
      final systemWanted = _shouldPrepareNormalSystemRoute(
        dataSource,
        selection,
        outputCapabilities,
        forceOutput: forceOutput,
        forceDolbyMode: forceDolbyMode,
      );
      final cachedSystem = dataSource is FileSource &&
          dataSource.allowSystemRoute && !dataSource.isMp4 &&
          dataSource.audioSource?.isNotEmpty == true &&
          IosPlayerOptions.current.preferCachedHdr &&
          !isLive && allowIosSystemHdr && selection != null &&
          SystemHdr.canProbe(selection, outputCapabilities) &&
          (forceOutput == null || forceOutput == VideoOutputKind.avPlayerLayer);
      final nativePreview =
          cachedSystem || systemWanted ||
          candidates.any((e) => e.output != VideoOutputKind.texture);
      native = nativePreview;
      this.isLive = isLive;
      if (IosPlayerOptions.current.nativeGeometry) {
        iosRotation.value = rotate ?? 0;
      }
      _videoType = videoType ?? VideoType.ugc;
      this.width = width;
      this.height = height;
      this.dataSource = dataSource;
      _autoPlay = autoplay;
      // 初始化数据加载状态
      dataStatus.value = DataStatus.loading;
      // 初始化全屏方向
      _isVertical = isVertical ?? false;
      _aid = aid;
      _bvid = bvid;
      this.cid = cid;
      _epid = epid;
      _seasonId = seasonId;
      _pgcType = pgcType;

      if (showSeekPreview) {
        _clearPreview();
      }
      cancelLongPressTimer();
      if (_videoPlayerController?.state.playing == true) {
        await pause(notify: false);
        if (current()) WakelockPlus.disable();
      }

      if (!current()) return;
      if (nativeHdr ||
          _videoPlayerController is IosMpvPlayer ||
          ((nativePreview || (candidates.isEmpty && !systemWanted)) &&
              _videoPlayerController != null)) {
        await _releaseOutput();
        if (!current()) return;
      }
      String? systemDiagnostics;
      if (cachedSystem) {
        try {
          final cached = await prepareCachedDashSystemInput(
            video: File(dataSource.videoSource),
            audio: File(dataSource.audioSource!),
            frameRate: double.tryParse(selection.video.frameRate?.trim() ?? ''),
            isCancelled: () => !current(),
            isLocalVerification: false,
          );
          preparedSystemInput = cached.input;
          if (!current()) return;
          final options = PlaybackPolicy.candidates(
            selection,
            outputCapabilities,
            systemInput: cached.input,
            enableSystemHdr: allowIosSystemHdr,
          ).toList();
          if (options.firstOrNull?.output != VideoOutputKind.avPlayerLayer) {
            throw const FormatException('离线双轨未通过系统播放格式检查');
          }
          candidates = _constrainCandidates(options, forceOutput: forceOutput);
          systemDiagnostics = '离线双轨 HDR · ${cached.videoTrack.videoRange} · '
              'BT.2020 · 10 bit\n${cached.diagnostics}';
          _reportInputLabel = cached.input.label;
        } on Object {
          final unused = preparedSystemInput;
          preparedSystemInput = null;
          if (unused != null) await _disposeSystemInput(unused);
          if (!current()) return;
          _recordPlaybackFallback(
            PlaybackFallbackReason.profileUnsupported,
            detail: '离线双轨不满足系统播放条件，保留原文件与原画质',
          );
        }
      }
      if (systemWanted) {
        final prep = await _prepareNormalSystemInput(
          dataSource as NetworkSource,
          selection!,
          outputCapabilities,
          current,
        );
        if (!current()) return;
        if (prep.cancelled) return;
        final prepared = prep.result;
        if (prepared == null) {
          _outputFailure = prep.error ?? '系统播放输入不可用';
          final failure = _classifyRecoveryFailure(
            null,
            _outputFailure!,
            kind: prep.failureKind,
            statusCode: prep.failureStatusCode,
          );
          _recordPlaybackFailure(
            _outputFailure,
            failure: failure,
            kind: prep.failureKind,
            statusCode: prep.failureStatusCode,
          );
          dataStatus.value = DataStatus.error;
          _notifyRecoveryFailure(
            dataSource,
            _outputFailure!,
            failure,
            legacyNative: false,
          );
          return;
        }
        preparedSystemInput = prepared.input;
        final mode = selection.dolbyMode;
        systemDiagnostics = [
          if (!selection.requiresHdrOutput)
            '在线双轨 SDR · AVC · BT.709 · 8 bit'
          else if (mode == null)
            '普通 HDR 系统对照 · ${prepared.videoTrack.videoRange} · BT.2020 · 10 bit'
          else
            '在线点播系统播放（精确验证矩阵允许，需真实输入）',
          prepared.diagnostics,
          '请求 ${selection.requested} → 实际 ${selection.video.id}',
          if (mode != null) '候选 ${mode.label} · 未确认原生杜比视界生效',
        ].join('\n');
        candidates = _constrainCandidates(
          PlaybackPolicy.candidates(
            selection,
            outputCapabilities,
            systemInput: prepared.input,
            enableSystemHdr: allowIosSystemHdr,
            enableSystemSdr: _allowIosSystemSdr,
            audioOnly: onlyPlayAudio.value,
            live: isLive,
          ).toList(),
          forceOutput: forceOutput,
          forceDolbyMode: forceDolbyMode,
        );
        if (!candidates.any((e) => e.output == VideoOutputKind.avPlayerLayer)) {
          await _disposeSystemInput(prepared.input);
          preparedSystemInput = null;
          if (!current()) return;
          _outputFailure = '系统播放候选未通过验证';
          _recordPlaybackFailure(
            _outputFailure,
            overrideReason: PlaybackFallbackReason.profileUnsupported,
          );
          dataStatus.value = DataStatus.error;
          _notifyRecoveryFailure(
            dataSource,
            _outputFailure!,
            RecoveryFailure.container,
            legacyNative: false,
          );
          return;
        }
      }
      if (candidates.isEmpty) {
        _outputFailure = '没有可用的视频输出';
        final emptyReason =
            selection != null &&
                (selection.dolbyMode != null ||
                    selection.requiresHdrOutput)
            ? PlaybackFallbackReason.profileUnsupported
            : PlaybackFallbackReason.sourceUnavailable;
        _recordPlaybackFailure(
          _outputFailure,
          failure: _classifyRecoveryFailure(null, _outputFailure!),
          overrideReason: emptyReason,
        );
        dataStatus.value = DataStatus.error;
        _notifyRecoveryFailure(
          dataSource,
          _outputFailure!,
          RecoveryFailure.container,
          legacyNative: true,
        );
        return;
      }
      final candidate = candidates.firstOrNull!;
      native = candidate.output != VideoOutputKind.texture;
      var currentCandidate = candidate;
      var candidateAttempt = 0;
      while (true) {
        final attemptCandidate = currentCandidate;
        final attemptBackend = _playbackBackendForOutput(
          attemptCandidate.output,
        );
        if (candidateAttempt == 0) {
          _reportContext?.updateActiveAttempt(
            backend: attemptBackend,
            outputKind: attemptCandidate.output,
            candidateLabel: _reportCandidateLabel,
          );
        } else {
          _reportAttempt =
              _reportContext?.beginAttempt(
                backend: attemptBackend,
                outputKind: attemptCandidate.output,
                candidateLabel: _reportCandidateLabel,
              ) ??
              (_reportAttempt + 1);
        }
        candidateAttempt++;
        _reportOutputKind = attemptCandidate.output;
        _reportPlannedDolbyMode = attemptCandidate.dolbyMode;
        _reportAttemptedBackend = attemptBackend;
        try {
          if (attemptCandidate.output == VideoOutputKind.avPlayerLayer) {
            if (videoOwner == null) throw StateError('Missing video page');
            final input = preparedSystemInput;
            if (input == null) throw StateError('缺少系统播放输入');
            preparedSystemInput = null;
            await _openNormalSystemPlayback(
              input,
              dataSource,
              seekTo,
              videoOwner,
              current,
              diagnostics: systemDiagnostics ?? '在线点播系统播放',
            );
            if (!current()) return;
            _activeDolbyMode = attemptCandidate.dolbyMode;
            _dolbyFallbackReason = fallbackReason;
            final system = _system;
            if (system == null) throw StateError('系统播放器未就绪');
            updateDuration(duration ?? system.state.duration);
            position.value = buffered.value =
                seekTo?.inSeconds ?? system.state.position.inSeconds;
            dataStatus.value = .loaded;
            if (autoFullScreenFlag && autoEnterFullScreen) {
              triggerFullScreen(status: true);
            }
            _initVideoFit();
            await _syncSystemFit();
            if (!current()) return;
            if (playbackSpeed != 1) await setPlaybackSpeed(playbackSpeed);
            if (!current()) return;
            _throwIfSystemFailed();
            if (_autoPlay && _iosManualPauseSession != session) {
              if (onIosReopen != null && _iosAudioInterrupted) {
                _iosInterruptSession = session;
              } else if (onIosReopen != null && !visible &&
                  !continuePlayInBackground.value && !isIosPipHolding) {
                // The user may lock again while a replacement is opening.
                _iosBackgroundPauseSession = session;
              } else {
                await play();
                if (!current()) return;
              }
            }
            _throwIfSystemFailed();
            // 就绪只代表条目和图层可显示，不写入原生杜比视界结论。
            if (current()) {
              _markReportAttemptInitialized();
              onInit?.call();
            }
            return;
          }
          var effectiveHwdec = hwdec;
          if (attemptCandidate.output == VideoOutputKind.iosEdr) {
            if (videoOwner == null) throw StateError('Missing video page');
            var softwareRetried = false;
            while (true) {
              // 软解重试与上一次硬解共享会话编号，旧宿主的迟到通知必须丢弃。
              late final IosVideoMount attemptMount;
              attemptMount = IosVideoMount(
                videoOwner,
                session,
                (reason) {
                  if (!current() || !identical(_iosMount, attemptMount)) return;
                  if (_deferIosReturnFailure()) return;
                  _outputFailure = reason;
                  _dolbyFallbackReason = reason;
                  final failure = _classifyRecoveryFailure(null, reason);
                  _recordPlaybackFailure(reason, failure: failure);
                  _rememberRecoveryPlaybackState(
                    position: currentPosition,
                    playing: _wantsPlaybackContinue,
                  );
                  _notifyRecoveryFailure(
                    dataSource,
                    reason,
                    failure,
                    legacyNative: true,
                  );
                  if (current() && identical(_iosMount, attemptMount)) {
                    unawaited(stopHdrOutput());
                  }
                },
                onChanged: () {
                  if (!current() || !identical(_iosMount, attemptMount)) return;
                  final observed = attemptMount.observation;
                  final observedReason = observed.failure;
                  if (!observed.safe &&
                      observedReason != null &&
                      (observedReason.contains('屏幕') ||
                          observedReason.contains('显示能力') ||
                          observedReason.contains('应用回到前台'))) {
                    _recordPlaybackFallback(
                      PlaybackFallbackReason.displayChanged,
                      detail: observedReason,
                    );
                  }
                  outputEpoch.value++;
                  _scheduleShaderSync();
                },
                display: iosDisplay,
                dolbyMode: attemptCandidate.dolbyMode,
              );
              _iosMount = attemptMount;
              _iosPrerollSession = session;
              _iosPrerollOwner = _playOwner;

              outputEpoch.value++;
              await _createVideoController(
                dataSource,
                seekTo,
                volume,
                rotate,
                attemptCandidate,
                current,
                hwdec: effectiveHwdec,
              );
              if (!current()) return;
              final output = _videoController;
              if (output is! IosVideoOutput) {
                throw StateError('iOS EDR 输出未就绪');
              }
              final mount = attemptMount;
              if (!identical(_iosMount, mount)) return;
              final player = output.player;
              bool prerollAlive() =>
                  current() &&
                  _isIosEdrPrerolling &&
                  identical(_iosMount, mount) &&
                  identical(_videoPlayerController, player) &&
                  !player.disposed &&
                  mount.stage != OutputStage.detached &&
                  mount.stage != OutputStage.failed;
              final preroll = IosPreroll(
                output.player,
                isCurrent: prerollAlive,
                start: seekTo ?? Duration.zero,
                live: isLive,
                advanceLimit: const Duration(milliseconds: 2800),
              );
              bool canAdvance() =>
                  prerollAlive() &&
                  _iosPrerollPageActive &&
                  !_iosAudioInterrupted &&
                  !_iosPrerollPausedByUser;

              try {
                await mount.waitForFrame(
                  output,
                  preroll: preroll,
                  canAdvance: canAdvance,
                );
              } catch (_) {
                if (!current()) return;
                // Only a measured VideoToolbox bit-depth rejection may retry
                // once with software decoding; the retry is still fully
                // verified by waitForFrame before anything is revealed.
                final rejected = mount.hardwareBitDepthRejected;
                final usedVideoToolbox = IosHdrSurface.hwdecOption(
                  effectiveHwdec,
                ).contains('videotoolbox');
                if (rejected && usedVideoToolbox && !softwareRetried) {
                  softwareRetried = true;
                  effectiveHwdec = 'no';
                  if (_reportContext case final context?) {
                    context
                      ..recordFallback(
                        .surfaceRejected,
                        detail: 'VideoToolbox 位深不足，重试 EDR 软件解码',
                      )
                      ..lastOutputEvidence = DiagnosticsSanitizer.sanitize(
                        mount.observation.report,
                      );
                    unawaited(LoggerUtils.recordPlaybackFailure(context));
                  }
                  await _releaseOutput();
                  if (!current()) return;
                  continue;
                }
                rethrow;
              }
              if (!current()) return;
              _iosMetrics?.frame(IosFramePoint.edr);
              outputEpoch.value++;
              break;
            }
          } else {
            await _createVideoController(
              dataSource,
              seekTo,
              volume,
              rotate,
              attemptCandidate,
              current,
              hwdec: effectiveHwdec,
            );
            if (!current()) return;
          }
          if (_videoController case final WindowsOutput output) {
            final failure = await output.checkOutput(
              current,
              dolbyMode: attemptCandidate.dolbyMode,
            );
            if (!current()) return;
            if (failure != null) {
              await _releaseOutput();
              if (current()) {
                dataStatus.value = DataStatus.error;
                _outputFailure = failure;
                final failureKind = _classifyRecoveryFailure(null, failure);
                _recordPlaybackFailure(failure, failure: failureKind);
                _notifyRecoveryFailure(
                  dataSource,
                  failure,
                  failureKind,
                  legacyNative: true,
                );
              }
              return;
            }
            output.watchDisplay((reason) {
              if (current()) {
                _outputFailure = reason;
                final failureKind = _classifyRecoveryFailure(null, reason);
                _recordPlaybackFailure(reason, failure: failureKind);
                _rememberRecoveryPlaybackState(
                  position: _videoPlayerController?.state.position,
                  playing: _wantsPlaybackContinue,
                );
                _notifyRecoveryFailure(
                  dataSource,
                  reason,
                  failureKind,
                  legacyNative: true,
                );
              }
            });
          }
          // Only record an output mode after its masked evidence passed.
          final output = _videoController;
          if (output is WindowsOutput) {
            final applied = output.mode;
            if (attemptCandidate.dolbyMode != null &&
                applied != null &&
                applied != attemptCandidate.dolbyMode) {
              _recordPlaybackFallback(
                PlaybackFallbackReason.profileUnsupported,
                detail:
                    '未能应用 ${attemptCandidate.dolbyMode!.label}，'
                    '已切换为 ${applied.label}',
              );
            }
            _activeDolbyMode = applied ?? attemptCandidate.dolbyMode;
          } else {
            _activeDolbyMode = attemptCandidate.dolbyMode;
          }
          break;
        } catch (err) {
          if (!current()) return;
          if (cachedSystem && attemptCandidate.output == VideoOutputKind.avPlayerLayer &&
              candidates.length > 1 && candidates[1].output == VideoOutputKind.iosEdr) {
            _recordPlaybackFallback(
              err is TimeoutException
                  ? PlaybackFallbackReason.outputTimeout
                  : PlaybackFallbackReason.surfaceRejected,
              detail: '离线系统播放未就绪，回到相同文件的 mpv EDR 输出',
            );
            await _releaseOutput();
            if (!current()) return;
            _outputFailure = null;
            _iosMetrics?.retryOutput();
            _reportInputLabel = '离线双轨';
            currentCandidate = candidates[1];
            continue;
          }
          rethrow;
        }
      }

      updateDuration(
        duration ?? _videoPlayerController?.state.duration ?? currentDuration,
      );
      position.value = buffered.value = seekTo?.inSeconds ?? 0;

      dataStatus.value = .loaded;

      if (autoFullScreenFlag && autoEnterFullScreen) {
        triggerFullScreen(status: true);
      }

      await _initializePlayer(current);
      if (current()) {
        _markReportAttemptInitialized();
        onInit?.call();
      }
    } catch (err) {
      if (!current()) return;
      final failedSystem = _system;
      final systemFailure = failedSystem?.state.error;
      final systemFailureKind = failedSystem?.state.failureKind;
      final systemFailureCode = failedSystem?.state.failureStatusCode;
      if (native && _iosMount != null) {
        final observed = _iosMount!.observation.failure;
        _outputFailure =
            observed != null &&
                observed != '尚未确认输出' &&
                observed != '原生视频图层未绑定'
            ? observed
            : err is StateError
            ? err.message
            : err is TimeoutException
            ? (err.message ?? '原生输出初始化失败')
            : '原生输出初始化失败';
      } else if (systemFailure != null && systemFailure.isNotEmpty) {
        _outputFailure = systemFailure;
      } else if (err is StateError && err.message != 'Missing video page') {
        _outputFailure = native
            ? (err.message.isEmpty ? '原生输出初始化失败' : err.message)
            : '播放器初始化失败';
      } else if (err is TimeoutException && err.message?.isNotEmpty == true) {
        _outputFailure = err.message;
      } else {
        _outputFailure = native ? '原生输出初始化失败' : '播放器初始化失败';
      }
      final failure = _classifyRecoveryFailure(
        err,
        _outputFailure!,
        kind: systemFailureKind,
        statusCode: systemFailureCode,
      );
      _recordPlaybackFailure(
        _outputFailure,
        failure: failure,
        kind: systemFailureKind,
        statusCode: systemFailureCode,
      );
      await _releaseOutput();
      if (!current()) return;
      dataStatus.value = DataStatus.error;
      _notifyRecoveryFailure(
        dataSource,
        _outputFailure!,
        failure,
        legacyNative: native,
      );
      if (kDebugMode) {
        debugPrint('plPlayer err: ${err.runtimeType}');
      }
    } finally {
      final unusedInput = preparedSystemInput;
      preparedSystemInput = null;
      if (unusedInput != null) {
        if (!identical(_system?.input, unusedInput)) {
          await _disposeSystemInput(unusedInput);
        }
      }
      if (_session == session) _openingOwner = null;
      _processing = false;
      done.complete();
      if (current() && !visible && onIosReopen != null &&
          dataStatus.value == DataStatus.loaded) {
        _rememberIosReturn(_lastIosLifecycleState ?? AppLifecycleState.paused);
      }
      if (current() && _iosPlayIntentDeferred) {
        unawaited(_applyDeferredIosPlayIntent());
      }
    }
  }

  String? shadersDirPath;
  Future<String> get copyShadersToExternalDirectory async {
    if (shadersDirPath != null) {
      return shadersDirPath!;
    }

    return shadersDirPath = await AssetUtils.getOrCopy(
      'assets/shaders',
      Assets.mpvAnime4KShaders.followedBy(Assets.mpvAnime4KShadersLite),
      path.join(appSupportDirPath, 'anime_shaders'),
    );
  }

  late final isAnim = _pgcType == 1 || _pgcType == 4;
  late final Rx<SuperResolutionType> superResolutionType =
      (isAnim ? Pref.superResolutionType : SuperResolutionType.disable).obs;

  /// HDR 输出期间暂挂未验证的 Anime4K 时只清空运行时滤镜链，不改写用户偏好。
  bool _anime4kSuspendedForHdr = false;
  Future<void> _shaderSync = Future.value();

  bool get anime4kSuspendedForHdr => _anime4kSuspendedForHdr;

  Future<void> _applyShader(
    NativePlayer pp,
    SuperResolutionType type,
  ) async {
    try {
      switch (type) {
        case SuperResolutionType.disable:
          await pp.command(const ['change-list', 'glsl-shaders', 'clr', '']);
        case SuperResolutionType.efficiency:
          await pp.command([
            'change-list',
            'glsl-shaders',
            'set',
            PathUtils.buildShadersAbsolutePath(
              await copyShadersToExternalDirectory,
              Assets.mpvAnime4KShadersLite,
            ),
          ]);
        case SuperResolutionType.quality:
          await pp.command([
            'change-list',
            'glsl-shaders',
            'set',
            PathUtils.buildShadersAbsolutePath(
              await copyShadersToExternalDirectory,
              Assets.mpvAnime4KShaders,
            ),
          ]);
      }
    } on Object {
      // 播放器可能已在切换输出时释放；不让迟到的滤镜写入影响新会话。
    }
  }

  Future<void> setShader([SuperResolutionType? type, NativePlayer? pp]) async {
    final explicit = type != null;
    final bounds = backendBounds;
    if (type == null) {
      type = superResolutionType.value;
    } else {
      if (type != SuperResolutionType.disable && !bounds.supportsAnime4K) {
        SmartDialog.showToast(
          bounds.anime4kUnavailableReason ??
              '当前输出不支持超分辨率着色器，设置已保留',
        );
        return;
      }
      superResolutionType.value = type;
      if (isAnim && !tempPlayerConf) {
        setting.put(SettingBoxKey.superResolutionType, type.index);
      }
    }
    if (type == SuperResolutionType.disable) {
      _anime4kSuspendedForHdr = false;
      final target = pp ?? _videoPlayerController;
      if (target != null) {
        await _applyShader(target, SuperResolutionType.disable);
      }
      return;
    }
    pp ??= _videoPlayerController;
    if (bounds.suspendsAnime4KForHdr) {
      _anime4kSuspendedForHdr = true;
      if (pp != null) {
        await _applyShader(pp, SuperResolutionType.disable);
      }
      if (explicit) {
        SmartDialog.showToast(
          bounds.anime4kUnavailableReason ??
              '当前 HDR 输出暂未验证超分辨率着色器，已自动暂挂，恢复 SDR 后按原设置重新应用',
        );
      }
      return;
    }
    if (pp == null) {
      _anime4kSuspendedForHdr = false;
      if (explicit) {
        SmartDialog.showToast(
          bounds.anime4kUnavailableReason ?? '当前播放器不支持超分辨率，设置已保留',
        );
      }
      return;
    }
    if (!bounds.supportsAnime4K) {
      _anime4kSuspendedForHdr = false;
      if (explicit) {
        SmartDialog.showToast(
          bounds.anime4kUnavailableReason ?? '当前输出不支持超分辨率，设置已保留',
        );
      }
      return;
    }
    _anime4kSuspendedForHdr = false;
    await _applyShader(pp, type);
  }

  /// 根据当前输出证据暂挂或恢复 Anime4K。恢复 SDR 时重新应用用户原设置，
  /// 不修改 [superResolutionType] 与持久化偏好。
  Future<void> _syncShaderPolicy({bool notify = false}) async {
    final player = _videoPlayerController;
    if (player == null) return;
    final session = _session;
    bool active() =>
        _session == session && identical(player, _videoPlayerController);
    final bounds = backendBounds;
    final desired = superResolutionType.value;
    if (!active()) return;
    if (bounds.suspendsAnime4KForHdr && desired != SuperResolutionType.disable) {
      final newlySuspended = !_anime4kSuspendedForHdr;
      _anime4kSuspendedForHdr = true;
      await _applyShader(player, SuperResolutionType.disable);
      if (!active()) return;
      if (newlySuspended && notify) {
        SmartDialog.showToast(
          bounds.anime4kUnavailableReason ??
              '当前 HDR 输出暂未验证超分辨率着色器，已自动暂挂',
        );
      }
      return;
    }
    if (desired == SuperResolutionType.disable) {
      _anime4kSuspendedForHdr = false;
      if (!bounds.suspendsAnime4KForHdr) {
        await _applyShader(player, SuperResolutionType.disable);
      }
      return;
    }
    if (!bounds.supportsAnime4K) {
      _anime4kSuspendedForHdr = false;
      return;
    }
    final restore = _anime4kSuspendedForHdr;
    _anime4kSuspendedForHdr = false;
    if (restore || notify) {
      await _applyShader(player, desired);
    }
  }

  void _scheduleShaderSync({bool notify = false}) {
    _shaderSync = _shaderSync
        .then((_) => _syncShaderPolicy(notify: notify))
        .catchError((Object error, StackTrace stack) {
          if (kDebugMode) debugPrint('Shader sync failed');
        });
  }

  Future<Player> _initPlayer(
    MpvOutputHost host,
    bool Function() current, {
    required String? hwdec,
  }) async {
    assert(_videoPlayerController == null);
    final opt = {
      'video-sync': Pref.videoSync,
      ...host.options(hwdec),
      if (Platform.isAndroid) 'ao': Pref.audioOutput,
    };
    final autosync = Pref.autosync;
    if (autosync != '0') {
      opt['autosync'] = autosync;
    }

    final options = IosPlayerOptions.current;
    final nativeEdr =
        host.candidate.output == VideoOutputKind.iosEdr && options.useNativeMpv;
    final nativeSdr =
        host.candidate.output == VideoOutputKind.texture &&
        (isLive ? options.includeLive : options.includeSdr);
    final headless = nativeSdr && onlyPlayAudio.value;
    final configuration = PlayerConfiguration(
      vo: nativeSdr && !headless ? 'libmpv' : host.vo,
      logLevel: kDebugMode ? .warn : .error,
      options: {
        ...opt,
        if (nativeEdr) 'keepaspect': 'no',
        if (headless) ...{
          'vid': 'no',
          'audio-display': 'no',
        } else if (nativeSdr) ...{
          'hwdec': IosHdrSurface.hwdecOption(hwdec),
          'scale': 'bilinear',
          'dscale': 'bilinear',
          'dither': 'no',
          'hdr-compute-peak': 'no',
          'correct-downscaling': 'no',
          'linear-downscaling': 'no',
          'sigmoid-upscaling': 'no',
        },
      },
    );
    Player player;
    if (nativeEdr || nativeSdr) {
      try {
        player = await IosMpvPlayer.create(
          owner: _iosMount?.owner ?? _playOwner ?? this,
          configuration: configuration,
        );
      } on Object {
        if (options.strict || !current()) rethrow;
        _recordPlaybackFallback(
          PlaybackFallbackReason.surfaceRejected,
          detail: 'Swift mpv 初始化失败，保留当前音视频轨道并重试原播放器',
        );
        player = await Player.create(
          configuration: PlayerConfiguration(
            vo: host.vo,
            logLevel: configuration.logLevel,
            options: {...opt, if (nativeEdr) 'keepaspect': 'no'},
          ),
        );
      }
    } else {
      player = await Player.create(configuration: configuration);
    }

    try {
      if (!current()) throw StateError('Open superseded');
      // 优先使用限幅器。精简 iOS 依赖没有 alimiter 时使用 mpv 软件音量。
      await setVolumeCapped(
        player,
        PlatformUtils.isMobile ? Pref.playerVolume / 100 : volume.value,
      );

      assert(_videoController == null);
      if (!current()) throw StateError('Open superseded');
      _videoController = await host.bind(player, hwdec);
      if (host.candidate.output == VideoOutputKind.texture) {
        final output = _videoController;
        final metrics = _iosMetrics;
        if (output != null && metrics != null && !onlyPlayAudio.value) {
          unawaited(output.waitUntilFirstFrameRendered.then<void>((_) {
            if (current() && identical(output, _videoController)) {
              metrics.frame(output is IosSdrOutput ? IosFramePoint.sdr : IosFramePoint.texture);
            }
          }, onError: (Object _) {}));
        }
        final actual = _videoController is IosSdrOutput
            ? PlaybackBackend.iosMpvSdr : PlaybackBackend.texture;
        _reportAttemptedBackend = actual;
        _reportContext?.updateActiveAttempt(
          backend: actual,
          outputKind: host.candidate.output,
          candidateLabel: _reportCandidateLabel,
        );
      }
      _reportOutputBound = true;

      if (Platform.isAndroid) {
        // Avoid sizing the surface using mpv's idle window between media loads.
        player.setProperty('force-window', 'no');
      }

      player.setMediaHeader(
        userAgent: BrowserUa.pc,
        referer: HttpString.baseUrl,
      );

      return player;
    } catch (_) {
      await player.dispose();
      _videoController = null;
      rethrow;
    }
  }

  late final buffer = Pref.initBuffer(_playbackSpeed.value);
  late final liveBuffer = Pref.initLiveBuffer();

  // 配置播放器
  Future<void> _createVideoController(
    DataSource dataSource,
    Duration? seekTo,
    Volume? volume,
    int? rotate,
    PlaybackCandidate candidate,
    bool Function() current, {
    required String? hwdec,
  }) async {
    isBuffering.value = false;
    playerStatus = .paused;
    _completionReported = false;
    _completedHeartBeatSent = false;
    _heartDuration = 0;
    danmakuController?.clear();

    var player = _videoPlayerController;

    if (player == null) {
      final host = await MpvOutputHost.prepare(candidate, ios: _iosMount);
      if (!current()) {
        await host.abort();
        return;
      }
      try {
        player = await _initPlayer(host, current, hwdec: hwdec);
      } catch (_) {
        await host.abort();
        rethrow;
      }
      _videoPlayerController = player;
      if (!current()) {
        await _releaseOutput();
        return;
      }
      outputEpoch.value++;
      if (!onlyPlayAudio.value && isAnim && superResolutionType.value != .disable) {
        await setShader();
      }
    }

    if (!current()) return;
    _startListeners(player, current);
    final Map<String, String> extras = {
      if (dataSource is FileSource)
        'cache': 'no'
      else if (isLive)
        ...liveBuffer
      else
        ...buffer,
      if (iosViewport == null) 'video-rotate': ?rotate?.toString(),
    };

    // Never open a DV video via the texture path if audio-only mode
    // changed while an asynchronous open was pending. Known profiles need
    // verified mode metadata, and unknown/conflicting DV tracks are rejected
    // by PlaybackPolicy before reaching this point.
    final selectedTrack = dataSource.selection;
    if (selectedTrack != null &&
        (selectedTrack.dolbyMode != null ||
            TrackSelection.dolby(selectedTrack.video)) &&
        candidate.output == VideoOutputKind.texture &&
        (!onlyPlayAudio.value || dataSource.audioSource?.isNotEmpty != true)) {
      throw StateError('Missing HDR output for Dolby Vision');
    }
    String video = dataSource.videoSource;
    if (dataSource.audioSource case final audio? when (audio.isNotEmpty)) {
      if (onlyPlayAudio.value) {
        video = audio;
      } else {
        // dely_open need provide length
        video =
            ('edl://'
            '!no_chapters;'
            // '!delay_open,media_type=video;'
            '%${isFileSource ? utf8.encode(video).length : video.length}%$video;'
            '!new_stream;!no_chapters;'
            // '!delay_open,media_type=audio;'
            '%${isFileSource ? utf8.encode(audio).length : audio.length}%$audio');
      }
      audioFilterExtras(
        volume,
        map: extras,
        enabled: backendBounds.audioNormalization.supported,
      );
    }

    assert(!isLive || seekTo == null);
    if (!current()) return;
    await player.open(
      Media(
        video,
        start: seekTo,
        extras: extras.isEmpty ? null : extras,
      ),
      play: false,
    );
  }

  Future<void>? refreshPlayer() {
    if (dataSource is FileSource) {
      return null;
    }
    if (_videoPlayerController case final ctr? when (ctr.current.isNotEmpty)) {
      var media = ctr.current.last;
      if (!isLive) media = media.copyWith(start: ctr.state.position);
      return ctr.open(media, play: isLive || ctr.state.playing || _autoPlay);
    }
    return null;
  }

  // 开始播放
  Future<void> _initializePlayer(bool Function() current) async {
    if (!current()) return;
    applySubtitleDelay();
    // 设置倍速
    if (_videoPlayerController case final player?) {
      final speed = isLive ? 1.0 : playbackSpeed;
      if (player.state.rate != speed) {
        await setPlaybackSpeed(speed);
      }
    }
    if (!current()) return;
    _initVideoFit();

    // 自动播放
    if (_isIosEdrPrerolling) {
      _iosPrerollSession = null;
      _iosInterruptSession = null;
      _iosBackgroundPauseSession = null;
      if (!_autoPlay || _iosPrerollOwner != _playOwner || !_isCurrVideoPage) {
        _resetIosPrerollTracking();
        playerStatus = .paused;
      } else if (!_iosPrerollPageActive || _iosAudioInterrupted) {
        _iosPlayIntentDeferred = true;
      } else {
        _resetIosPrerollTracking();
        await (playIfExists() ?? play());
      }
    } else if (_autoPlay) {
      playIfExists();
    }
  }

  List<StreamSubscription>? _subscriptions;
  final Set<ValueChanged<Duration>> _positionListeners = {};
  final Set<ValueChanged<PlayerStatus>> _statusListeners = {};
  // Player UI controls only (play/pause button). Unlike [_statusListeners]
  // they are also told about a local verification session.
  final Set<ValueChanged<PlayerStatus>> _engineStatusListeners = {};

  Timer? _wakeLockTimer;

  void _startWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = Timer(
      const Duration(milliseconds: 500),
      _stopWakeLock,
    );
  }

  void _stopWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = null;
  }

  void _stopWakeLock() {
    WakelockPlus.disable();
    _updatePlaybackState(debugLabel: 'onVideoPaused');
  }

  void _updatePlaybackState({Duration? position, String? debugLabel}) {
    if (_playerCount == 0 || !hasEngine) return;
    if (_isIosEdrPrerolling) return;
    _updateIOSPip(position);
    // P8/P9 受控验证不更新原视频的后台通知、进度或历史。
    if (isVerificationSession) return;
    videoPlayerServiceHandler?.onUpdateState(
      playerStatus,
      isBuffering.value,
      isLive,
      position: position ?? currentPosition,
      speed: playbackSpeed,
      debugLabel: debugLabel,
    );
  }

  /// 播放事件监听
  void _startListeners(NativePlayer player, bool Function() current) {
    bool active() => current() && identical(player, _videoPlayerController);
    bool publish() => active() && !_isIosEdrPrerolling;
    assert(_subscriptions == null);
    final stream = player.stream;
    var recoveryReported = false;
    _subscriptions = [
      /// playing
      stream.playing.listen((bool playing) {
        if (!publish()) return;
        if (playing) {
          _playbackStarted = true;
          playerStatus = .playing;
          _stopWakeLockTimer();
          _updatePlaybackState();
          WakelockPlus.enable();

          if (_isAutoEnterPip) {
            if (_isCurrVideoPage) {
              enterPip(autoEnter: true);
            } else {
              _disableAutoEnterPip();
            }
          }
        } else {
          // 完播后的暂停事件不能再把状态改回暂停并重复通知页面。
          if (playerStatus.isCompleted) return;
          playerStatus = .paused;
          _startWakeLockTimer();
          _disableAutoEnterPip();
          _updateIOSPip();
        }

        final PlayerStatus value = playing ? .playing : .paused;
        for (final element in _statusListeners) {
          element(value);
        }
        for (final element in _engineStatusListeners.toList()) {
          element(value);
        }

        if (!active()) return;
        final seconds = player.state.position.inSeconds;
        if (seconds != 0) {
          makeHeartBeat(seconds, type: .status);
        }
      }),

      ///completed
      stream.completed.listen((bool completed) {
        if (!publish()) return;
        if (completed) {
          _reportCompleted(notifyPage: !isVerificationSession);
        }
      }),

      /// position
      stream.position.listen((Duration position) {
        if (!publish()) return;
        _iosReturn?.remember(position);
        final posInSeconds = position.inSeconds;

        if (posInSeconds != this.position.value) {
          if (posInSeconds == 0 && playerStatus.isPlaying) {
            _updatePlaybackState(position: position);
          }

          this.position.value = posInSeconds;

          makeHeartBeat(posInSeconds);
        }

        for (final element in _positionListeners) {
          element(position);
        }
      }),
      stream.duration.listen((Duration duration) {
        if (!publish()) return;
        updateDuration(duration);
        _updateIOSPip();
      }),
      stream.buffer.listen((Duration buffer) {
        if (!publish()) return;
        buffered.value = buffer.inSeconds;
      }),
      stream.buffering.listen((bool buffering) {
        if (!publish()) return;
        isBuffering.value = buffering;
        if (!playerStatus.isCompleted) {
          _stopWakeLockTimer();
          _updatePlaybackState();
        }
      }),
      if (kDebugMode)
        stream.log.listen(((PlayerLog log) {
          if (!active()) return;
          final level = _safeMpvLogLevel(log.level);
          if (nativeHdr) {
            debugPrint('HDR $_session 播放器日志级别 $level');
            return;
          }
          if (level == 'error' || level == 'fatal') {
            Utils.reportError('mpv 播放器记录 $level 级错误日志', null);
          } else {
            debugPrint('mpv 播放器日志级别 $level');
          }
        })),
      stream.error.listen((String event) {
        if (!active()) return;
        if (dataSource is FileSource &&
            event.startsWith("Failed to open file")) {
          return;
        }
        final recovery = dataSource.onRecoveryFailure;
        if (recovery != null) {
          final isNetwork =
              event.startsWith("Failed to open https://") ||
              event.startsWith("Can not open external file https://") ||
              event.startsWith("Failed to open http://") ||
              event.startsWith('tcp: ffurl_read returned ');
          final isCodec = event.startsWith('Could not open codec');
          final isContainer =
              !isNetwork &&
              !isCodec &&
              (event.startsWith("error running") ||
                  event.startsWith("Failed to open .") ||
                  event.startsWith("Cannot open") ||
                  event.startsWith("Can not open"));
          if (!isNetwork && !isCodec && !isContainer) return;
          if (recoveryReported || _deferIosReturnFailure()) return;
          recoveryReported = true;
          final expired =
              event.contains('403') ||
              event.contains('404') ||
              event.contains('410') ||
              event.contains('401');
          final reason = isNetwork
              ? (expired ? '播放地址已过期或无效' : '视频链接或网络请求失败')
              : isCodec
              ? '无法加载视频解码器'
              : '无法打开视频流或封装';
          final failure = isNetwork
              ? (expired ? RecoveryFailure.expired : RecoveryFailure.network)
              : isCodec
              ? RecoveryFailure.decode
              : RecoveryFailure.container;
          _recordPlaybackFailure(reason, failure: failure);
          _rememberRecoveryPlaybackState(
            position: currentPosition,
            playing: _wantsPlaybackContinue,
          );
          _notifyRecoveryFailure(
            dataSource,
            reason,
            failure,
            legacyNative: true,
          );
          return;
        }
        if (isLive) {
          if (event.startsWith('tcp: ffurl_read returned ') ||
              event.startsWith("Failed to open https://") ||
              event.startsWith("Can not open external file https://")) {
            _networkRetry?.cancel();
            _networkRetry = Timer(const Duration(seconds: 3), () {
              if (active()) refreshPlayer();
            });
          }
          return;
        }
        if (event.startsWith("Failed to open https://") ||
            event.startsWith("Can not open external file https://") ||
            //tcp: ffurl_read returned 0xdfb9b0bb
            //tcp: ffurl_read returned 0xffffff99
            event.startsWith('tcp: ffurl_read returned ')) {
          if (_retried || _networkRetry?.isActive == true) return;
          final session = _session;
          _networkRetry = Timer(const Duration(seconds: 3), () {
            if (_session == session &&
                identical(player, _videoPlayerController) &&
                isBuffering.value &&
                buffered.value == 0) {
              _retried = true;
              SmartDialog.showToast(
                '视频链接打开失败，重试中',
                displayTime: const Duration(milliseconds: 500),
              );
              refreshPlayer();
            }
          });
        } else if (event.startsWith('Could not open codec')) {
          SmartDialog.showToast('无法加载解码器，可能会切换至软解');
        } else if (!onlyPlayAudio.value) {
          if (event.startsWith("error running") ||
              event.startsWith("Failed to open .") ||
              event.startsWith("Cannot open") ||
              event.startsWith("Can not open")) {
            return;
          }
          if (!kDebugMode) {
            Utils.reportError('mpv 播放事件错误');
          }
          // SmartDialog.showToast('视频加载错误');
        }
      }),
    ];
  }

  /// 移除事件监听
  void _removeListeners() {
    _networkRetry?.cancel();
    _subscriptions?.forEach((e) => e.cancel());
    _subscriptions?.clear();
    _subscriptions = null;
  }

  /// 跳转至指定位置
  Future<void> seekTo(Duration position) async {
    if (_playerCount == 0) return;
    _updateIosReturnIntent(seek: position);
    final session = _session;

    _heartDuration = position.inSeconds;
    _completionReported = false;
    _completedHeartBeatSent = false;
    ++_seekGeneration;
    danmakuController?.clear();
    try {
      if (_system case final system?) {
        await system.seek(position);
        if (session != _session || _playerCount == 0) return;
        return;
      }
      await _videoPlayerController?.seek(position);
      if (session != _session) return;
      _updateIOSPip(position);
    } catch (e) {
      if (kDebugMode) debugPrint('seek failed');
    }
  }

  /// 设置倍速
  Future<void> setPlaybackSpeed(double speed) async {
    if (!speed.isFinite || speed <= 0) return;
    lastPlaybackSpeed = playbackSpeed;

    if (_system == null && speed == _videoPlayerController?.state.rate) return;

    final session = _session;
    if (_system case final system?) {
      await system.setRate(speed);
    } else {
      await _videoPlayerController?.setRate(speed);
    }
    if (session != _session || _playerCount == 0) return;
    if (!isLive) _playbackSpeed.value = speed;
    _updatePlaybackState();
    if (danmakuController != null) {
      try {
        danmakuController?.updateOption(
          danmakuController!.option.copyWith(
            duration: DanmakuOptions.danmakuDuration / speed,
            staticDuration: DanmakuOptions.danmakuStaticDuration / speed,
          ),
        );
      } catch (_) {}
    }
  }

  /// 播放视频
  Future<void> play({bool repeat = false, bool hideControls = true}) async {
    if (_playerCount == 0) return;
    if (_isIosEdrPrerolling ||
        (_iosPlayIntentDeferred &&
            (!_iosPrerollPageActive || _iosAudioInterrupted))) {
      ++_iosIntentRevision;
      _iosPrerollPausedByUser = false;
      _autoPlay = true;
      return;
    }
    if (!hasEngine) return;
    _iosManualPauseSession = null;
    _updateIosReturnIntent(play: true);
    final session = _session;
    // 播放时自动隐藏控制条
    if (hideControls) controls = false;
    // repeat为true，将从头播放
    if (repeat) {
      await seekTo(Duration.zero);
    }

    if (session != _session) return;
    final revision = ++_iosIntentRevision;
    if (_iosPlayIntentDeferred) _resetIosPrerollTracking();
    _iosInterruptSession = null;
    _iosBackgroundPauseSession = null;
    _completionReported = false;
    _completedHeartBeatSent = false;
    if (_system case final system?) {
      await system.play();
    } else {
      await _videoPlayerController?.play();
    }
    if (session != _session) return;
    if (revision != _iosIntentRevision) return;

    audioSessionHandler?.setActive(true);

    playerStatus = .playing;
  }

  /// 暂停播放
  Future<void> pause({bool notify = true, bool isInterrupt = false}) async {
    if (!isInterrupt) {
      // A lock can arrive between the user's tap and the native pause event.
      _iosManualPauseSession = _session;
      _updateIosReturnIntent(play: false);
    }
    final session = _session;
    if (_isIosEdrPrerolling || _iosPlayIntentDeferred) {
      ++_iosIntentRevision;
      if (!isInterrupt) {
        _iosPrerollPausedByUser = true;
        _autoPlay = false;
        _iosPlayIntentDeferred = false;
        _iosInterruptSession = null;
        _iosBackgroundPauseSession = null;
      }
      return;
    }
    final wasPlaying = enginePlaying || playerStatus.isPlaying;
    final revision = ++_iosIntentRevision;
    if (!isInterrupt) {
      _iosInterruptSession = null;
      _iosBackgroundPauseSession = null;
    }
    if (_system case final system?) {
      await system.pause();
    } else {
      await _videoPlayerController?.pause();
    }
    if (session != _session) return;
    if (revision != _iosIntentRevision) return;
    playerStatus = .paused;

    if (isInterrupt) {
      if (wasPlaying) _iosInterruptSession = session;
    } else {
      // 主动暂停时让出音频焦点
      audioSessionHandler?.setActive(false);
    }
  }

  bool tripling = false;

  /// A native menu can outlive the action that opened it.
  void cancelHideTask() {
    _timer?.cancel();
    _timer = null;
  }

  /// 隐藏控制条
  void hideTaskControls() {
    _timer?.cancel();
    _timer = Timer(showControlDuration, () {
      if (!isSeeking.value && !tripling && hoverDx == null) {
        controls = false;
      }
      _timer = null;
    });
  }

  void onSeekStart(int seekFrom) {
    seekPosition.value = seekFrom;
    isSeeking.value = true;
  }

  void onSeekEnd() {
    hidePreviewIfNeeded();
    hasToasted = false;
    isSeeking.value = false;
    hideTaskControls();
  }

  final RxBool volumeIndicator = false.obs;
  Timer? volumeTimer;
  bool volumeInterceptEventStream = false;

  final double maxVolume = PlatformUtils.isDesktop ? Pref.maxVolume : 1.0;

  /// Only acknowledge an applied setting on the same item. A concurrent
  /// source change must not persist an old slider event into the new video.
  Future<bool> applyIosGain(double percent) async {
    if (!IosPlayerOptions.current.separatePlayerGain || !percent.isFinite ||
        percent < 100 || percent > 300) {
      return false;
    }
    final owner = _session;
    final player = _videoPlayerController;
    final system = _system;
    if (player != null) {
      await setVolumeCapped(player, percent / 100);
    } else if (system != null && percent == 100) {
      await system.setVolume(1);
    } else {
      return false;
    }
    if (owner != _session || !identical(player, _videoPlayerController) ||
        !identical(system, _system)) {
      return false;
    }
    _appliedIosGain = percent;
    if (!tempPlayerConf) {
      await setting.put(SettingBoxKey.playerVolume, percent);
    }
    return true;
  }

  /// 设置播放器增益（百分比）。mpv 沿用原有增益范围，AVPlayer 限制在
  /// 0 至 100%，不叠加 mpv 增益或音量均衡。
  Future<void> setPlayerVolumePercent(double percent) async {
    final bounds = backendBounds;
    final limited = bounds.clampGainPercent(percent);
    final blocked = bounds.gainLimitReason(percent);
    if (_videoPlayerController case final player?) {
      if (blocked != null) SmartDialog.showToast(blocked);
      await player.setVolume(limited);
      return;
    }
    if (_system case final system?) {
      if (blocked != null) SmartDialog.showToast(blocked);
      await system.setVolume(limited / 100);
      return;
    }
    if (blocked != null) SmartDialog.showToast(blocked);
  }

  Future<void> setVolume(double volume, {bool showIndicator = true}) async {
    final bounds = backendBounds;
    final upper = PlatformUtils.isDesktop
        ? bounds.maxGainPercent / 100
        : min(1.0, bounds.maxGainPercent / 100);
    var target = volume.isFinite ? volume : 0.0;
    if (target > upper) {
      target = upper;
      if (bounds.isAvPlayer && showIndicator) {
        SmartDialog.showToast(
          bounds.gainLimitReason(volume * 100) ?? bounds.gainLimitHint,
        );
      }
    }
    if (target < 0) target = 0;
    if (showIndicator) {
      volumeIndicator.value = true;
    }
    volumeInterceptEventStream = true;
    volumeTimer?.cancel();
    volumeTimer = Timer(const Duration(milliseconds: 200), () {
      volumeIndicator.value = false;
      volumeInterceptEventStream = false;
      if (PlatformUtils.isDesktop) {
        setting.put(SettingBoxKey.desktopVolume, target.toPrecision(3));
      }
    });
    if (this.volume.value != target) {
      this.volume.value = target;
      try {
        if (_system case final system? when !IosPlayerOptions.current.separatePlayerGain) {
          // Legacy AVPlayer uses the item's volume for this gesture.
          await system.setVolume(target);
        } else if (PlatformUtils.isDesktop) {
          await setVolumeCapped(_videoPlayerController, target);
        } else {
          await Future.wait<void>([
            if (FlutterVolumeController.showSystemUI)
              FlutterVolumeController.updateShowSystemUI(false),
            FlutterVolumeController.setVolume(target),
          ]);
        }
      } catch (err) {
        if (kDebugMode) debugPrint('volume update failed');
      }
    }
  }

  /// Toggle Change the videofit accordingly
  void toggleVideoFit(VideoFitType value) {
    final blocked = backendBounds.fitBlockedReason(value);
    if (blocked != null) {
      SmartDialog.showToast(blocked);
      return;
    }
    videoFit.value = value;
    // 受控验证会话的比例只作用于当前画面，不覆盖原视频偏好。
    if (!isVerificationSession) {
      _prefFit = value;
      video.put(VideoBoxKey.cacheVideoFit, value.index);
    }
    unawaited(_syncSystemFit());
  }

  /// 读取fit
  var _prefFit = VideoFitType.values[Pref.cacheVideoFit];
  void _initVideoFit() {
    final preferred = _prefFit == VideoFitType.fill && _isVertical
        ? VideoFitType.contain
        : _prefFit;
    final effective = backendBounds.effectiveFit(preferred);
    videoFit.value = effective;
  }

  /// 设置后台播放
  void setBackgroundPlay(bool val) {
    videoPlayerServiceHandler?.enableBackgroundPlay = val;
    if (!tempPlayerConf) {
      setting.put(SettingBoxKey.enableBackgroundPlay, val);
    }
  }

  set controls(bool visible) {
    showControls.value = visible;
    _timer?.cancel();
    if (visible) {
      hideTaskControls();
    }
  }

  Timer? longPressTimer;
  void cancelLongPressTimer() {
    longPressTimer?.cancel();
    longPressTimer = null;
  }

  /// 设置长按倍速状态 live模式下禁用
  Future<void> setLongPressStatus(bool val) async {
    if (isLive) {
      return;
    }
    if (val && controlsLock.value) {
      return;
    }
    if (longPressStatus.value == val) {
      return;
    }
    if (val) {
      if (playerStatus.isPlaying) {
        longPressStatus.value = val;
        HapticFeedback.lightImpact();
        await setPlaybackSpeed(
          enableAutoLongPressSpeed ? playbackSpeed * 2 : longPressSpeed,
        );
      }
    } else {
      // if (kDebugMode) debugPrint('$playbackSpeed');
      longPressStatus.value = val;
      await setPlaybackSpeed(lastPlaybackSpeed);
    }
  }

  bool get isCompleted {
    if (_isIosEdrPrerolling) return false;
    return (_system?.state.completed ??
            videoPlayerController?.state.completed ??
            false) ||
        durationInMilliseconds - positionInMilliseconds <= 50;
  }

  // 双击播放、暂停
  @override
  Future<void> onDoubleTapCenter() async {
    if (!hasEngine) return;
    if (!isLive && isCompleted) {
      await seekTo(Duration.zero);
      await play(hideControls: false);
    } else if (enginePlaying) {
      await pause();
    } else {
      await play(hideControls: false);
    }
  }

  final RxBool mountSeekBackwardButton = false.obs;
  final RxBool mountSeekForwardButton = false.obs;

  void onDoubleTapSeekBackward() {
    mountSeekBackwardButton.value = true;
  }

  void onDoubleTapSeekForward() {
    mountSeekForwardButton.value = true;
  }

  void onForward(Duration duration) {
    onForwardBackward(currentPosition + duration);
  }

  void onBackward(Duration duration) {
    onForwardBackward(currentPosition - duration);
  }

  void multiBackwardStart([_]) {
    isSeeking.value = true;
    seekPosition.value = max(0, seekPosition.value - fastForBackwardInSeconds);
  }

  void multiBackwardEnd() {
    if (isSeeking.value) {
      isSeeking.value = false;
      onForwardBackward(Duration(seconds: seekPosition.value));
    } else {
      onBackward(fastForBackwardDuration);
    }
  }

  void onForwardBackward(Duration duration) {
    seekTo(
      duration.clamp(Duration.zero, currentDuration),
    ).whenComplete(play);
  }

  void doubleTapFuc(DoubleTapType type) {
    if (!enableQuickDouble) {
      onDoubleTapCenter();
      return;
    }
    switch (type) {
      case DoubleTapType.left:
        // 双击左边区域 👈
        onDoubleTapSeekBackward();
        break;
      case DoubleTapType.center:
        onDoubleTapCenter();
        break;
      case DoubleTapType.right:
        // 双击右边区域 👈
        onDoubleTapSeekForward();
        break;
    }
  }

  /// 关闭控制栏
  void onLockControl(bool val) {
    feedBack();
    controlsLock.value = val;
    if (!val && showControls.value) {
      showControls.refresh();
    }
    controls = !val;
  }

  void _setFullScreen(bool val) {
    isFullScreen.value = val;
    updateSubtitleStyle();
  }

  double screenRatio = 0.0;
  bool isManualFS = true;
  late final FullScreenMode mode = Pref.fullScreenMode;
  late final horizontalScreen = Pref.horizontalScreen;
  late final removeSafeArea = Pref.removeSafeArea;

  Future<void>? changeOrientation({
    required bool isVertical,
    DeviceOrientation? orientation,
  }) {
    if (orientation == null && (mode == .none || mode == .gravity)) {
      return null;
    }
    if (orientation == null &&
        (mode == .vertical ||
            (mode == .auto && isVertical) ||
            (mode == .ratio && (isVertical || screenRatio < kScreenRatio)))) {
      return portraitUpMode();
    } else {
      // https://github.com/flutter/flutter/issues/73651
      // https://github.com/flutter/flutter/issues/183708
      if (Platform.isAndroid) {
        if ((orientation ?? _orientation) == .landscapeRight) {
          return landscapeRightMode();
        } else {
          return landscapeLeftMode();
        }
      } else {
        if (orientation == .landscapeLeft) {
          return landscapeLeftMode();
        } else {
          return landscapeRightMode();
        }
      }
    }
  }

  // 全屏
  bool _fsProcessing = false;
  Future<void> triggerFullScreen({
    bool status = true,
    bool inAppFullScreen = false,
    DeviceOrientation? orientation,
    bool isManualFS = true,
  }) async {
    if (isDesktopPip) return;
    if (isFullScreen.value == status) return;

    if (_fsProcessing) return;
    _fsProcessing = true;
    this.isManualFS = isManualFS;
    try {
      if (status) {
        if (PlatformUtils.isMobile) {
          hideSystemBar();
          await changeOrientation(
            isVertical: isVertical,
            orientation: orientation,
          );
        } else {
          enterDesktopFullScreen(inAppFullScreen: inAppFullScreen);
        }
      } else {
        if (PlatformUtils.isMobile) {
          if (!removeSafeArea) {
            showSystemBar();
          }
          if (orientation == null && mode == .none) {
            return;
          }
          await resetScreenRotation();
        } else {
          exitDesktopFullScreen();
        }
      }
    } finally {
      _setFullScreen(status);
      _fsProcessing = false;
    }
  }

  void addPositionListener(ValueChanged<Duration> listener) {
    if (_playerCount == 0) return;
    _positionListeners.add(listener);
  }

  void removePositionListener(ValueChanged<Duration> listener) =>
      _positionListeners.remove(listener);

  void addStatusLister(ValueChanged<PlayerStatus> listener) {
    if (_playerCount == 0) return;
    _statusListeners.add(listener);
  }

  void removeStatusLister(ValueChanged<PlayerStatus> listener) =>
      _statusListeners.remove(listener);

  /// For player UI controls that must follow any engine, including a local
  /// verification session. Never use it for page side effects.
  @override
  void addEngineStatusListener(ValueChanged<PlayerStatus> listener) {
    if (_playerCount == 0) return;
    _engineStatusListeners.add(listener);
  }

  @override
  void removeEngineStatusListener(ValueChanged<PlayerStatus> listener) =>
      _engineStatusListeners.remove(listener);

  // 记录播放记录
  Future<void>? makeHeartBeat(
    int progress, {
    HeartBeatType type = .playing,
    bool isManual = false,
    dynamic aid,
    dynamic bvid,
    dynamic cid,
    dynamic epid,
    dynamic seasonId,
    dynamic pgcType,
    VideoType? videoType,
  }) {
    if (isLive ||
        isVerificationSession ||
        isLocalVerification ||
        _systemVerificationSession ||
        _isIosEdrPrerolling ||
        !enableHeart ||
        progress == 0 ||
        (playerStatus.isPaused && !isManual)) {
      return null;
    }

    Future<void> send() {
      return VideoHttp.heartBeat(
        aid: aid ?? _aid,
        bvid: bvid ?? _bvid,
        cid: cid ?? this.cid,
        progress: progress,
        epid: epid ?? _epid,
        seasonId: seasonId ?? _seasonId,
        subType: pgcType ?? _pgcType,
        videoType: videoType ?? _videoType,
      );
    }

    switch (type) {
      case .playing:
        if (progress - _heartDuration >= 5) {
          _heartDuration = progress;
          return send();
        }
      case .status:
        if (progress - _heartDuration >= 2) {
          _heartDuration = progress;
          return send();
        }
      case .completed:
        if (_completedHeartBeatSent) return null;
        _completedHeartBeatSent = true;
        if (playerStatus.isCompleted &&
            (durationInMilliseconds - positionInMilliseconds) <= 1000) {
          progress = -1;
        }
        return send();
    }
    return null;
  }

  void setPlayRepeat(PlayRepeat type) {
    playRepeat = type;
    if (!tempPlayerConf) video.put(VideoBoxKey.playRepeat, type.index);
  }

  void putSubtitleSettings() {
    setting.putAllNE({
      SettingBoxKey.subtitleFontScale: subtitleFontScale,
      SettingBoxKey.subtitleFontScaleFS: subtitleFontScaleFS,
      SettingBoxKey.subtitlePaddingH: subtitlePaddingH,
      SettingBoxKey.subtitlePaddingB: tmpSubtitlePaddingB ?? subtitlePaddingB,
      SettingBoxKey.subtitleBgOpacity: subtitleBgOpacity,
      SettingBoxKey.subtitleStrokeWidth: subtitleStrokeWidth,
      SettingBoxKey.subtitleFontWeight: subtitleFontWeight,
    });
  }

  bool _isCloseAll = false;
  bool get isCloseAll => _isCloseAll;

  Future<void>? resetScreenRotation() {
    if (horizontalScreen) {
      return fullMode();
    } else {
      return portraitUpMode();
    }
  }

  void onCloseAll() {
    _isCloseAll = true;
    if (PlatformUtils.isDesktop) exitDesktopFullScreen();
    dispose();
    Get.until((route) => route.isFirst);
  }

  void dispose() {
    if (_playerCount == 0) return;
    // 每次减1，最后销毁
    resetScreenRotation();
    cancelLongPressTimer();
    if (!_isCloseAll && _playerCount > 1) {
      _playerCount -= 1;
      _heartDuration = 0;
      return;
    }

    _playerCount = 0;
    iosDisplay?.dispose();
    ++_session;
    _completionReported = false;
    _completedHeartBeatSent = false;
    _subtitleDelay = Duration.zero;
    _networkRetry?.cancel();
    if (removeSafeArea) {
      showSystemBar();
    }
    danmakuController = null;
    _stopOrientationListener();
    _disableAutoEnterPip();
    _iosAudioMonitor?.dispose();
    _iosAudioMonitor = null;
    for (final subscription in _iosAudioSubscriptions) {
      unawaited(subscription.cancel());
    }
    _iosAudioSubscriptions.clear();
    _iosPipHandlerOwner = null;
    _iosPipRestoreHandler = null;
    _iosPipEnterFromEdrHandler = null;
    _iosBackgroundPauseSession = null;
    _iosInterruptSession = null;
    _resetIosPrerollTracking();
    _iosAutoPipTriggered = false;
    _iosAutoPipAttempting = false;
    _iosActiveAutoPipRequest = null;
    _iosAudioInterrupted = false;
    setPlayCallBack(null);
    dmState.clear();
    if (showSeekPreview) {
      _clearPreview();
    }
    if (Platform.isAndroid) {
      AndroidHelper$ToDart.onUserLeaveHint = null;
    } else if (Platform.isIOS) {
      IOSPipHelper.dispose();
    }
    _timer?.cancel();
    // _position.close();
    // _playerEventSubs?.cancel();
    // _sliderPosition.close();
    // _sliderTempPosition.close();
    // _isSliderMoving.close();
    // _duration.close();
    // _buffered.close();
    // _showControls.close();
    // _controlsLock.close();

    // playerStatus.close();
    // dataStatus.close();

    if (PlatformUtils.isDesktop && isAlwaysOnTop.value) {
      WindowController.instance.window?.isAlwaysOnTop = false;
    }

    _removeListeners();
    _positionListeners.clear();
    _statusListeners.clear();
    _engineStatusListeners.clear();
    _stopWakeLockTimer();
    WakelockPlus.disable();
    if (kDebugMode) {
      debugPrint('dispose player');
    }
    _queueClose();
    _instance = null;
    videoPlayerServiceHandler?.clear();
  }

  static void updatePlayCount() {
    if (_instance?._playerCount == 1) {
      _instance?.dispose();
    } else {
      _instance?._playerCount -= 1;
    }
  }

  void setContinuePlayInBackground() {
    continuePlayInBackground.toggle();
    if (!tempPlayerConf) {
      setting.put(
        SettingBoxKey.continuePlayInBackground,
        continuePlayInBackground.value,
      );
    }
  }

  late final Map<String, ui.Image?> previewCache = {};
  LoadingState<VideoShotData>? videoShot;
  double? hoverDx;
  late final RxBool showPreview = false.obs;
  late final showSeekPreview = Pref.showSeekPreview;
  late final previewIndex = RxnInt();

  void updatePreviewIndex(int seconds) {
    if (videoShot == null) {
      videoShot = LoadingState.loading();
      getVideoShot();
      return;
    }
    if (videoShot case Success(:final response)) {
      showPreview.value = true;
      final index = max(
        0,
        (response.index.where((item) => item <= seconds).length - 2),
      );
      if (previewIndex.value != index) {
        previewIndex.value = index;
      } else if (hoverDx != null) {
        previewIndex.refresh();
      }
    }
  }

  void hidePreviewIfNeeded() {
    if (showSeekPreview) {
      hidePreview();
    }
  }

  void hidePreview() {
    hoverDx = null;
    showPreview.value = false;
  }

  void _clearPreview() {
    hidePreview();
    previewIndex.value = null;
    videoShot = null;
    for (final i in previewCache.values) {
      i?.dispose();
    }
    previewCache.clear();
  }

  Future<void> getVideoShot() async {
    videoShot = await VideoHttp.videoshot(bvid: bvid, cid: cid!);
  }

  int _screenshotState = 0;
  Future<void> takeScreenshot() async {
    if (_screenshotState > 0) return;
    final bounds = backendBounds;
    final support = bounds.screenshot;
    if (!support.supported) {
      SmartDialog.showToast(support.reason ?? '当前输出不支持截图');
      return;
    }
    _screenshotState = 1;
    SmartDialog.showToast('截图中');
    final controller = _videoController;
    final session = _session;
    ui.Image? frame;
    try {
      if (_system case final system?) {
        frame = await system.screenshotImage();
      } else {
        frame = controller is WindowsOutput
            ? await controller.capture()
            : await videoPlayerController?.screenshot();
      }
    } catch (_) {
      frame = null;
    }
    if (_session != session) {
      frame?.dispose();
      _screenshotState = 0;
      return;
    }
    final image = frame;
    if (image != null) {
      final screenshotCid = cid;
      final screenshotTime = DurationUtils.formatDuration(
        positionInMilliseconds / 1000,
      ).replaceAll(':', '-');
      SmartDialog.showToast('点击弹窗或按 Enter 保存截图');
      await showDialog(
        context: Get.context!,
        requestFocus: true,
        builder: (context) {
          Future<void> save() async {
            if (_screenshotState > 1) return;
            _screenshotState = 2;
            if (_session != session) {
              SmartDialog.showToast('播放内容已变化，已取消保存');
              Get.back();
              return;
            }
            final bytes = await image.toByteData(format: .png);
            if (bytes != null) {
              if (_session != session) {
                SmartDialog.showToast('播放内容已变化，已取消保存');
              } else {
                ImageUtils.saveByteImg(
                  bytes: bytes.buffer.asUint8List(),
                  fileName: 'screenshot_${screenshotCid}_$screenshotTime',
                );
              }
            } else {
              SmartDialog.showToast('保存失败');
            }
            Get.back();
          }

          return Focus(
            autofocus: true,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent) {
                final key = event.logicalKey;
                if (key == .keyS || key == .enter || key == .numpadEnter) {
                  save();
                  return .handled;
                }
              }
              return .ignored;
            },
            child: GestureDetector(
              onTap: save,
              child: Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: min(MediaQuery.widthOf(context) / 3, 350),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          width: 5,
                          color: ColorScheme.of(context).surface,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: RawImage(image: image),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
      image.dispose();
    } else {
      SmartDialog.showToast('未能取得当前画面，已取消保存截图');
    }
    _screenshotState = 0;
  }

  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (didPop) {
      if (playerStatus.isPlaying) {
        pause();
      }

      setPlayCallBack(null);

      if (Platform.isAndroid && _playerCount <= 1) {
        _disableAutoEnterPip();
        if (!setSystemBrightness) {
          ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
        }
      }

      return;
    }

    if (iosDismissPanel?.call() == true) return;
    if (controlsLock.value) {
      onLockControl(false);
      return;
    }
    if (isDesktopPip) {
      exitDesktopPip();
      return;
    }
    if (isFullScreen.value) {
      triggerFullScreen(status: false);
      return;
    }
    Get.back();
  }
}
