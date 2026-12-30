import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/cropped_image.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/disabled_icon.dart';
import 'package:PiliPlus/common/widgets/gesture/immediate_tap_gesture_recognizer.dart';
import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/widgets/svg/play_icon.dart' show RenderPlay;
import 'package:PiliPlus/models/common/live/live_contribution_rank_type.dart';
import 'package:PiliPlus/pages/article/view.dart' show ArticlePage;
import 'package:PiliPlus/pages/webview/view.dart' show WebviewPage;
import 'package:PiliPlus/common/widgets/dialog/report.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/bili_utils.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/pages/video/download_panel/view.dart' show VideoDownloads;
import 'package:PiliPlus/pages/download/download/view.dart' show DownloadPage;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/http/live.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models_new/media_list/media_list.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/episode.dart' as pgc;
import 'package:PiliPlus/models_new/video/video_detail/page.dart' show Part;
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/http/loading_state.dart' show Success;
import 'package:PiliPlus/models_new/live/live_config_plugs/data.dart';
import 'package:PiliPlus/common/widgets/gesture/mouse_interactive_viewer.dart';
import 'package:PiliPlus/common/widgets/gesture/player_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/loading_widget.dart';
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/common/widgets/player_bar.dart';
import 'package:PiliPlus/common/widgets/progress_bar/audio_video_progress_bar.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart' as ugc;
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/live_room/widgets/bottom_control.dart'
    as live_bottom;
import 'package:PiliPlus/pages/live_room/widgets/header_control.dart';
import 'package:PiliPlus/pages/fans_medal/view.dart' show FansMedalPage;
import 'package:PiliPlus/pages/live_room/send_danmaku/view.dart';
import 'package:PiliPlus/pages/video/send_danmaku/view.dart';
import 'package:PiliPlus/pages/setting/models/play_settings.dart' show kMaxVolume, kMinVolume;
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart' show CdnSpeedProbe;
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/post_panel/popup_menu_text.dart';
import 'package:PiliPlus/pages/video/post_panel/view.dart';
import 'package:PiliPlus/pages/video/widgets/header_control.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/backend_feature_bounds.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/sdr_output.dart';
import 'package:PiliPlus/plugin/pl_player/output/ios_video_mount.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/windows_geometry.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/windows_output.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/danmaku.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/draft.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/library.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/menu.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/options.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/presentation.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/super_chat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/bottom_control_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/utils/danmaku_options.dart';
import 'package:PiliPlus/plugin/pl_player/models/double_tap_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/gesture_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/plugin/pl_player/view/flutter_subtitle_view.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/app_bar_ani.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/backward_seek.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/bottom_control.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/common_btn.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/forward_seek.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/mpv_convert_webp.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/play_pause_btn.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/player_buffering.dart';
import 'package:PiliPlus/services/shutdown_timer_service.dart' show ShutdownTimerService, shutdownTimerService;
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:PiliPlus/utils/cache_manager.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/color_utils.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:PiliPlus/utils/mobile_observer.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:collection/collection.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart'
    show RenderProxyBox, SemanticsConfiguration;
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';

part 'ios_actions.dart';
part 'ios_composer.dart';
part 'ios_controls.dart';
part 'ios_episodes.dart';
part 'ios_people.dart';
part 'ios_poster.dart';
part 'ios_super_chat.dart';
part 'ios_downloads.dart';
part 'ios_segments.dart';
part 'ios_social.dart';
part 'ios_settings.dart';
part 'ios_overlay_settings.dart';
part 'widgets.dart';

class PLVideoPlayer extends StatefulWidget {
  const PLVideoPlayer({
    required this.maxWidth,
    required this.maxHeight,
    required this.plPlayerController,
    this.videoDetailController,
    this.introController,
    required this.headerControl,
    this.bottomControl,
    this.danmuWidget,
    this.showEpisodes,
    this.onReverseEpisodes,
    this.onManualStart,
    this.showViewPoints,
    this.fill = Colors.black,
    this.alignment = Alignment.center,
    super.key,
  });

  final double maxWidth;
  final double maxHeight;
  final PlPlayerController plPlayerController;
  final VideoDetailController? videoDetailController;
  final CommonIntroController? introController;
  final Widget headerControl;
  final VoidCallback? onManualStart;
  final Widget? bottomControl;
  final Widget? danmuWidget;
  final ugc.ShowEpisodes? showEpisodes;
  final void Function({required bool isSeason})? onReverseEpisodes;
  final VoidCallback? showViewPoints;
  final Color fill;
  final Alignment alignment;

  @override
  State<PLVideoPlayer> createState() => _PLVideoPlayerState();
}

class _LevelDrag {
  _LevelDrag(this.isBrightness, this.pendingDy);

  final bool isBrightness;
  double pendingDy;
  double? value;
  int? frameId;
  bool ended = false;
  bool restoreAnimation = false;
}

class _PLVideoPlayerState extends State<PLVideoPlayer>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  late AnimationController _animationController;
  late final VideoController? videoController;
  late final CommonIntroController introController = widget.introController!;
  PgcIntroController get pgcController => introController as PgcIntroController;
  UgcIntroController get ugcController => introController as UgcIntroController;
  late final videoDetailController = widget.videoDetailController!;

  IosPresentation? _presentation;
  String? _posterSource;
  int _posterRevision = 0;
  Future<Map?> _iosOverlayStats() async {
    if (!_activeHud) return null;
    final hud = _hud;
    final data = await hud.request<Map>('stats');
    return _activeHud && hud == _presentation ? data : null;
  }

  IosDanmaku? _nativeDanmaku;
  final _nativePlaying = false.obs;
  IosMenu? _nativeMenu;
  IosLibrary? _nativeLibrary;
  final _inlineActions = IosInlineActions();
  int _formSerial = 0;
  bool _formOpen = false;
  bool _editingSegments = false;
  bool _coinOpen = false;
  bool _screenshotOpen = false;
  bool _favoriteOpen = false;
  bool _composing = false;
  bool _liveSending = false;
  List<String> _uniqueEmotes = const [];
  int _draftSerial = 0;
  late final Future<void> Function(bool Function()) _composeVideo = _iosComposeVideo;
  late final Future<void> Function(bool) _composeLive = _iosComposeLive;
  late final VoidCallback _openIosSettings = _iosSettings;
  late final bool Function() _closeIosPanel = _dismissIosPanel;
  Future<void> _nativeSpeed = Future<void>.value();
  int _previewRevision = 0;
  int? _previewPage;
  bool _nativeSeeking = false;
  bool _nativeTriple = false;
  bool _nativeHolding = false;
  void _nativeStatus(PlayerStatus status) {
    _nativePlaying.value = status == PlayerStatus.playing;
  }
  int _tapSequence = 0;
  bool _captionDrag = false;

  void _initIosPresentation() {
    final player = plPlayerController;
    final engine = player.iosPresentationEngine;
    final viewport = player.iosViewport;
    if (engine == null || viewport == null) return;
    final view = _presentation = IosPresentation(
      engine: engine, viewport: viewport.id, live: player.isLive,
      interactive: IosPlayerOptions.current.useControls, onAction: _iosAction,
    );
    player.iosOverlayStats = _iosOverlayStats;
    if (view.interactive) {
      _nativePlaying.value = player.enginePlaying;
      player.addEngineStatusListener(_nativeStatus);
      _nativeMenu = IosMenu(view);
      _nativeLibrary = IosLibrary(view);
      if (player.isLive) {
        _liveHeader.liveController.iosCompose = _composeLive;
      } else {
        player.iosOpenSettings = _openIosSettings;
        videoDetailController.iosCompose = _composeVideo;
      }
      player.iosDismissPanel = _closeIosPanel;
    }
    final adapter = _nativeDanmaku = IosDanmaku(
      view, () => player.playbackSpeed, () => player.positionInMilliseconds,
    );
    view.onAttach = () {
      if (!mounted || player.iosPresentationEngine != view.engine) return;
      _previewPage = null;
      view.send('sync', {
        'media': player.currentPosition.inMicroseconds / Duration.microsecondsPerSecond,
        'rate': player.enginePlaying && !player.isBuffering.value ? player.playbackSpeed : 0.0,
      });
      adapter.attach();
    };
  }

  Future<Object?> _iosAction(String action, Map args) async {
    if (!mounted || _presentation?.engine != plPlayerController.iosPresentationEngine) return null;
    if (_presentation?.interactive == true && action != 'padding') {
      _handleNativeAction(action, args);
      return null;
    }
    if (action == 'padding' && args['bottom'] is num) {
      plPlayerController.onUpdatePadding(
        plPlayerController.subtitleConfig.value.padding.copyWith(
          bottom: (args['bottom'] as num).toDouble(),
        ),
      );
    }
    return null;
  }

  Widget _iosOverlays(IosPresentation view) {
    final player = plPlayerController;
    final detail = widget.videoDetailController;
    final host = view.buildView(size: Size(maxWidth, maxHeight));
    if (player.isLive || detail == null) return host;
    return Obx(() {
      final external = detail.vttSubtitlesIndex.value > 0 &&
          detail.cid.value == player.cid;
      final document = external ? detail.subtitleDocument.value : null;
      view.subtitles(
        document: document, external: external && document != null,
        config: player.subtitleConfig.value, drag: player.enableDragSubtitle,
        delay: Duration(milliseconds: detail.subtitleDelayMs.value),
      );
      return host;
    });
  }

  final _playerKey = GlobalKey();
  final _videoKey = GlobalKey();

  final RxDouble _brightnessValue = 0.0.obs;
  final RxBool _brightnessIndicator = false.obs;
  Timer? _brightnessTimer;

  late FullScreenMode mode;

  late final RxBool showRestoreScaleBtn = false.obs;

  GestureType? _gestureType;
  Offset? _initialFocalPoint;
  _LevelDrag? _levelDrag;
  final Set<int> _activePointers = <int>{};

  void _notifyZoomBlocked() {
    final bounds = plPlayerController.backendBounds;
    if (bounds.supportsZoomPan) return;
    final reason = bounds.zoomPanBlockedReason;
    if (reason == null) return;
    EasyThrottle.throttle(
      'plPlayerZoomBlocked',
      const Duration(milliseconds: 800),
      () => SmartDialog.showToast(reason),
    );
  }

  /// Native HDR/DV output lives in a child HWND, so Flutter's Transform cannot
  /// move it. These gestures drive mpv's video-* properties instead.
  bool _windowsPanning = false;
  Offset? _windowsPanLast;
  double? _windowsZoomGestureStart;
  bool _nativeGeometrySyncScheduled = false;
  Timer? _nativeGeometryRetry;
  int _nativeGeometryRetries = 0;

  WindowsGeometryStore get _windowsGeometry =>
      plPlayerController.windowsGeometry;
  WindowsGeometryStore get _iosGeometry => plPlayerController.iosGeometry;
  double? _iosZoomGestureStart;

  bool _pauseDueToPauseUponEnteringBackgroundMode = false;

  StreamSubscription? _brightnessListener;
  void _onBrightnessChanged(double value) {
    if (mounted && _gestureType != .left) {
      _brightnessValue.value = value;
    }
  }

  void _getSystemBrightness() {
    ScreenBrightnessPlatform.instance.system.then((res) {
      if (mounted) {
        _brightnessValue.value = res;
      }
    });
  }

  void _getAppBrightness() {
    ScreenBrightnessPlatform.instance.application.then((res) {
      if (mounted) {
        _brightnessValue.value = res;
      }
    });
  }

  void _onVolumeChanged(double value) {
    if (mounted && !plPlayerController.volumeInterceptEventStream) {
      plPlayerController.volume.value = value;
      if (Platform.isIOS && !FlutterVolumeController.showSystemUI) {
        plPlayerController
          ..volumeIndicator.value = true
          ..volumeTimer?.cancel()
          ..volumeTimer = Timer(
            const Duration(milliseconds: 800),
            () {
              if (mounted) {
                plPlayerController.volumeIndicator.value = false;
              }
            },
          );
      }
    }
  }

  void _getCurrVolume() {
    FlutterVolumeController.getVolume().then((res) {
      if (mounted) {
        plPlayerController.volume.value = res!;
      }
    });
  }

  StreamSubscription? _controlsListener;
  void _onControlChanged(bool val) {
    final visible = val && !plPlayerController.controlsLock.value;

    if (_presentation?.interactive != true) {
      if ((widget.headerControl.key as GlobalKey<TimeBatteryMixin>).currentState
          case final state?) {
        if (state.mounted) {
          state.getBatteryLevelIfNeeded();
          state.provider
            ?..startIfNeeded()
            ..muted = !visible;
          if (visible) {
            state.startClock();
          } else {
            state.stopClock();
          }
        }
      }

      if (visible) {
        _animationController.forward();
      } else {
        _animationController.reverse();
      }
    }

    if (widget.videoDetailController case final controller?) {
      if (controller.vttSubtitlesIndex.value != 0) {
        if (visible) {
          _adjustSubPaddingIfNeeded();
        } else {
          _resetSubPaddingIfNeeded();
        }
      }
    }
  }

  void _adjustSubPaddingIfNeeded() {
    const int minPadding = 70;
    if (plPlayerController.subtitlePaddingB < minPadding) {
      plPlayerController
        ..tmpSubtitlePaddingB = plPlayerController.subtitlePaddingB
        ..subtitlePaddingB = minPadding
        ..updateSubtitleStyle();
    }
  }

  void _resetSubPaddingIfNeeded() {
    if (plPlayerController.tmpSubtitlePaddingB != null) {
      plPlayerController
        ..subtitlePaddingB = plPlayerController.tmpSubtitlePaddingB!
        ..updateSubtitleStyle()
        ..tmpSubtitlePaddingB = null;
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.onManualStart != null) {
      _initIosPoster();
      return;
    }
    addObserverMobile(this);

    _controlsListener = plPlayerController.showControls.listen(
      _onControlChanged,
    );

    _transformationController = TransformationController();

    // A native host can be replaced while the controls are visible. The
    // stream only delivers subsequent changes, so restore its current value.
    final restoreControls = IosPlayerOptions.current.reuseFlutterControls &&
        plPlayerController.showControls.value &&
        !plPlayerController.controlsLock.value;
    _animationController = AnimationController(
      vsync: this,
      duration: PlayerControlBars.duration,
      value: restoreControls ? 1 : 0,
    );
    videoController = plPlayerController.videoController;
    _initIosPresentation();
    if (videoController is WindowsOutput) {
      _windowsGeometry.addListener(_onWindowsGeometryChanged);
      _onWindowsGeometryChanged();
    }
    if (videoController is IosVideoOutput) {
      _iosGeometry.addListener(_onIosGeometryChanged);
      _onIosGeometryChanged();
    }
    if (IosPlayerOptions.current.reuseFlutterControls) {
      if (plPlayerController.iosViewport case final viewport?) {
        showRestoreScaleBtn.value = viewport.adjusted;
      }
      if (restoreControls) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && plPlayerController.showControls.value) {
            _onControlChanged(true);
          }
        });
      }
    }

    if (PlatformUtils.isMobile) {
      Future.microtask(() {
        try {
          FlutterVolumeController.updateShowSystemUI(true);
          _getCurrVolume();
          FlutterVolumeController.addListener(
            _onVolumeChanged,
            // The plugin defaults to ambient and overwrites AVAudioSession.
            // Keep media playback audible regardless of listener/mpv init order.
            category: AudioSessionCategory.playback,
            emitOnStart: false,
          );
        } catch (_) {}

        try {
          if (Platform.isIOS || plPlayerController.setSystemBrightness) {
            _getSystemBrightness();
            _brightnessListener = ScreenBrightnessPlatform
                .instance
                .onSystemScreenBrightnessChanged
                .listen(_onBrightnessChanged);
          } else {
            _getAppBrightness();
            _brightnessListener = ScreenBrightnessPlatform
                .instance
                .onApplicationScreenBrightnessChanged
                .listen(_onBrightnessChanged);
          }
        } catch (_) {}
      });
    }

    if (_presentation?.interactive == true) return;
    if (plPlayerController.enableTapDm) {
      _tapGestureRecognizer = ImmediateTapGestureRecognizer(
        onTapDown: plPlayerController.enableShowDanmakuAdaptive.value
            ? _onTapDown
            : null,
        onTapUp: _onTapUp,
        onTapCancel: _removeDmAction,
      );

      _danmakuListener = plPlayerController.enableShowDanmakuAdaptive.listen((
        value,
      ) {
        if (!value) _removeDmAction();
        _tapGestureRecognizer.onTapDown = value ? _onTapDown : null;
      });
    } else {
      _tapGestureRecognizer = ImmediateTapGestureRecognizer(onTapUp: _onTapUp);
    }

    _doubleTapGestureRecognizer = DoubleTapGestureRecognizer()
      ..onDoubleTapDown = _onDoubleTapDown;

    _scaleGestureRecognizer = PlayerScaleGestureRecognizer(
      debugOwner: this,
      dragStartBehavior: .start,
      allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
      trackpadScrollToScaleFactor: const Offset(
        0,
        -1 / kDefaultMouseScrollToScaleFactor,
      ),
      trackpadScrollCausesScale: false,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (Platform.isIOS) {
      if (_presentation?.interactive == true && state != AppLifecycleState.resumed) {
        _cancelIosGesture();
      }
      plPlayerController.onIosAppLifecycle(state);
      return;
    }
    if (!plPlayerController.continuePlayInBackground.value) {
      if (const <AppLifecycleState>[.paused, .detached].contains(state)) {
        if (plPlayerController.enginePlaying) {
          _pauseDueToPauseUponEnteringBackgroundMode = true;
          plPlayerController.pause();
        }
      } else {
        if (_pauseDueToPauseUponEnteringBackgroundMode) {
          _pauseDueToPauseUponEnteringBackgroundMode = false;
          plPlayerController.play();
        }
      }
    }
  }

  Future<void> _setBrightnessAnimation(bool enabled) async {
    try {
      await ScreenBrightnessPlatform.instance.setAnimate(enabled);
    } catch (_) {}
  }

  Future<void> setBrightness(double value) async {
    _brightnessValue.value = value;
    plPlayerController.brightness.value = value;
    _brightnessIndicator.value = true;
    _brightnessTimer?.cancel();
    _brightnessTimer = Timer(const Duration(milliseconds: 200), () {
      _brightnessIndicator.value = false;
    });
    try {
      if (Platform.isIOS || plPlayerController.setSystemBrightness) {
        await ScreenBrightnessPlatform.instance.setSystemScreenBrightness(
          value,
        );
      } else {
        await ScreenBrightnessPlatform.instance.setApplicationScreenBrightness(
          value,
        );
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    if (widget.onManualStart != null) {
      _disposeIosPoster();
      super.dispose();
      return;
    }
    removeObserverMobile(this);
    _danmakuListener?.cancel();
    if (_presentation != null && plPlayerController.iosOverlayStats == _iosOverlayStats) {
      plPlayerController.iosOverlayStats = null;
    }
    if (_presentation?.interactive == true) {
      _cancelIosGesture();
      plPlayerController.removeEngineStatusListener(_nativeStatus);
      if (identical(plPlayerController.iosDismissPanel, _closeIosPanel)) {
        plPlayerController.iosDismissPanel = null;
      }
      if (identical(plPlayerController.iosOpenSettings, _openIosSettings)) {
        plPlayerController.iosOpenSettings = null;
      }
      if (widget.videoDetailController case final detail?) {
        if (identical(detail.iosCompose, _composeVideo)) detail.iosCompose = null;
      } else if (widget.headerControl case final LiveHeaderControl live) {
        if (identical(live.liveController.iosCompose, _composeLive)) {
          live.liveController.iosCompose = null;
        }
      }
      _dismissIosPanel();
      _nativeMenu?.dispose();
      _nativeLibrary?.dispose();
    } else {
      _tapGestureRecognizer.dispose();
      _longPressRecognizer?.dispose();
      _doubleTapGestureRecognizer.dispose();
      _scaleGestureRecognizer.dispose();
    }
    _endLevelDrag(cancel: true);
    _brightnessTimer?.cancel();
    _brightnessListener?.cancel();
    _nativeGeometryRetry?.cancel();
    _resetSubPaddingIfNeeded();
    _controlsListener?.cancel();
    _animationController.dispose();
    _transformationController.dispose();
    if (videoController is WindowsOutput) {
      _windowsGeometry.removeListener(_onWindowsGeometryChanged);
    }
    if (videoController is IosVideoOutput) {
      _iosGeometry.removeListener(_onIosGeometryChanged);
    }
    _removeDmAction();
    _nativeDanmaku?.dispose();
    _presentation?.dispose();
    if (PlatformUtils.isMobile) {
      FlutterVolumeController.removeListener();
    }
    super.dispose();
  }

  // 动态构建底部控制条
  Widget buildBottomControl(
    VideoDetailController videoDetailController,
    bool isLandscape,
  ) {
    final videoDetail = introController.videoDetail.value;
    final isSeason = videoDetail.ugcSeason != null;
    final isPart = videoDetail.hasParts;
    final isPgc = !videoDetailController.isUgc;
    final isPlayAll = videoDetailController.isPlayAll;
    final anySeason = isSeason || isPart || isPgc || isPlayAll;
    final isFullScreen = this.isFullScreen;
    final double widgetWidth = isLandscape && isFullScreen ? 42 : 35;

    Widget progressWidget(
      BottomControlType bottomControl,
    ) => switch (bottomControl) {
      /// 播放暂停
      BottomControlType.playOrPause => PlayOrPauseButton(
        plPlayerController: plPlayerController,
      ),

      /// 上一集
      BottomControlType.pre => ComBtn(
        width: widgetWidth,
        height: 30,
        tooltip: '上一集',
        icon: const Icon(
          Icons.skip_previous,
          size: 22,
          color: Colors.white,
        ),
        onTap: () {
          if (!introController.prevPlay()) {
            SmartDialog.showToast('已经是第一集了');
          }
        },
      ),

      /// 下一集
      BottomControlType.next => ComBtn(
        width: widgetWidth,
        height: 30,
        tooltip: '下一集',
        icon: const Icon(
          Icons.skip_next,
          size: 22,
          color: Colors.white,
        ),
        onTap: () {
          if (!introController.nextPlay()) {
            SmartDialog.showToast('已经是最后一集了');
          }
        },
      ),

      /// 时间进度
      BottomControlType.time => Obx(
        () => _VideoTime(
          position: DurationUtils.formatDuration(
            plPlayerController.position.value,
          ),
          duration: DurationUtils.formatDuration(
            plPlayerController.duration.value,
          ),
        ),
      ),

      /// 高能进度条
      BottomControlType.dmChart => Obx(
        () {
          final list = videoDetailController.dmTrend.value?.dataOrNull;
          if (list != null && list.isNotEmpty) {
            final show = videoDetailController.showDmTrendChart.value;
            return ComBtn(
              width: widgetWidth,
              height: 30,
              tooltip: '高能进度条',
              icon: DisabledIcon(
                disable: !show,
                child: const Icon(
                  Icons.show_chart,
                  size: 22,
                  color: Colors.white,
                ),
              ),
              onTap: () => videoDetailController.showDmTrendChart.value = !show,
            );
          }
          return const SizedBox.shrink();
        },
      ),

      /// 超分辨率
      BottomControlType.superResolution => Obx(
        () {
          final type = plPlayerController.superResolutionType.value;
          final bounds = plPlayerController.backendBounds;
          final suffix = bounds.suspendsAnime4KForHdr
              ? '（HDR 暂挂）'
              : !bounds.supportsAnime4K
              ? '（当前不可用）'
              : '';
          return PopupMenuButton<SuperResolutionType>(
            tooltip: '超分辨率',
            requestFocus: false,
            initialValue: type,
            color: Colors.black.withValues(alpha: 0.8),
            itemBuilder: (context) {
              return SuperResolutionType.values
                  .map(
                    (type) => PopupMenuItem<SuperResolutionType>(
                      height: 35,
                      padding: const EdgeInsets.only(left: 30),
                      value: type,
                      onTap: () => plPlayerController.setShader(type),
                      child: Text(
                        type.label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  )
                  .toList();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                '${type.label}$suffix',
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          );
        },
      ),

      /// 分段信息
      BottomControlType.viewPoints => Obx(
        () {
          if (videoDetailController.viewPointList.isNotEmpty) {
            return ComBtn(
              width: widgetWidth,
              height: 30,
              tooltip: '分段信息',
              icon: DisabledIcon(
                disable: !videoDetailController.showVP.value,
                child: const Icon(
                  CustomIcons.view_headline_rotate_90,
                  size: 22,
                  color: Colors.white,
                ),
              ),
              onTap: widget.showViewPoints,
              onLongPress: () {
                Feedback.forLongPress(context);
                videoDetailController.showVP.toggle();
              },
              onSecondaryTap: PlatformUtils.isMobile
                  ? null
                  : () => videoDetailController.showVP.toggle(),
            );
          }
          return const SizedBox.shrink();
        },
      ),

      /// 选集
      BottomControlType.episode => ComBtn(
        width: widgetWidth,
        height: 30,
        tooltip: '选集',
        icon: const Icon(
          Icons.list,
          size: 22,
          color: Colors.white,
        ),
        onTap: () {
          if (videoDetailController.isFileSource) {
            // TODO
            return;
          }
          // part -> playAll -> season(pgc)
          if (isPlayAll && !isPart) {
            widget.showEpisodes?.call(type: null);
            return;
          }
          widget.showEpisodes?.call(
            type: isSeason
                ? .season
                : isPgc
                ? .pgc
                : .part,
          );
        },
      ),

      /// 画面比例
      BottomControlType.fit when videoController is WindowsOutput =>
        ValueListenableBuilder<WindowsGeometry>(
          valueListenable: _windowsGeometry,
          builder: (context, geometry, _) => PopupMenuButton<WindowsAspectMode>(
            tooltip: '画面比例',
            requestFocus: false,
            initialValue: geometry.aspect,
            color: Colors.black.withValues(alpha: 0.8),
            onSelected: _windowsGeometry.setAspect,
            itemBuilder: (context) => [
              for (final mode in WindowsAspectMode.values)
                PopupMenuItem<WindowsAspectMode>(
                  height: 35,
                  padding: const EdgeInsets.only(left: 30),
                  value: mode,
                  child: Text(
                    mode.label,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                geometry.aspect.label,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ),
        ),
      BottomControlType.fit => Obx(
        () {
          final fit = plPlayerController.videoFit.value;
          final bounds = plPlayerController.backendBounds;
          return PopupMenuButton<VideoFitType>(
            tooltip: '画面比例',
            requestFocus: false,
            initialValue: fit,
            color: Colors.black.withValues(alpha: 0.8),
            itemBuilder: (context) {
              return VideoFitType.values.map(
                (boxFit) {
                  final supported = bounds.supportsFit(boxFit);
                  return PopupMenuItem<VideoFitType>(
                    height: 35,
                    padding: const EdgeInsets.only(left: 30),
                    value: boxFit,
                    onTap: () => plPlayerController.toggleVideoFit(boxFit),
                    child: Text(
                      supported ? boxFit.desc : '${boxFit.desc}（不支持）',
                      style: TextStyle(
                        color: supported
                            ? Colors.white
                            : const Color(0x80FFFFFF),
                        fontSize: 13,
                      ),
                    ),
                  );
                },
              ).toList();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                fit.desc,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          );
        },
      ),

      BottomControlType.aiTranslate => Obx(
        () {
          final list = videoDetailController.languages.value;
          if (list != null && list.isNotEmpty) {
            return PopupMenuButton<String>(
              tooltip: '翻译',
              requestFocus: false,
              initialValue: videoDetailController.currLang.value,
              onSelected: videoDetailController.setLanguage,
              color: Colors.black.withValues(alpha: 0.8),
              itemBuilder: (context) => [
                const PopupMenuItem<String>(
                  height: 35,
                  value: '',
                  child: Text(
                    "关闭翻译",
                    style: TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
                ...list.map(
                  (e) => PopupMenuItem<String>(
                    height: 35,
                    value: e.lang,
                    child: Text(
                      e.title!,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                ),
              ],
              child: SizedBox(
                width: widgetWidth,
                height: 30,
                child: const Icon(
                  Icons.translate,
                  size: 18,
                  color: Colors.white,
                ),
              ),
            );
          }
          return const SizedBox.shrink();
        },
      ),

      /// 字幕
      BottomControlType.subtitle => Obx(
        () {
          if (videoDetailController.subtitles.isNotEmpty) {
            final val = videoDetailController.vttSubtitlesIndex.value;
            return PopupMenuButton<int>(
              tooltip: '字幕',
              requestFocus: false,
              initialValue: val,
              color: Colors.black.withValues(alpha: 0.8),
              itemBuilder: (context) {
                return [
                  PopupMenuItem<int>(
                    value: 0,
                    height: 35,
                    onTap: () => videoDetailController.setSubtitle(0),
                    child: const Text(
                      "关闭字幕",
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  ...videoDetailController.subtitles.mapIndexed((i, e) {
                    return PopupMenuItem<int>(
                      value: i + 1,
                      height: 35,
                      onTap: () => videoDetailController.setSubtitle(i + 1),
                      child: Text(
                        e.lanDoc ?? e.lan,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const .new(color: Colors.white, fontSize: 13),
                      ),
                    );
                  }),
                ];
              },
              child: SizedBox(
                width: widgetWidth,
                height: 30,
                child: val == 0
                    ? const Icon(
                        Icons.closed_caption_off_outlined,
                        size: 22,
                        color: Colors.white,
                      )
                    : const Icon(
                        Icons.closed_caption_off_rounded,
                        size: 22,
                        color: Colors.white,
                      ),
              ),
            );
          }
          return const SizedBox.shrink();
        },
      ),

      /// 播放速度
      BottomControlType.speed => Obx(
        () => PopupMenuButton<double>(
          tooltip: '倍速',
          requestFocus: false,
          initialValue: plPlayerController.playbackSpeed,
          color: Colors.black.withValues(alpha: 0.8),
          itemBuilder: (context) {
            return plPlayerController.speedList
                .map(
                  (double speed) => PopupMenuItem<double>(
                    height: 35,
                    padding: const EdgeInsets.only(left: 30),
                    value: speed,
                    onTap: () => plPlayerController.setPlaybackSpeed(speed),
                    child: Text(
                      "${speed}X",
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      semanticsLabel: "$speed倍速",
                    ),
                  ),
                )
                .toList();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              "${plPlayerController.playbackSpeed}X",
              style: const TextStyle(color: Colors.white, fontSize: 13),
              semanticsLabel: "${plPlayerController.playbackSpeed}倍速",
            ),
          ),
        ),
      ),

      BottomControlType.qa => Obx(
        () {
          final VideoQuality? currentVideoQa =
              videoDetailController.currentVideoQa.value;
          if (currentVideoQa == null) {
            return const SizedBox.shrink();
          }
          final PlayUrlModel videoInfo = videoDetailController.data;
          if (videoInfo.dash == null) {
            return const SizedBox.shrink();
          }
          final videoFormat = videoInfo.supportFormats!;
          final availableQa = videoInfo.dash!.video!.availableVideoQualities;
          return PopupMenuButton<int>(
            tooltip: '画质',
            requestFocus: false,
            initialValue: currentVideoQa.code,
            color: Colors.black.withValues(alpha: 0.8),
            itemBuilder: (context) {
              return List.generate(
                videoFormat.length,
                (index) {
                  final item = videoFormat[index];
                  final enabled = availableQa.contains(item.quality);
                  return PopupMenuItem<int>(
                    enabled: enabled,
                    height: 35,
                    padding: const EdgeInsets.only(left: 15, right: 10),
                    value: item.quality,
                    onTap: () async {
                      if (currentVideoQa.code == item.quality) {
                        return;
                      }
                      await videoDetailController.selectVideoQuality(
                        item.quality!,
                      );
                    },
                    child: Text(
                      item.newDesc ?? item.quality.toString(),
                      style: enabled
                          ? const TextStyle(color: Colors.white, fontSize: 13)
                          : const TextStyle(
                              color: Color(0x62FFFFFF),
                              fontSize: 13,
                            ),
                    ),
                  );
                },
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                currentVideoQa.shortDesc,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          );
        },
      ),

      /// 全屏
      BottomControlType.fullscreen => ComBtn(
        width: widgetWidth,
        height: 30,
        tooltip: isFullScreen ? '退出全屏' : '全屏',
        icon: isFullScreen
            ? const Icon(Icons.fullscreen_exit, size: 24, color: Colors.white)
            : const Icon(Icons.fullscreen, size: 24, color: Colors.white),
        onTap: () =>
            plPlayerController.triggerFullScreen(status: !isFullScreen),
        onSecondaryTap: () => plPlayerController.triggerFullScreen(
          status: !isFullScreen,
          inAppFullScreen: true,
        ),
      ),
    };

    final order = bottomControlOrder(
      file: plPlayerController.isFileSource,
      season: anySeason,
      chart: plPlayerController.showDmChart,
      anime: plPlayerController.isAnim,
      chapters: plPlayerController.showViewPoints,
      fullScreen: isFullScreen,
      desktopPip: plPlayerController.isDesktopPip,
      width: maxWidth,
    );
    final userSpecifyItemLeft = order.left;
    final userSpecifyItemRight = order.right;
    return PlayerBar(
      left: Row(
        mainAxisSize: .min,
        children: userSpecifyItemLeft.map(progressWidget).toList(),
      ),
      right: Row(
        mainAxisSize: .min,
        children: userSpecifyItemRight.map(progressWidget).toList(),
      ),
    );
  }

  PlPlayerController get plPlayerController => widget.plPlayerController;

  bool get isFullScreen => plPlayerController.isFullScreen.value;

  late final TransformationController _transformationController;

  late ColorScheme colorScheme;
  late double maxWidth;
  late double maxHeight;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    colorScheme = ColorScheme.of(context);
  }

  @override
  void didUpdateWidget(covariant PLVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (Platform.isAndroid && AndroidHelper.isPipMode) {
      plPlayerController.controls = false;
    }
  }

  void _onPanStart(ScaleStartDetails details) {
    _endLevelDrag(cancel: true);
    _gestureType = null;
    _initialFocalPoint = details.localFocalPoint;
    final point = details.localFocalPoint;
    _captionDrag = _presentation?.caption?.contains(point) == true;
    if (_captionDrag) _presentation!.send('captionBegin', {'x':point.dx,'y':point.dy});
  }

  Future<void> _startLevelDrag(double dy) async {
    final isBrightness = _gestureType == .left;
    final drag = _LevelDrag(isBrightness, dy);
    _levelDrag = drag;
    final current = isBrightness ? _brightnessValue : plPlayerController.volume;
    final animation = isBrightness
        ? ScreenBrightnessPlatform.instance.isAnimate.catchError((_) => false)
        : null;
    double? initial;
    try {
      initial = isBrightness
          ? await ScreenBrightnessPlatform.instance.application
          : await FlutterVolumeController.getVolume();
    } catch (_) {}
    final animated = animation != null && await animation;
    if (!mounted || _levelDrag != drag) return;

    if (animated) {
      drag.restoreAnimation = true;
      unawaited(_setBrightnessAnimation(false));
    }
    current.value = initial ?? current.value;
    drag.value = current.value;
    if (drag.pendingDy != 0) {
      _updateLevelDrag(drag.pendingDy, immediate: true);
    }
    if (drag.ended) _endLevelDrag();
  }

  void _updateLevelDrag(double dy, {bool immediate = false}) {
    final drag = _levelDrag;
    if (drag == null) {
      if (PlatformUtils.isDesktop) _adjustDesktopVolume(dy);
      return;
    }
    final current = drag.value;
    if (current == null) {
      drag.pendingDy += dy;
      return;
    }

    drag.value = clampDouble(
      current - dy / (maxHeight * (drag.isBrightness ? 3 : 0.5)),
      0.0,
      drag.isBrightness ? 1.0 : plPlayerController.maxVolume,
    );
    if (immediate) {
      _applyLevelDrag(drag);
    } else {
      drag.frameId ??= WidgetsBinding.instance.scheduleFrameCallback((_) {
        drag.frameId = null;
        if (mounted && _levelDrag == drag) _applyLevelDrag(drag);
      });
    }
  }

  void _applyLevelDrag(_LevelDrag drag) {
    if (drag.isBrightness) {
      setBrightness(drag.value!);
    } else {
      plPlayerController.setVolume(drag.value!);
    }
  }

  void _endLevelDrag({bool cancel = false}) {
    final drag = _levelDrag;
    if (drag == null) return;
    if (!cancel && drag.value == null) {
      drag.ended = true;
      return;
    }
    _levelDrag = null;
    if (drag.frameId case final id?) {
      WidgetsBinding.instance.cancelFrameCallbackWithId(id);
      if (!cancel) _applyLevelDrag(drag);
    }
    if (drag.restoreAnimation) {
      unawaited(_setBrightnessAnimation(true));
    }
  }

  void _onScaleUpdate(double scale) {
    if (!plPlayerController.backendBounds.supportsZoomPan) {
      showRestoreScaleBtn.value = false;
      _notifyZoomBlocked();
      return;
    }
    showRestoreScaleBtn.value = scale != 1.0;
  }

  void _onHorizontalDragStart() {
    plPlayerController.onSeekStart(plPlayerController.position.value);
  }

  void _onHorizontalDragUpdate(double dx) {
    final curPos =
        plPlayerController.seekToPos?.inMilliseconds ??
        plPlayerController.seekPosition.value * 1000;
    final posDelta = (plPlayerController.sliderScale * dx / maxWidth).round();
    final newPos = (curPos + posDelta).clamp(
      0,
      plPlayerController.durationInMilliseconds,
    );
    final seconds = newPos ~/ 1000;
    plPlayerController
      ..seekToPos = Duration(milliseconds: newPos)
      ..seekPosition.value = seconds;
    if (!plPlayerController.isFileSource &&
        plPlayerController.showSeekPreview) {
      plPlayerController.updatePreviewIndex(seconds);
    }
  }

  void _onHorizontalDragEnd() {
    if (plPlayerController.seekToPos case final seekToPos?) {
      feedBack();
      plPlayerController
        ..position.value = seekToPos.inSeconds
        ..seekTo(seekToPos)
        ..seekToPos = null;
    } else {
      plPlayerController.position.value =
          plPlayerController.currentPosition.inSeconds;
    }
    plPlayerController.onSeekEnd();
  }

  void _onPanUpdate(ScaleUpdateDetails details) {
    if (_captionDrag) {
      _presentation!.send('captionMove', {'dy':details.localFocalPoint.dy - _initialFocalPoint!.dy});
      return;
    }
    if (_gestureType == null) {
      final cumulativeDelta = details.localFocalPoint - _initialFocalPoint!;
      if (cumulativeDelta.distanceSquared < 1) return;
      final dx = cumulativeDelta.dx.abs();
      final dy = cumulativeDelta.dy.abs();
      if (dx > 3 * dy) {
        _onHorizontalDragStart();
        _gestureType = .horizontal;
      } else if (dy > 3 * dx) {
        if (!plPlayerController.enableSlideVolumeBrightness &&
            !plPlayerController.enableSlideFS) {
          return;
        }

        final double tapPosition = details.localFocalPoint.dx;
        final double sectionWidth = maxWidth / 3;
        if (tapPosition < sectionWidth) {
          if (!plPlayerController.enableSlideVolumeBrightness) {
            return;
          }
          // 左边区域
          if (PlatformUtils.isDesktop) {
            _gestureType = .right;
          } else {
            _gestureType = .left;
          }
        } else if (tapPosition < sectionWidth * 2) {
          if (!plPlayerController.enableSlideFS) {
            return;
          }
          // 全屏
          _gestureType = .center;
        } else {
          if (!plPlayerController.enableSlideVolumeBrightness) {
            return;
          }
          // 右边区域
          _gestureType = .right;
        }
        if (PlatformUtils.isMobile && _gestureType != .center) {
          _startLevelDrag(cumulativeDelta.dy);
        }
      }
      return;
    }

    Offset delta = details.focalPointDelta;

    if (_gestureType == .horizontal) {
      // live模式下禁用
      if (plPlayerController.isLive) return;

      final height = maxHeight * 0.125;
      if (details.localFocalPoint.dy <= height &&
          (details.localFocalPoint.dx >= maxWidth * 0.875 ||
              details.localFocalPoint.dx <= maxWidth * 0.125)) {
        if (!plPlayerController.hasToasted) {
          plPlayerController
            ..seekToPos = null
            ..hasToasted = true
            ..hidePreviewIfNeeded();
          SmartDialog.showAttach(
            targetContext: context,
            alignment: .center,
            usePenetrate: true,
            animationType: .fade,
            maskColor: Colors.transparent,
            displayTime: const Duration(milliseconds: 1500),
            animationTime: const Duration(milliseconds: 200),
            builder: (context) => Container(
              padding: const .symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: const .all(.circular(6)),
                color: colorScheme.secondaryContainer,
              ),
              child: Text(
                '松开手指，取消进退',
                style: TextStyle(color: colorScheme.onSecondaryContainer),
              ),
            ),
          );
        }
        return;
      } else if (plPlayerController.hasToasted) {
        plPlayerController.hasToasted = false;
      }

      _onHorizontalDragUpdate(delta.dx);
    } else if (_gestureType == .left || _gestureType == .right) {
      _updateLevelDrag(delta.dy);
    } else if (_gestureType == .center) {
      // 全屏
      const double threshold = 2.5; // 滑动阈值
      double cumulativeDy = details.localFocalPoint.dy - _initialFocalPoint!.dy;

      void fullScreenTrigger(bool status) {
        plPlayerController.triggerFullScreen(status: status);
      }

      if (cumulativeDy > threshold) {
        _gestureType = .center_down;
        if (isFullScreen ^ plPlayerController.fullScreenGestureReverse) {
          fullScreenTrigger(
            plPlayerController.fullScreenGestureReverse,
          );
        }
      } else if (cumulativeDy < -threshold) {
        _gestureType = .center_up;
        if (!isFullScreen ^ plPlayerController.fullScreenGestureReverse) {
          fullScreenTrigger(
            !plPlayerController.fullScreenGestureReverse,
          );
        }
      }
    }
  }

  void _onPanEnd(ScaleEndDetails details) {
    if (_captionDrag) {
      _presentation!.send('captionEnd');
      _captionDrag = false;
    }
    if (_gestureType == .horizontal) {
      _onHorizontalDragEnd();
    }
    _endLevelDrag();
    _initialFocalPoint = null;
    _gestureType = null;
  }

  void onDoubleTapDownMobile(TapDownDetails details) {
    if (plPlayerController.isLive || plPlayerController.controlsLock.value) {
      return;
    }
    final double tapPosition = details.localPosition.dx;
    final double sectionWidth = maxWidth / 4;
    DoubleTapType type;
    if (tapPosition < sectionWidth) {
      type = DoubleTapType.left;
    } else if (tapPosition < sectionWidth * 3) {
      type = DoubleTapType.center;
    } else {
      type = DoubleTapType.right;
    }
    plPlayerController.doubleTapFuc(type);
  }

  Future<void> _onTapUp(TapUpDetails details) async {
    if (_nativeDanmaku case final adapter?
        when plPlayerController.enableTapDm &&
             plPlayerController.enableShowDanmakuAdaptive.value &&
             !plPlayerController.controlsLock.value) {
      final sequence=++_tapSequence;
      final hit=await adapter.hit(details.localPosition);
      if (!mounted || sequence!=_tapSequence) return;
      if (hit!=null) {
        dy=hit.$1;
        _suspendedDm=hit.$2..suspend=true;
        _dmOffset.value=details.localPosition;
        return;
      }
      _removeDmAction();
    }
    switch (details.kind) {
      case ui.PointerDeviceKind.mouse when PlatformUtils.isDesktop:
        plPlayerController.onDoubleTapCenter();
      default:
        if (_suspendedDm == null) {
          plPlayerController.controls = !plPlayerController.showControls.value;
        } else if (_suspendedDm!.suspend) {
          _dmOffset.value = details.localPosition;
        } else {
          _suspendedDm = null;
        }
    }
  }

  void _onTapDown(TapDownDetails details) {
    if (_nativeDanmaku != null) return;
    final ctr = plPlayerController.danmakuController;
    if (ctr != null) {
      final pos = details.localPosition;
      final res = ctr.findSingleDanmaku(pos);
      if (res != null) {
        final (dy, item) = res;
        if (item != _suspendedDm) {
          _suspendedDm?.suspend = false;
          if (item.content.extra == null) {
            _dmOffset.value = null;
            return;
          }
          _suspendedDm = item..suspend = true;
          this.dy = dy;
        }
      } else {
        _suspendedDm?.suspend = false;
        _dmOffset.value = null;
      }
    }
  }

  void _onDoubleTapDown(TapDownDetails details) {
    switch (details.kind) {
      case ui.PointerDeviceKind.mouse when PlatformUtils.isDesktop:
        plPlayerController.triggerFullScreen(status: !isFullScreen);
      default:
        onDoubleTapDownMobile(details);
    }
  }

  LongPressGestureRecognizer? _longPressRecognizer;
  LongPressGestureRecognizer get longPressRecognizer => _longPressRecognizer ??=
      LongPressGestureRecognizer(
          duration: plPlayerController.enableTapDm
              ? const Duration(milliseconds: 300)
              : null,
        )
        ..onLongPressStart = ((_) =>
            plPlayerController.setLongPressStatus(true))
        ..onLongPressEnd = ((_) => plPlayerController.setLongPressStatus(false))
        ..onLongPressCancel = (() =>
            plPlayerController.setLongPressStatus(false));
  late final ImmediateTapGestureRecognizer _tapGestureRecognizer;
  late final DoubleTapGestureRecognizer _doubleTapGestureRecognizer;
  late final PlayerScaleGestureRecognizer _scaleGestureRecognizer;

  StreamSubscription<bool>? _danmakuListener;

  static const _kOffsetThreshold = 25.0;
  bool _isPositionAllowed(Offset offset) {
    if (offset.dx < _kOffsetThreshold ||
        offset.dy < _kOffsetThreshold ||
        offset.dx > maxWidth - _kOffsetThreshold ||
        offset.dy > maxHeight - _kOffsetThreshold) {
      return false;
    }
    return true;
  }

  /// 鼠标中键/右键全屏切换的挂起项：(进入全屏, 应用内全屏)。
  /// 在鼠标按下时启动原生全屏过渡会与本次点击重叠，窗口可能卡在半过渡状态
  /// 导致鼠标事件失效，因此延后到抬起后执行。
  (bool, bool)? _pendingFullScreenToggle;

  void _onPointerDown(PointerDownEvent event) {
    if (PlatformUtils.isMobile) {
      _activePointers.add(event.pointer);
      if (_activePointers.length >= 2) _notifyZoomBlocked();
    }
    if (PlatformUtils.isDesktop) {
      final buttons = event.buttons;
      final isSecondaryBtn = buttons == kSecondaryMouseButton;
      if (isSecondaryBtn || buttons == kMiddleMouseButton) {
        _pendingFullScreenToggle = (!isFullScreen, isSecondaryBtn);
        return;
      }
    }

    final controlsUnlock = !plPlayerController.controlsLock.value;
    if (PlatformUtils.isMobile) {
      _tapGestureRecognizer.addPointer(event);
      if (controlsUnlock) {
        if (!plPlayerController.isLive) {
          _doubleTapGestureRecognizer.addPointer(event);
          longPressRecognizer.addPointer(event);
        }
        _scaleGestureRecognizer
          ..isPosAllowed = _isPositionAllowed(event.localPosition)
          ..addPointer(event);
      }
    } else if (controlsUnlock) {
      if (plPlayerController.isLive) {
        _doubleTapGestureRecognizer.addPointer(event);
      } else {
        _tapGestureRecognizer.addPointer(event);
        _doubleTapGestureRecognizer.addPointer(event);
        longPressRecognizer.addPointer(event);
      }
      _scaleGestureRecognizer.addPointer(event);
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    _activePointers.remove(event.pointer);
    final pending = _pendingFullScreenToggle;
    if (pending == null || event.buttons != 0) {
      return;
    }
    _pendingFullScreenToggle = null;
    if (isFullScreen && plPlayerController.controlsLock.value) {
      plPlayerController
        ..controlsLock.value = false
        ..showControls.value = false;
    }
    plPlayerController.triggerFullScreen(
      status: pending.$1,
      inAppFullScreen: pending.$2,
    );
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _activePointers.remove(event.pointer);
    _endLevelDrag(cancel: true);
    _pendingFullScreenToggle = null;
  }

  void _onPointerPanZoomUpdate(PointerPanZoomUpdateEvent event) {
    if (plPlayerController.controlsLock.value) return;
    if ((videoController is IosVideoOutput ||
            plPlayerController.iosViewport != null) &&
        (event.scale != 1 ||
            !_iosGeometry.value.isDefault ||
            plPlayerController.iosViewport?.adjusted == true)) {
      if (_gestureType == .horizontal) _onHorizontalDragEnd();
      _gestureType = null;
      return;
    }
    if (event.scale != 1.0 &&
        !plPlayerController.backendBounds.supportsZoomPan) {
      _notifyZoomBlocked();
      return;
    }
    if (_gestureType == null) {
      final pan = event.pan;
      if (pan.distanceSquared < 1) return;
      final dx = pan.dx.abs();
      final dy = pan.dy.abs();
      if (dx > 3 * dy) {
        _onHorizontalDragStart();
        _gestureType = .horizontal;
      } else if (dy > 3 * dx) {
        _gestureType = .right;
      }
      return;
    }

    if (_gestureType == .horizontal) {
      if (plPlayerController.isLive) return;

      _onHorizontalDragUpdate(event.localPanDelta.dx);
    } else if (_gestureType == .right) {
      if (!plPlayerController.enableSlideVolumeBrightness) {
        return;
      }

      _adjustDesktopVolume(event.localPanDelta.dy);
    }
  }

  void _adjustDesktopVolume(double dy) {
    EasyThrottle.throttle(
      'setVolume',
      const Duration(milliseconds: 20),
      () => plPlayerController.setVolume(
        clampDouble(
          plPlayerController.volume.value - dy / (maxHeight * 0.5),
          0.0,
          plPlayerController.maxVolume,
        ),
      ),
    );
  }

  void _onPointerPanZoomEnd(PointerPanZoomEndEvent event) {
    if (_gestureType == .horizontal) {
      _onHorizontalDragEnd();
    }
    _gestureType = null;
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final offset = -event.scrollDelta.dy / 4000;
      final volume = clampDouble(
        plPlayerController.volume.value + offset,
        0.0,
        plPlayerController.maxVolume,
      );
      plPlayerController.setVolume(volume);
    }
  }

  Widget _buildWindowsVideo(WindowsOutput output) {
    // Rebuild once the verified output becomes visible so the first frame is
    // used to read dimensions/PAR and the pending geometry can be applied.
    return ValueListenableBuilder<bool>(
      valueListenable: output.ready,
      builder: (context, _, _) => LayoutBuilder(
        builder: (context, constraints) {
          _scheduleNativeGeometrySync(
            output,
            _windowsGeometry,
            constraints.biggest,
            () => output.ready.value,
          );
          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerSignal: _onWindowsPointerSignal,
            onPointerPanZoomStart: _onWindowsPointerPanZoomStart,
            onPointerPanZoomUpdate: _onWindowsPointerPanZoomUpdate,
            onPointerPanZoomEnd: _onWindowsPointerPanZoomEnd,
            onPointerDown: _onWindowsPointerDown,
            onPointerMove: _onWindowsPointerMove,
            onPointerUp: _onWindowsPointerUp,
            onPointerCancel: _onWindowsPointerCancel,
            child: ClipRect(
              child: WindowsVideoArea(output, key: ObjectKey(output)),
            ),
          );
        },
      ),
    );
  }

  void _scheduleNativeGeometrySync(
    Object output,
    WindowsGeometryStore geometry,
    Size viewport,
    bool Function() ready,
  ) {
    if (_nativeGeometrySyncScheduled) return;
    _nativeGeometrySyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _nativeGeometrySyncScheduled = false;
      if (mounted) _syncNativeGeometry(output, geometry, viewport, ready);
    });
  }

  void _syncNativeGeometry(
    Object output,
    WindowsGeometryStore geometry,
    Size viewport,
    bool Function() ready,
  ) {
    final player = plPlayerController.videoPlayerController;
    bool currentAndReady() =>
        mounted &&
        identical(plPlayerController.videoController, output) &&
        ready();
    if (player == null ||
        !viewport.isFinite ||
        viewport.isEmpty ||
        !currentAndReady()) {
      return;
    }
    geometry
      ..bind(player, ready: currentAndReady)
      ..updateViewport(viewport);
    final info = geometry.refreshVideoInfo();
    _nativeGeometryRetry?.cancel();
    if (info != null) {
      _nativeGeometryRetries = 0;
    } else if (mounted && _nativeGeometryRetries < 20) {
      _nativeGeometryRetries++;
      _nativeGeometryRetry = Timer(const Duration(milliseconds: 250), () {
        if (mounted) _syncNativeGeometry(output, geometry, viewport, ready);
      });
    }
  }

  void _onWindowsGeometryChanged() {
    if (!mounted || !plPlayerController.nativeHdr) return;
    showRestoreScaleBtn.value = !_windowsGeometry.value.isDefault;
  }

  void _onIosGeometryChanged() {
    if (mounted) showRestoreScaleBtn.value = !_iosGeometry.value.isDefault;
  }

  bool get _iosGestureReady {
    if (plPlayerController.iosViewport != null) {
      return !plPlayerController.controlsLock.value &&
          plPlayerController.backendBounds.supportsZoomPan;
    }
    final output = videoController;
    return output is IosVideoOutput &&
        !plPlayerController.controlsLock.value &&
        plPlayerController.isIosGeometryReady(output);
  }

  void _onIosMultiTouchStart(ScaleStartDetails _) {
    _iosZoomGestureStart = _iosGestureReady
        ? plPlayerController.iosViewport != null
              ? 1
              : _iosGeometry.value.zoom
        : null;
  }

  void _onIosMultiTouchUpdate(ScaleUpdateDetails details) {
    final start = _iosZoomGestureStart;
    if (start == null || !_iosGestureReady || details.pointerCount < 2) return;
    final flipX = plPlayerController.flipX.value;
    final flipY = plPlayerController.flipY.value;
    final previous = details.localFocalPoint - details.focalPointDelta;
    final delta = details.focalPointDelta;
    if (plPlayerController.iosViewport case final viewport?) {
      _iosZoomGestureStart = details.scale;
      viewport
          .pinch(details.scale / start, previous, details.localFocalPoint)
          .then((adjusted) {
            if (mounted && identical(plPlayerController.iosViewport, viewport)) {
              showRestoreScaleBtn.value = adjusted;
            }
          });
      return;
    }
    _iosGeometry
      ..zoomAt(
        start * details.scale,
        focal: Offset(
          flipX ? maxWidth - previous.dx : previous.dx,
          flipY ? maxHeight - previous.dy : previous.dy,
        ),
      )
      ..panBy(
        Offset(flipX ? -delta.dx : delta.dx, flipY ? -delta.dy : delta.dy),
      );
  }

  void _onIosMultiTouchEnd(ScaleEndDetails _) {
    _iosZoomGestureStart = null;
  }

  void _onWindowsPointerDown(PointerDownEvent event) {
    if (PlatformUtils.isDesktop &&
        !plPlayerController.controlsLock.value &&
        HardwareKeyboard.instance.isControlPressed &&
        event.buttons == kPrimaryButton) {
      _windowsPanning = true;
      _windowsPanLast = event.localPosition;
      return;
    }
    _onPointerDown(event);
  }

  void _onWindowsPointerMove(PointerMoveEvent event) {
    final previous = _windowsPanLast;
    if (!_windowsPanning || previous == null) return;
    _windowsPanLast = event.localPosition;
    _windowsGeometry.panBy(event.localPosition - previous);
  }

  void _onWindowsPointerUp(PointerUpEvent event) {
    if (_windowsPanning) {
      _windowsPanning = false;
      _windowsPanLast = null;
      return;
    }
    _onPointerUp(event);
  }

  void _onWindowsPointerCancel(PointerCancelEvent event) {
    _windowsPanning = false;
    _windowsPanLast = null;
    _windowsZoomGestureStart = null;
    _onPointerCancel(event);
  }

  void _onWindowsPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent && !plPlayerController.controlsLock.value) {
      if (HardwareKeyboard.instance.isControlPressed) {
        final factor = math.exp(-event.scrollDelta.dy / 600);
        _windowsGeometry.zoomAt(
          _windowsGeometry.value.zoom * factor,
          focal: event.localPosition,
        );
        return;
      }
      if (HardwareKeyboard.instance.isShiftPressed ||
          HardwareKeyboard.instance.isAltPressed) {
        final delta = -event.scrollDelta.dy;
        _windowsGeometry.panBy(
          HardwareKeyboard.instance.isShiftPressed
              ? Offset(delta, 0)
              : Offset(0, delta),
        );
        return;
      }
    }
    if (plPlayerController.enableScrollVolume) _onPointerSignal(event);
  }

  void _onWindowsPointerPanZoomStart(PointerPanZoomStartEvent event) {
    if (plPlayerController.controlsLock.value) return;
    _windowsZoomGestureStart = _windowsGeometry.value.zoom;
  }

  void _onWindowsPointerPanZoomUpdate(PointerPanZoomUpdateEvent event) {
    if (plPlayerController.controlsLock.value) return;
    final start = _windowsZoomGestureStart;
    if (start != null && event.scale != 1.0) {
      _windowsGeometry.zoomAt(
        start * event.scale,
        focal: event.localPosition,
      );
      return;
    }
    if (HardwareKeyboard.instance.isControlPressed) {
      _windowsGeometry.panBy(event.localPanDelta);
      return;
    }
    _onPointerPanZoomUpdate(event);
  }

  void _onWindowsPointerPanZoomEnd(PointerPanZoomEndEvent event) {
    _windowsZoomGestureStart = null;
    _onPointerPanZoomEnd(event);
  }

  @override
  Widget build(BuildContext context) {
    maxWidth = widget.maxWidth;
    maxHeight = widget.maxHeight;
    if (widget.onManualStart != null) return _buildIosPoster();
    if (_presentation?.interactive == true) return _buildIosPlayer();
    final isFullScreen = this.isFullScreen;
    final primary = isFullScreen && colorScheme.isLight
        ? colorScheme.inversePrimary
        : colorScheme.primary;
    late final thumbGlowColor = primary.withAlpha(80);
    late final bufferedBarColor = primary.withValues(alpha: 0.4);
    const TextStyle textStyle = TextStyle(
      color: Colors.white,
      fontSize: 12,
    );
    final isLive = plPlayerController.isLive;
    final detailController = widget.videoDetailController;
    final backend = plPlayerController.playbackBackend;
    // 受控验证（P8 本地样片、P9 在线双轨）不挂原视频字幕，也不触碰原字幕网络。
    final isVerificationSession =
        plPlayerController.isVerificationSession ||
        plPlayerController.isLocalVerification ||
        (detailController?.isLocalVerificationActive ?? false);
    final hasFormalSystemSession =
        detailController != null &&
        backend == PlaybackBackend.avPlayerFormal &&
        plPlayerController.systemFor(detailController.videoPlayerKey) != null;
    final useFlutterSubtitle =
        !isLive &&
        detailController != null &&
        !isVerificationSession &&
        (hasFormalSystemSession || backend == PlaybackBackend.iosMpvEdr);

    final child = Stack(
      fit: StackFit.passthrough,
      key: _playerKey,
      children: <Widget>[
        if (videoController is WindowsOutput)
          Positioned.fill(
            child: _buildWindowsVideo(videoController as WindowsOutput),
          )
        else
          _videoWidget,

        if (widget.danmuWidget case final danmaku?)
          Positioned.fill(top: 4, child: _nativeDanmaku == null ? danmaku
              : IosDanmakuScope(adapter:_nativeDanmaku!,child:danmaku)),

        if (_presentation case final view?)
          Positioned.fill(child: _iosOverlays(view))
        else if (detailController case final detail? when useFlutterSubtitle)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !plPlayerController.enableDragSubtitle,
              child: Obx(() {
                final document =
                    detail.vttSubtitlesIndex.value > 0 &&
                        detail.cid.value == plPlayerController.cid
                    ? detail.subtitleDocument.value
                    : null;
                return FlutterSubtitleView(
                  controller: plPlayerController,
                  document: document,
                  configuration: plPlayerController.subtitleConfig.value,
                  playbackSpeed: plPlayerController.playbackSpeed,
                  delay: Duration(milliseconds: detail.subtitleDelayMs.value),
                  enableDragSubtitle: plPlayerController.enableDragSubtitle,
                  onUpdatePadding: plPlayerController.onUpdatePadding,
                );
              }),
            ),
          ),
        if (videoController case final subtitleController?
            when _presentation == null && !isLive && !useFlutterSubtitle)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !plPlayerController.enableDragSubtitle,
              child: Obx(
                () => SubtitleView(
                  controller: subtitleController,
                  configuration: plPlayerController.subtitleConfig.value,
                  enableDragSubtitle: plPlayerController.enableDragSubtitle,
                  onUpdatePadding: plPlayerController.onUpdatePadding,
                ),
              ),
            ),
          ),

        if (plPlayerController.enableTapDm)
          Obx(
            () {
              if (!plPlayerController.enableShowDanmakuAdaptive.value) {
                return const SizedBox.shrink();
              }
              final dmOffset = _dmOffset.value;
              if (dmOffset != null && _suspendedDm != null) {
                return _buildDmAction(_suspendedDm!, dmOffset);
              }
              return const SizedBox.shrink();
            },
          ),

        /// 长按倍速 toast
        if (!isLive)
          IgnorePointer(
            ignoring: true,
            child: Align(
              alignment: Alignment.topCenter,
              child: FractionalTranslation(
                translation: isFullScreen
                    ? const Offset(0.0, 1.2)
                    : const Offset(0.0, 0.8),
                child: Obx(
                  () => AnimatedOpacity(
                    curve: Curves.easeInOut,
                    opacity: plPlayerController.longPressStatus.value
                        ? 1.0
                        : 0.0,
                    duration: const Duration(milliseconds: 150),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: const BoxDecoration(
                        color: Color(0x88000000),
                        borderRadius: BorderRadius.all(Radius.circular(16)),
                      ),
                      child: Obx(
                        () => Text(
                          Platform.isIOS
                              ? '${plPlayerController.playbackSpeed}倍速中'
                              : '${plPlayerController.enableAutoLongPressSpeed ? (plPlayerController.longPressStatus.value ? plPlayerController.lastPlaybackSpeed : plPlayerController.playbackSpeed) * 2 : plPlayerController.longPressSpeed}倍速中',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

        /// 时间进度 toast
        if (!isLive)
          IgnorePointer(
            ignoring: true,
            child: Align(
              alignment: Alignment.topCenter,
              child: FractionalTranslation(
                translation: isFullScreen
                    ? const Offset(0.0, 1.2)
                    : const Offset(0.0, 0.8),
                child: Obx(
                  () => AnimatedOpacity(
                    curve: Curves.easeInOut,
                    opacity:
                        plPlayerController.isSeeking.value &&
                            plPlayerController.hoverDx == null
                        ? 1.0
                        : 0.0,
                    duration: const Duration(milliseconds: 150),
                    child: Container(
                      decoration: const BoxDecoration(
                        color: Color(0x88000000),
                        borderRadius: BorderRadius.all(Radius.circular(64)),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        spacing: 2,
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Obx(
                            () => Text(
                              DurationUtils.formatDuration(
                                plPlayerController.seekPosition.value,
                              ),
                              style: textStyle,
                            ),
                          ),
                          const Text('/', style: textStyle),
                          Obx(
                            () => Text(
                              DurationUtils.formatDuration(
                                plPlayerController.duration.value,
                              ),
                              style: textStyle,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

        /// 音量🔊 控制条展示
        IgnorePointer(
          ignoring: true,
          child: Align(
            alignment: Alignment.center,
            child: Obx(
              () {
                final volume = plPlayerController.volume.value;
                final visible = plPlayerController.volumeIndicator.value;
                return AnimatedOpacity(
                  curve: Curves.easeInOut,
                  opacity: visible ? 1.0 : 0.0,
                  duration: visible && PlatformUtils.isMobile
                      ? Duration.zero
                      : const Duration(milliseconds: 150),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: const BoxDecoration(
                      color: Color(0x88000000),
                      borderRadius: BorderRadius.all(Radius.circular(64)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Icon(
                          volume == 0.0
                              ? Icons.volume_off
                              : volume < 0.5
                              ? Icons.volume_down
                              : Icons.volume_up,
                          color: Colors.white,
                          size: 20.0,
                        ),
                        const SizedBox(width: 2.0),
                        Text(
                          '${(volume * 100.0).round()}%',
                          style: const TextStyle(
                            fontSize: 13.0,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),

        /// 亮度🌞 控制条展示
        IgnorePointer(
          ignoring: true,
          child: Align(
            alignment: Alignment.center,
            child: Obx(
              () => AnimatedOpacity(
                curve: Curves.easeInOut,
                opacity: _brightnessIndicator.value ? 1.0 : 0.0,
                duration: _brightnessIndicator.value
                    ? Duration.zero
                    : const Duration(milliseconds: 150),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0x88000000),
                    borderRadius: BorderRadius.all(Radius.circular(64)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Icon(
                        _brightnessValue.value < 1.0 / 3.0
                            ? Icons.brightness_low
                            : _brightnessValue.value < 2.0 / 3.0
                            ? Icons.brightness_medium
                            : Icons.brightness_high,
                        color: Colors.white,
                        size: 18.0,
                      ),
                      const SizedBox(width: 2.0),
                      Text(
                        '${(_brightnessValue.value * 100.0).round()}%',
                        style: const TextStyle(
                          fontSize: 13.0,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),

        // 头部、底部控制条
        PlayerControlBars(
          controller: _animationController,
          isFullScreen: isFullScreen,
          removeSafeArea: plPlayerController.removeSafeArea,
          useBottomSafeArea: Platform.isIOS && !isLive,
          header: plPlayerController.isDesktopPip
              ? GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onPanStart: (_) =>
                      WindowController.instance.window?.startDragging(),
                  child: widget.headerControl,
                )
              : widget.headerControl,
          bottom:
              widget.bottomControl ??
              BottomControl(
                maxWidth: maxWidth,
                isFullScreen: isFullScreen,
                animCtr: _animationController,
                controller: plPlayerController,
                videoDetailController: videoDetailController,
                buildBottomControl: () => buildBottomControl(
                  videoDetailController,
                  maxWidth > maxHeight,
                ),
              ),
        ),

        // Positioned(
        //   right: 25,
        //   top: 125,
        //   child: FilledButton.tonal(
        //     onPressed: () {
        //       transformationController.value = Matrix4.identity()
        //         ..translate(0.5, 0.5)
        //         ..scale(0.5)
        //         ..translate(-0.5, -0.5);

        //       showRestoreScaleBtn.value = true;
        //     },
        //     child: const Text('scale'),
        //   ),
        // ),
        Obx(
          () =>
              showRestoreScaleBtn.value && plPlayerController.showControls.value
              ? Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 95),
                    child: FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: colorScheme.secondaryContainer
                            .withValues(alpha: 0.8),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.all(15),
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.all(
                            Radius.circular(6),
                          ),
                        ),
                      ),
                      onPressed: () async {
                        showRestoreScaleBtn.value = false;
                        if (videoController is WindowsOutput) {
                          _windowsGeometry.reset();
                          return;
                        }
                        if (plPlayerController.iosViewport
                            case final viewport?) {
                          viewport.reset();
                          return;
                        }
                        if (videoController is IosVideoOutput) {
                          _iosGeometry.reset();
                          return;
                        }
                        final animController = AnimationController(
                          vsync: this,
                          duration: const Duration(milliseconds: 255),
                        );
                        final anim = animController.drive(
                          Matrix4Tween(
                            begin: _transformationController.value,
                            end: Matrix4.identity(),
                          ).chain(CurveTween(curve: Curves.easeOut)),
                        );
                        void listener() {
                          _transformationController.value = anim.value;
                        }

                        animController.addListener(listener);
                        await animController.forward(from: 0);
                        animController
                          ..removeListener(listener)
                          ..dispose();
                      },
                      child: const Text('还原屏幕'),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),

        /// 进度条 live模式下禁用
        if (!isLive)
          Positioned(
            bottom: -2.2,
            left: 0,
            right: 0,
            child: Obx(
              () {
                final showControls = plPlayerController.showControls.value;
                final bool offstage;
                switch (plPlayerController.progressType) {
                  case .alwaysShow:
                    offstage = showControls;
                  case .alwaysHide:
                    if (!plPlayerController.isSeeking.value) {
                      return const SizedBox.shrink();
                    }
                    offstage = showControls;
                  case .onlyShowFullScreen:
                    offstage =
                        showControls ||
                        (!isFullScreen && !plPlayerController.isSeeking.value);
                  case .onlyHideFullScreen:
                    offstage =
                        showControls ||
                        (isFullScreen && !plPlayerController.isSeeking.value);
                }
                return Offstage(
                  offstage: offstage,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.bottomCenter,
                    children: [
                      Obx(
                        () => ProgressBar(
                          progress: plPlayerController.progress,
                          buffered: plPlayerController.buffered.value,
                          total: plPlayerController.duration.value,
                          progressBarColor: primary,
                          baseBarColor: const Color(0x33FFFFFF),
                          bufferedBarColor: bufferedBarColor,
                          thumbColor: primary,
                          thumbGlowColor: thumbGlowColor,
                          barHeight: 3.5,
                          thumbRadius: 2.5,
                        ),
                      ),
                      if (plPlayerController.enableBlock &&
                          videoDetailController.segmentProgressList.isNotEmpty)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0.75,
                          child: SegmentProgressBar(
                            segments: videoDetailController.segmentProgressList,
                          ),
                        ),
                      if (plPlayerController.showViewPoints &&
                          videoDetailController.viewPointList.isNotEmpty &&
                          videoDetailController.showVP.value)
                        Padding(
                          padding: const .only(bottom: 4.25),
                          child: ViewPointSegmentProgressBar(
                            segments: videoDetailController.viewPointList,
                            onSeek: PlatformUtils.isMobile
                                ? (position) {
                                    if (!plPlayerController
                                        .controlsLock
                                        .value) {
                                      plPlayerController.seekTo(position);
                                    }
                                  }
                                : null,
                          ),
                        ),
                      if (plPlayerController.showDmChart &&
                          videoDetailController.showDmTrendChart.value)
                        if (videoDetailController.dmTrend.value?.dataOrNull
                            case final list?)
                          buildDmChart(primary, list, videoDetailController),
                    ],
                  ),
                );
              },
            ),
          ),

        if (!isLive && plPlayerController.showSeekPreview)
          buildSeekPreviewWidget(
            plPlayerController,
            maxWidth,
            maxHeight,
            () => mounted,
          ),

        if (isFullScreen || plPlayerController.isDesktopPip) ...[
          // 锁
          if (plPlayerController.showFsLockBtn)
            ViewSafeArea(
              right: false,
              left: !plPlayerController.removeSafeArea,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionalTranslation(
                  translation: const Offset(1, -0.4),
                  child: Obx(
                    () => Offstage(
                      offstage: !plPlayerController.showControls.value,
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          color: Color(0x45000000),
                          borderRadius: BorderRadius.all(Radius.circular(8)),
                        ),
                        child: Obx(() {
                          final controlsLock =
                              plPlayerController.controlsLock.value;
                          return ComBtn(
                            tooltip: controlsLock ? '解锁' : '锁定',
                            icon: controlsLock
                                ? const Icon(
                                    FontAwesomeIcons.lock,
                                    size: 15,
                                    color: Colors.white,
                                  )
                                : const Icon(
                                    FontAwesomeIcons.lockOpen,
                                    size: 15,
                                    color: Colors.white,
                                  ),
                            onTap: () =>
                                plPlayerController.onLockControl(!controlsLock),
                          );
                        }),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // 截图
          if (plPlayerController.showFsScreenshotBtn)
            ViewSafeArea(
              left: false,
              right: !plPlayerController.removeSafeArea,
              child: Obx(
                () => Align(
                  alignment: Alignment.centerRight,
                  child: FractionalTranslation(
                    translation: const Offset(-1, -0.4),
                    child: Offstage(
                      offstage: !plPlayerController.showControls.value,
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          color: Color(0x45000000),
                          borderRadius: BorderRadius.all(Radius.circular(8)),
                        ),
                        child: ComBtn(
                          tooltip: '截图',
                          icon: const Icon(
                            Icons.photo_camera,
                            size: 20,
                            color: Colors.white,
                          ),
                          onLongPress:
                              (Platform.isAndroid || kDebugMode) && !isLive
                              ? _screenshotWebp
                              : null,
                          onTap: plPlayerController.takeScreenshot,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],

        Obx(() {
          final buffering = plPlayerController.isBuffering.value;
          if (plPlayerController.dataStatus.loading ||
              (buffering && plPlayerController.playerStatus.isPlaying)) {
            return PlayerBuffering(
              buffered: buffering ? plPlayerController.buffered.value : null,
              onTap: plPlayerController.refreshPlayer,
            );
          }
          return const SizedBox.shrink();
        }),

        /// 点击 快进/快退
        if (!isLive)
          Obx(() {
            final mountSeekBackwardButton =
                plPlayerController.mountSeekBackwardButton.value;
            final mountSeekForwardButton =
                plPlayerController.mountSeekForwardButton.value;
            return mountSeekBackwardButton || mountSeekForwardButton
                ? Positioned.fill(
                    child: Row(
                      children: [
                        if (mountSeekBackwardButton)
                          Expanded(
                            child: TweenAnimationBuilder<double>(
                              tween: Tween<double>(begin: 0.0, end: 1.0),
                              duration: const Duration(milliseconds: 500),
                              builder: (context, value, child) => Opacity(
                                opacity: value,
                                child: child,
                              ),
                              child: BackwardSeekIndicator(
                                duration:
                                    plPlayerController.fastForBackwardDuration,
                                onSubmitted: (Duration value) {
                                  plPlayerController
                                    ..mountSeekBackwardButton.value = false
                                    ..onBackward(value);
                                },
                              ),
                            ),
                          ),
                        const Spacer(flex: 2),
                        if (mountSeekForwardButton)
                          Expanded(
                            child: TweenAnimationBuilder<double>(
                              tween: Tween<double>(begin: 0.0, end: 1.0),
                              duration: const Duration(milliseconds: 500),
                              builder: (context, value, child) => Opacity(
                                opacity: value,
                                child: child,
                              ),
                              child: ForwardSeekIndicator(
                                duration:
                                    plPlayerController.fastForBackwardDuration,
                                onSubmitted: (Duration value) {
                                  plPlayerController
                                    ..mountSeekForwardButton.value = false
                                    ..onForward(value);
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                  )
                : const SizedBox.shrink();
          }),
      ],
    );
    if (PlatformUtils.isDesktop) {
      return Obx(
        () => MouseRegion(
          cursor: !plPlayerController.showControls.value && isFullScreen
              ? SystemMouseCursors.none
              : MouseCursor.defer,
          onEnter: (_) => plPlayerController.controls = true,
          onHover: (_) => plPlayerController.controls = true,
          onExit: (_) => plPlayerController.controls =
              widget.videoDetailController?.showSteinEdgeInfo.value ?? false,
          child: child,
        ),
      );
    }
    return child;
  }

  Widget get _videoWidget {
    final texture = videoController;
    final iosNative =
        texture is IosVideoOutput || plPlayerController.iosViewport != null;
    final native = texture == null || iosNative;
    if (texture is IosVideoOutput && plPlayerController.iosViewport == null) {
      _scheduleNativeGeometrySync(
        texture,
        _iosGeometry,
        Size(maxWidth, maxHeight),
        () => plPlayerController.isIosGeometryReady(texture),
      );
    }
    return Container(
      clipBehavior: .none,
      width: maxWidth,
      height: maxHeight,
      color: native ? Colors.transparent : widget.fill,
      child: Obx(
        () {
          final bounds = plPlayerController.backendBounds;
          return MouseInteractiveViewer(
            scaleEnabled:
                !iosNative &&
                !plPlayerController.controlsLock.value &&
                bounds.supportsZoomPan,
            pointerSignalFallback: plPlayerController.enableScrollVolume
                ? _onPointerSignal
                : null,
            onPointerPanZoomUpdate: _onPointerPanZoomUpdate,
            onPointerPanZoomEnd: _onPointerPanZoomEnd,
            onPointerDown: _onPointerDown,
            onPointerUp: _onPointerUp,
            onPointerCancel: _onPointerCancel,
            onMultiTouchStart: iosNative ? _onIosMultiTouchStart : null,
            onMultiTouchUpdate: iosNative ? _onIosMultiTouchUpdate : null,
            onMultiTouchEnd: iosNative ? _onIosMultiTouchEnd : null,
            onPanStart: _onPanStart,
            onPanUpdate: _onPanUpdate,
            onPanEnd: _onPanEnd,
            onScaleUpdate: _onScaleUpdate,
            scaleGestureRecognizer: _scaleGestureRecognizer,
            panEnabled: false,
            minScale: plPlayerController.enableShrinkVideoSize ? 0.75 : 1,
            maxScale: 2.0,
            boundaryMargin: plPlayerController.enableShrinkVideoSize
                ? const .all(double.infinity)
                : .zero,
            panAxis: .aligned,
            transformationController: _transformationController,
            childKey: _videoKey,
            child: RepaintBoundary(
              key: _videoKey,
              child: texture is IosSdrOutput
                  ? plPlayerController.iosSurface(
                      texture.buildView(),
                      alignment: widget.alignment,
                    )
                  : native
                  ? const ColoredBox(color: Colors.transparent)
                  : Obx(
                      () {
                        final videoFit = plPlayerController.videoFit.value;
                        return Transform.flip(
                          flipX: plPlayerController.flipX.value,
                          flipY: plPlayerController.flipY.value,
                          child: FittedBox(
                            fit: videoFit.boxFit,
                            alignment: widget.alignment,
                            child: SimpleVideo(
                              controller: texture,
                              fill: widget.fill,
                              aspectRatio: videoFit.aspectRatio,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          );
        },
      ),
    );
  }

  bool _isHdrVideoItem(VideoItem item) => !TrackSelection.ordinary(item);

  String? _webpVideoUrl(VideoItem item) {
    final direct = item.baseUrl?.trim();
    if (direct != null && direct.isNotEmpty) return direct;
    final urls = item.playUrls.toList();
    if (urls.isEmpty) return null;
    try {
      final selected = VideoUtils.getCdnUrl(urls).trim();
      return selected.isEmpty ? null : selected;
    } on Object {
      return null;
    }
  }

  Future<void> _screenshotWebp() async {
    final ctr = plPlayerController;
    final detail = videoDetailController;
    final videoInfo = detail.data;
    final tracks = videoInfo.dash?.video;
    if (tracks == null || tracks.isEmpty) {
      SmartDialog.showToast('没有可导出的视频轨道');
      return;
    }
    final ids = tracks.availableVideoQualities;
    if (ids.isEmpty) {
      SmartDialog.showToast('没有可导出的视频轨道');
      return;
    }
    late final VideoItem video;
    try {
      video = detail.findVideoByQa(ids.min);
    } catch (_) {
      SmartDialog.showToast('无法确定要导出的视频轨道');
      return;
    }
    String? url = _webpVideoUrl(video);
    if (url == null) {
      SmartDialog.showToast('缺少视频地址，无法导出');
      return;
    }
    bool sourceHdr = _isHdrVideoItem(video);
    final initialSupport = ctr.backendBounds.webpExport(sourceHdr: sourceHdr);
    if (!initialSupport.supported) {
      SmartDialog.showToast(initialSupport.reason ?? '当前输出不支持导出动态截图');
      return;
    }

    final session = ctr.playbackSessionId;
    final contentCid = detail.cid.value;
    final contentBvid = detail.bvid;
    final contentAid = detail.aid;
    final backend = ctr.backendBounds.backend;
    final firstVideo = detail.firstVideo;
    bool stillCurrent() =>
        mounted &&
        !detail.isClosed &&
        detail.cid.value == contentCid &&
        detail.bvid == contentBvid &&
        detail.aid == contentAid &&
        identical(detail.firstVideo, firstVideo) &&
        identical(detail.data, videoInfo) &&
        ctr.playbackSessionId == session &&
        ctr.backendBounds.backend == backend;

    final theme = Theme.of(context);
    final currentPos = ctr.positionInMilliseconds / 1000.0;
    final duration = ctr.durationInMilliseconds / 1000.0;
    final segment = Pair(first: currentPos, second: currentPos);
    final model = PostSegmentModel(
      segment: segment,
      category: SegmentType.sponsor,
      actionType: ActionType.skip,
    );
    final wasPlaying = ctr.enginePlaying;
    if (wasPlaying) {
      try {
        await ctr.pause();
      } on Object {
        // 暂停失败仍允许继续选择片段，只是结束时无需恢复播放。
      }
      if (!stillCurrent()) return;
    }
    Future<void> restorePlayback() async {
      if (wasPlaying && stillCurrent() && !ctr.enginePlaying) {
        await ctr.play();
      }
    }

    VideoQuality qa = video.quality;
    WebpPreset preset = WebpPreset.def;
    final formats = videoInfo.supportFormats ?? const <FormatItem>[];

    if (!mounted) return;
    final success =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('动态截图'),
            content: Column(
              spacing: 12,
              mainAxisSize: MainAxisSize.min,
              children: [
                PostPanel.segmentWidget(
                  theme,
                  item: model,
                  currentPos: () => currentPos,
                  videoDuration: duration,
                ),
                PopupMenuText<int>(
                  title: '选择画质',
                  value: () => qa.code,
                  onSelected: (value) {
                    final VideoItem candidate;
                    try {
                      candidate = detail.findVideoByQa(value);
                    } catch (_) {
                      SmartDialog.showToast('所选画质不可用');
                      return false;
                    }
                    final candidateUrl = _webpVideoUrl(candidate);
                    if (candidateUrl == null) {
                      SmartDialog.showToast('所选画质缺少视频地址，无法导出');
                      return false;
                    }
                    final candidateHdr = _isHdrVideoItem(candidate);
                    final support = ctr.backendBounds.webpExport(
                      sourceHdr: candidateHdr,
                    );
                    if (!support.supported) {
                      SmartDialog.showToast(
                        support.reason ?? '当前输出不支持导出该轨道',
                      );
                      return false;
                    }
                    url = candidateUrl;
                    qa = candidate.quality;
                    sourceHdr = candidateHdr;
                    return false;
                  },
                  itemBuilder: (context) => formats
                      .map(
                        (i) => PopupMenuItem<int>(
                          enabled: i.quality != null && ids.contains(i.quality),
                          value: i.quality ?? -1,
                          child: Text(i.newDesc ?? ''),
                        ),
                      )
                      .toList(),
                  getSelectTitle: (_) => qa.shortDesc,
                ),
                PopupMenuText<WebpPreset>(
                  title: 'webp预设',
                  value: () => preset,
                  onSelected: (value) {
                    preset = value;
                    return false;
                  },
                  itemBuilder: (context) => WebpPreset.values
                      .map(
                        (i) => PopupMenuItem<WebpPreset>(
                          value: i,
                          child: Text(i.name),
                        ),
                      )
                      .toList(),
                  getSelectTitle: (i) => '${i.name}(${i.desc})',
                ),
                Text(
                  '*转码使用CPU，速度可能慢于播放，请不要选择过长的时间段或过高画质',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: Get.back,
                child: Text(
                  '取消',
                  style: TextStyle(
                    color: theme.colorScheme.outline,
                  ),
                ),
              ),
              TextButton(
                onPressed: () {
                  if (segment.first < segment.second) {
                    Get.back(result: true);
                  }
                },
                child: const Text('确定'),
              ),
            ],
          ),
        ) ??
        false;
    if (!mounted) return;
    if (!stillCurrent()) {
      if (success) {
        SmartDialog.showToast('播放内容已变化，已取消导出');
      }
      return;
    }
    if (!success) {
      await restorePlayback();
      return;
    }
    final exportUrl = url;
    if (exportUrl == null || exportUrl.trim().isEmpty) {
      SmartDialog.showToast('缺少视频地址，无法导出');
      await restorePlayback();
      return;
    }
    if (!segment.first.isFinite ||
        !segment.second.isFinite ||
        segment.first < 0 ||
        segment.second <= segment.first) {
      SmartDialog.showToast('导出时间段无效');
      await restorePlayback();
      return;
    }
    final exportBounds = ctr.backendBounds;
    final exportSupport = exportBounds.webpExport(sourceHdr: sourceHdr);
    if (!exportSupport.supported) {
      SmartDialog.showToast(exportSupport.reason ?? '当前输出不支持导出动态截图');
      await restorePlayback();
      return;
    }

    final progress = 0.0.obs;
    final baseName =
        '$contentCid-${segment.first.toStringAsFixed(3)}_${segment.second.toStringAsFixed(3)}';
    final name = '$baseName.webp';
    var file = '';
    var attempt = 0;
    do {
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final suffix = attempt == 0 ? '$stamp' : '${stamp}_$attempt';
      file = '$tmpDirPath/${baseName}_$suffix.webp';
      attempt++;
    } while (File(file).existsSync());

    final mpv = MpvConvertWebp(
      exportUrl,
      file,
      segment.first,
      segment.second,
      progress: progress,
      preset: preset,
      bounds: exportBounds,
      sourceHdr: sourceHdr,
    );
    final future = mpv.convert().whenComplete(
      () => SmartDialog.dismiss(status: SmartStatus.loading),
    );

    SmartDialog.showLoading(
      backType: SmartBackType.normal,
      builder: (_) => LoadingWidget(progress: progress, msg: '正在保存，可能需要较长时间'),
      onDismiss: () async {
        if (progress.value < 1.0) {
          mpv.dispose();
        }
        var ok = false;
        try {
          ok = await future;
        } on Object {
          ok = false;
        }
        if (ok) {
          if (stillCurrent()) {
            await ImageUtils.saveFileImg(
              filePath: file,
              fileName: name,
              needToast: true,
            );
          } else {
            try {
              final temp = File(file);
              if (temp.existsSync()) temp.deleteSync();
            } on Object {
              // 清理旧会话临时文件失败不影响提示。
            }
            if (mounted) {
              SmartDialog.showToast('播放内容已变化，未保存导出文件');
            }
          }
        } else if (mounted) {
          SmartDialog.showToast(mpv.failureReason ?? '转码出现错误或已取消');
        }
        if (mounted) {
          await restorePlayback();
        }
      },
    );
  }

  static const _overlaySpacing = 5.0;
  static const _actionItemWidth = 40.0;
  static const _actionItemHeight = 35.0 - _triangleHeight;

  DanmakuItem<DanmakuExtra>? _suspendedDm;
  late double dy = 0;
  late final Rxn<Offset> _dmOffset = Rxn<Offset>();

  void _removeDmAction() {
    ++_tapSequence;
    if (_suspendedDm != null) {
      _nativeDanmaku?.resumeMessage();
      _suspendedDm?.suspend = false;
      _suspendedDm = null;
      _dmOffset.value = null;
    }
  }

  Widget _dmActionItem(
    Widget child, {
    required Future<void>? Function() onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () async {
        await onTap();
        _removeDmAction();
      },
      child: SizedBox(
        width: _actionItemWidth,
        height: _actionItemHeight,
        child: Center(
          child: child,
        ),
      ),
    );
  }

  static final _timeRegExp = RegExp(r'(?:\d+[:：])?\d+[:：][0-5]?\d(?!\d)');

  int? _getValidOffset(String data) {
    if (_timeRegExp.firstMatch(data) case final timeStr?) {
      final offset = DurationUtils.parseDuration(timeStr.group(0));
      if (0 < offset &&
          offset * 1000 < (videoDetailController.data.timeLength ?? plPlayerController.durationInMilliseconds)) {
        return offset;
      }
    }
    return null;
  }

  Widget _buildDmAction(
    DanmakuItem<DanmakuExtra> item,
    Offset offset,
  ) {
    final dx = offset.dx;
    // fullscreen
    if (dx > maxWidth) {
      _removeDmAction();
      return const SizedBox.shrink();
    }

    final seekOffset = plPlayerController.isLive ? null : _getValidOffset(item.content.text);

    final overlayWidth = _actionItemWidth * (seekOffset == null ? 3 : 4);

    final top = dy + item.height + _triangleHeight + 2;

    final realLeft = dx + overlayWidth / 2;

    final left = realLeft.clamp(
      _overlaySpacing + overlayWidth,
      maxWidth - _overlaySpacing,
    );

    final right = maxWidth - left;
    final triangleOffset = realLeft - left;

    if (right > (maxWidth - item.xPosition)) {
      _removeDmAction();
      return const SizedBox.shrink();
    }

    final extra = item.content.extra;

    return Positioned(
      right: right,
      top: top,
      child: _DanmakuTip(
        offset: triangleOffset,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: switch (extra) {
            null => throw UnimplementedError(),
            VideoDanmaku() => [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  _dmActionItem(
                    extra.isLike
                        ? const Icon(
                            size: 20,
                            CustomIcons.player_dm_tip_like_solid,
                            color: Colors.white,
                          )
                        : const Icon(
                            size: 20,
                            CustomIcons.player_dm_tip_like,
                            color: Colors.white,
                          ),
                    onTap: () => HeaderControl.likeDanmaku(
                      extra,
                      plPlayerController.cid!,
                    ),
                  ),
                  if (extra.like > 0)
                    Positioned(
                      left: _actionItemWidth - 10.5,
                      top: 0,
                      child: Text(
                        extra.like.toString(),
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
              ),

              _dmActionItem(
                const Icon(
                  size: 19,
                  CustomIcons.player_dm_tip_copy,
                  color: Colors.white,
                ),
                onTap: () => Utils.copyText(item.content.text),
              ),
              if (item.content.selfSend)
                _dmActionItem(
                  const Icon(
                    size: 20,
                    CustomIcons.player_dm_tip_recall,
                    color: Colors.white,
                  ),
                  onTap: () => HeaderControl.deleteDanmaku(
                    extra.id,
                    plPlayerController.cid!,
                  ),
                )
              else
                _dmActionItem(
                  const Icon(
                    size: 20,
                    CustomIcons.player_dm_tip_back,
                    color: Colors.white,
                  ),
                  onTap: () => HeaderControl.reportDanmaku(
                    context,
                    extra: extra,
                    ctr: plPlayerController,
                  ),
                ),
              if (seekOffset != null)
                _dmActionItem(
                  const Icon(
                    size: 18,
                    Icons.gps_fixed_outlined,
                    color: Colors.white,
                  ),
                  onTap: () =>
                      plPlayerController.seekTo(Duration(seconds: seekOffset)),
                ),
            ],
            LiveDanmaku() => [
              _dmActionItem(
                const Icon(
                  size: 20,
                  MdiIcons.accountOutline,
                  color: Colors.white,
                ),
                onTap: () => Get.toNamed('/member?mid=${extra.mid}'),
              ),
              _dmActionItem(
                const Icon(
                  size: 19,
                  CustomIcons.player_dm_tip_copy,
                  color: Colors.white,
                ),
                onTap: () => Utils.copyText(item.content.text),
              ),
              _dmActionItem(
                const Icon(
                  size: 20,
                  CustomIcons.player_dm_tip_back,
                  color: Colors.white,
                ),
                onTap: () => HeaderControl.reportLiveDanmaku(
                  context,
                  roomId: (widget.bottomControl as live_bottom.BottomControl)
                      .liveRoomCtr
                      .roomId,
                  msg: item.content.text,
                  extra: extra,
                ),
              ),
            ],
          },
        ),
      ),
    );
  }
}
