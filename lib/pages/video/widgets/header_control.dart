import 'dart:async' show Timer, unawaited;
import 'dart:convert' show utf8;
import 'dart:io' show Platform;
import 'dart:typed_data' show Uint8List;

import 'package:PiliPlus/common/widgets/button/icon_button.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/dialog/report.dart';
import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/marquee.dart';
import 'package:PiliPlus/common/widgets/player_bar.dart';
import 'package:PiliPlus/http/danmaku.dart';
import 'package:PiliPlus/http/danmaku_block.dart';
import 'package:PiliPlus/http/live.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/setting/models/play_settings.dart'
    show showPlayerVolumeDialog;
import 'package:PiliPlus/pages/setting/widgets/popup_item.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/local/controller.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/widgets/action_item.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/widgets/menu_row.dart';
import 'package:PiliPlus/pages/video/widgets/header_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/diagnostics_sanitizer.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/ios_display.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/windows_geometry.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/ios_hdr_experiment.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/services/shutdown_timer_service.dart'
    show shutdownTimerService, ShutdownPanel;
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/android_helper.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/storage_utils.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:collection/collection.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide showBottomSheet;

mixin TimeBatteryMixin<T extends StatefulWidget> on State<T> {
  PlPlayerController get plPlayerController;
  late final titleKey = GlobalKey();
  ContextSingleTicker? provider;
  ContextSingleTicker get effectiveProvider => provider ??= ContextSingleTicker(
    context,
    autoStart: () =>
        plPlayerController.showControls.value &&
        !plPlayerController.controlsLock.value,
  );

  bool get isPortrait;
  bool get isFullScreen;
  bool get horizontalScreen;

  Timer? _clock;
  RxString now = ''.obs;

  static final _format = DateFormat('HH:mm');

  @override
  void dispose() {
    stopClock();
    super.dispose();
  }

  void startClock() {
    if (!_showCurrTime) return;
    if (_clock == null) {
      now.value = _format.format(DateTime.now());
      _clock ??= Timer.periodic(const Duration(seconds: 1), (Timer t) {
        if (!mounted) {
          stopClock();
          return;
        }
        now.value = _format.format(DateTime.now());
      });
    }
  }

  void stopClock() {
    _clock?.cancel();
    _clock = null;
  }

  bool _showCurrTime = false;
  void showCurrTimeIfNeeded(bool isFullScreen) {
    _showCurrTime = !isPortrait && (isFullScreen || !horizontalScreen);
    if (!_showCurrTime) {
      stopClock();
    }
  }

  late final _battery = Battery();
  late final RxnInt _batteryLevel = RxnInt();
  late final _showBatteryLevel = Pref.showBatteryLevel;
  void getBatteryLevelIfNeeded() {
    if (!_showCurrTime || !_showBatteryLevel) return;
    EasyThrottle.throttle(
      'getBatteryLevel$hashCode',
      const Duration(seconds: 30),
      () async {
        try {
          _batteryLevel.value = await _battery.batteryLevel;
        } catch (_) {}
      },
    );
  }

  List<Widget>? get timeBatteryWidgets {
    if (_showCurrTime) {
      return [
        if (_showBatteryLevel) ...[
          Obx(
            () {
              final batteryLevel = _batteryLevel.value;
              if (batteryLevel == null) {
                return const SizedBox.shrink();
              }
              return Text(
                '$batteryLevel%',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                ),
              );
            },
          ),
          const SizedBox(width: 10),
        ],
        Obx(
          () => Text(
            now.value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
            ),
          ),
        ),
      ];
    }
    return null;
  }
}

class HeaderControl extends StatefulWidget {
  const HeaderControl({
    required this.isPortrait,
    required this.controller,
    required this.videoDetailCtr,
    required this.heroTag,
    super.key,
  });

  final bool isPortrait;
  final PlPlayerController controller;
  final VideoDetailController videoDetailCtr;
  final String heroTag;

  @override
  State<HeaderControl> createState() => HeaderControlState();

  static Future<bool> likeDanmaku(VideoDanmaku extra, int cid) async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录');
      return false;
    }
    final isLike = !extra.isLike;
    final res = await DanmakuHttp.danmakuLike(
      isLike: isLike,
      cid: cid,
      id: extra.id,
    );
    if (res.isSuccess) {
      extra.isLike = isLike;
      if (isLike) {
        extra.like++;
      } else {
        extra.like--;
      }
      SmartDialog.showToast('${isLike ? '' : '取消'}点赞成功');
      return true;
    } else {
      res.toast();
      if (res case Error(:final code)) {
        if (code == 65006) {
          extra.isLike = true;
          return true;
        }
        if (code == 65004) {
          extra.isLike = false;
          return true;
        }
      }
      return false;
    }
  }

  static Future<bool> deleteDanmaku(int id, int cid) async {
    final res = await DanmakuHttp.danmakuRecall(
      cid: cid,
      id: id,
    );
    if (res.isSuccess) {
      SmartDialog.showToast('删除成功');
      return true;
    } else {
      res.toast();
      return false;
    }
  }

  static Future<void> reportDanmaku(
    BuildContext context, {
    required VideoDanmaku extra,
    required PlPlayerController ctr,
  }) {
    if (Accounts.main.isLogin) {
      return autoWrapReportDialog(
        context,
        mid: () => int.parse(extra.mid),
        ReportOptions.danmakuReport,
        withContent: ReportOptions.danmakuReportCheck,
        contentRequired: ReportOptions.danmakuReportCheck,
        (reasonType, reasonDesc, banUid) {
          if (banUid) {
            final filter = ctr.filters;
            if (filter.dmUid.add(extra.mid)) {
              filter.count++;
              GStorage.localCache.put(LocalCacheKey.danmakuFilterRules, filter);
            }
            DanmakuFilterHttp.danmakuFilterAdd(filter: extra.mid, type: 2);
          }
          return DanmakuHttp.danmakuReport(
            reason: reasonType,
            cid: ctr.cid!,
            id: extra.id,
            content: reasonDesc,
          );
        },
      );
    } else {
      return SmartDialog.showToast('请先登录');
    }
  }

  static Future<void> reportLiveDanmaku(
    BuildContext context, {
    required int roomId,
    required String msg,
    required LiveDanmaku extra,
  }) {
    if (Accounts.main.isLogin) {
      return autoWrapReportDialog(
        context,
        ReportOptions.liveDanmakuReport,
        withContent: ReportOptions.liveDanmakuReportCheck,
        contentRequired: ReportOptions.liveDanmakuReportCheck,
        (reasonType, reasonDesc, banUid) {
          // if (banUid) {
          //   final filter = ctr.filters;
          //   if (filter.dmUid.add(extra.mid)) {
          //     filter.count++;
          //     GStorage.localCache.put(
          //       LocalCacheKey.danmakuFilterRules,
          //       filter,
          //     );
          //   }
          //   DanmakuFilterHttp.danmakuFilterAdd(
          //     filter: extra.mid,
          //     type: 2,
          //   );
          // }
          return LiveHttp.liveDmReport(
            roomId: roomId,
            mid: extra.mid,
            msg: msg,
            reason: ReportOptions.liveDanmakuReport['']![reasonType]!,
            reasonId: reasonType,
            dmType: extra.dmType,
            idStr: extra.id,
            ts: extra.ts,
            sign: extra.ct,
          );
        },
      );
    } else {
      return SmartDialog.showToast('请先登录');
    }
  }
}

class HeaderControlState extends State<HeaderControl>
    with HeaderMixin, TimeBatteryMixin {
  @override
  late final PlPlayerController plPlayerController = widget.controller;
  late final VideoDetailController videoDetailCtr = widget.videoDetailCtr;
  late final PlayUrlModel videoInfo = videoDetailCtr.data;
  static const TextStyle subTitleStyle = TextStyle(fontSize: 12);
  static const TextStyle titleStyle = TextStyle(fontSize: 14);

  String get heroTag => widget.heroTag;
  late final UgcIntroController ugcIntroController;
  late final PgcIntroController pgcIntroController;
  late final LocalIntroController localIntroController;
  late CommonIntroController introController = isFileSource
      ? localIntroController
      : videoDetailCtr.isUgc
      ? ugcIntroController
      : pgcIntroController;

  @override
  bool get isPortrait => widget.isPortrait;
  @override
  late final horizontalScreen = videoDetailCtr.horizontalScreen;

  Box setting = GStorage.setting;

  @override
  void initState() {
    super.initState();
    if (isFileSource) {
      introController = Get.find<LocalIntroController>(tag: heroTag);
    } else if (videoDetailCtr.isUgc) {
      introController = Get.find<UgcIntroController>(tag: heroTag);
    } else {
      introController = Get.find<PgcIntroController>(tag: heroTag);
    }
  }

  /// Native Windows output is a separate HWND; Flutter's Transform.flip only
  /// affects the texture path. In HDR mode the state therefore lives in the
  /// mpv geometry store.
  Widget _buildMirrorAction({required bool horizontal}) {
    if (!Platform.isWindows || !plPlayerController.nativeHdr) {
      return Obx(() {
        final flip = horizontal
            ? plPlayerController.flipX
            : plPlayerController.flipY;
        return ActionRowLineItem(
          text: horizontal ? " 左右翻转 " : " 上下翻转 ",
          iconData: horizontal ? Icons.flip : CustomIcons.flip_rotate_90,
          onTap: () {
            final blocked = plPlayerController.backendBounds.flipBlockedReason;
            if (blocked != null) {
              SmartDialog.showToast(blocked);
              return;
            }
            flip.toggle();
          },
          selectStatus: flip.value,
        );
      });
    }
    return ValueListenableBuilder<WindowsGeometry>(
      valueListenable: plPlayerController.windowsGeometry,
      builder: (context, geometry, _) => ActionRowLineItem(
        text: horizontal ? " 左右翻转 " : " 上下翻转 ",
        iconData: horizontal ? Icons.flip : CustomIcons.flip_rotate_90,
        onTap: horizontal
            ? plPlayerController.windowsGeometry.toggleMirrorX
            : plPlayerController.windowsGeometry.toggleMirrorY,
        selectStatus: horizontal ? geometry.mirrorX : geometry.mirrorY,
      ),
    );
  }

  /// 设置面板
  void showSettingSheet() {
    showBottomSheet(
      (context, setState) {
        final theme = Theme.of(context);

        return Padding(
          padding: const EdgeInsets.all(12),
          child: Material(
            clipBehavior: Clip.hardEdge,
            color: theme.colorScheme.surface,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 14),
              children: [
                if (Platform.isIOS && IosHdrExperimentSettings.packageEnabled)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.speed, size: 20),
                    title: const Text('iOS HDR 性能实验', style: titleStyle),
                    subtitle: const Text('配置在下次打开 HDR 视频时生效'),
                    onTap: () async {
                      Get.back();
                      var diagnostics =
                          IosHdrExperimentSettings.diagnostics.value;
                      var adaptive =
                          IosHdrExperimentSettings.adaptiveInspection.value;
                      var render =
                          IosHdrExperimentSettings.effectiveRenderExperiment;
                      var scale =
                          IosHdrExperimentSettings.effectiveDrawableScale;
                      final saved = await showDialog<bool>(
                        context: context,
                        builder: (dialogContext) => StatefulBuilder(
                          builder: (context, setDialogState) => AlertDialog(
                            title: const Text('iOS HDR 性能实验'),
                            content: SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text('播放性能诊断'),
                                    value: diagnostics,
                                    onChanged: (value) => setDialogState(
                                      () => diagnostics = value,
                                    ),
                                  ),
                                  SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text('HDR 自适应检查'),
                                    value: adaptive,
                                    onChanged: (value) => setDialogState(
                                      () => adaptive = value,
                                    ),
                                  ),
                                  DropdownButtonFormField<String>(
                                    initialValue: render,
                                    decoration: const InputDecoration(
                                      labelText: '单变量渲染参数',
                                    ),
                                    items: const [
                                      DropdownMenuItem(
                                        value: '',
                                        child: Text('默认'),
                                      ),
                                      DropdownMenuItem(
                                        value: 'scale-bilinear',
                                        child: Text('scale = bilinear'),
                                      ),
                                      DropdownMenuItem(
                                        value: 'dscale-bilinear',
                                        child: Text('dscale = bilinear'),
                                      ),
                                      DropdownMenuItem(
                                        value: 'correct-downscaling-no',
                                        child: Text('correct-downscaling = no'),
                                      ),
                                      DropdownMenuItem(
                                        value: 'sigmoid-upscaling-no',
                                        child: Text('sigmoid-upscaling = no'),
                                      ),
                                      DropdownMenuItem(
                                        value: 'video-sync-audio',
                                        child: Text('video-sync = audio'),
                                      ),
                                    ],
                                    onChanged: (value) => setDialogState(
                                      () => render = value ?? '',
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'Metal drawable 缩放 ${scale.toStringAsFixed(2)}',
                                  ),
                                  Slider(
                                    min: .5,
                                    max: 1,
                                    divisions: 10,
                                    value: scale,
                                    onChanged: (value) => setDialogState(
                                      () => scale = value,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () {
                                  IosHdrExperimentSettings.reset();
                                  Navigator.pop(dialogContext, true);
                                },
                                child: const Text('恢复默认'),
                              ),
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(dialogContext, false),
                                child: const Text('取消'),
                              ),
                              FilledButton(
                                onPressed: () {
                                  IosHdrExperimentSettings.diagnostics.value =
                                      diagnostics;
                                  IosHdrExperimentSettings
                                          .adaptiveInspection
                                          .value =
                                      adaptive;
                                  IosHdrExperimentSettings
                                          .renderExperiment
                                          .value =
                                      render;
                                  IosHdrExperimentSettings.drawableScale.value =
                                      scale;
                                  Navigator.pop(dialogContext, true);
                                },
                                child: const Text('保存'),
                              ),
                            ],
                          ),
                        ),
                      );
                      if (saved == true) {
                        SmartDialog.showToast('实验设置已保存，下次打开 HDR 视频时生效');
                      }
                    },
                  ),
                ListTile(
                  dense: true,
                  onTap: () {
                    Get.back();
                    introController.viewLater();
                  },
                  leading: const Icon(Icons.watch_later_outlined, size: 20),
                  title: const Text('添加至「稍后再看」', style: titleStyle),
                ),
                if (videoDetailCtr.epId == null)
                  ListTile(
                    dense: true,
                    onTap: () {
                      Get.back();
                      videoDetailCtr.showNoteList(context);
                    },
                    leading: const Icon(Icons.note_alt_outlined, size: 20),
                    title: const Text('查看笔记', style: titleStyle),
                  ),
                if (!isFileSource)
                  ListTile(
                    dense: true,
                    onTap: () {
                      Get.back();
                      videoDetailCtr.onDownload(this.context);
                    },
                    leading: const Icon(
                      MdiIcons.folderDownloadOutline,
                      size: 20,
                    ),
                    title: const Text('离线缓存', style: titleStyle),
                  ),
                if (widget.videoDetailCtr.cover.value.isNotEmpty)
                  ListTile(
                    dense: true,
                    onTap: () {
                      Get.back();
                      ImageUtils.downloadImg([
                        widget.videoDetailCtr.cover.value,
                      ]);
                    },
                    leading: const Icon(Icons.image_outlined, size: 20),
                    title: const Text('保存封面', style: titleStyle),
                  ),
                ListTile(
                  dense: true,
                  onTap: () {
                    Get.back();
                    shutdownTimerService.showScheduleExitDialog(
                      this.context,
                      isFullScreen: isFullScreen,
                    );
                  },
                  leading: const Icon(Icons.hourglass_top_outlined, size: 20),
                  title: const Text('定时关闭', style: titleStyle),
                  subtitle: shutdownTimerService.isActive
                      ? ShutdownPanel(
                          buildCountdownText: (text) =>
                              Text(text == null ? '已结束' : '剩余 $text'),
                          builder: (
                            context,
                            countdown,
                            onCountdown,
                            setState,
                          ) => countdown,
                        )
                      : null,
                ),
                if (!isFileSource) ...[
                  ListTile(
                    dense: true,
                    onTap: () {
                      Get.back();
                      videoDetailCtr.editPlayUrl();
                    },
                    leading: const Icon(
                      Icons.link,
                      size: 20,
                    ),
                    title: const Text('播放地址', style: titleStyle),
                  ),
                  ListTile(
                    dense: true,
                    onTap: () {
                      Get.back();
                      videoDetailCtr.queryVideoUrl(fromReset: true);
                    },
                    leading: const Icon(Icons.refresh_outlined, size: 20),
                    title: const Text('重载视频', style: titleStyle),
                  ),
                ],
                PopupListTile<SuperResolutionType>(
                  dense: true,
                  leading: const Icon(
                    Icons.stay_current_landscape_outlined,
                    size: 20,
                  ),
                  title: const Text('超分辨率', style: titleStyle),
                  titleStyle: theme.textTheme.bodyLarge,
                  value: () {
                    final value = plPlayerController.superResolutionType.value;
                    final bounds = plPlayerController.backendBounds;
                    final suffix =
                        value != SuperResolutionType.disable &&
                            bounds.suspendsAnime4KForHdr
                        ? ' · HDR 期间已暂挂'
                        : !bounds.supportsAnime4K
                        ? ' · 当前输出不支持'
                        : '';
                    return (value, '${value.label}$suffix');
                  },
                  itemBuilder: (_) => enumItemBuilder(
                    SuperResolutionType.values,
                  ),
                  onSelected: (value, setState) {
                    plPlayerController.setShader(value);
                    setState();
                  },
                  descPosType: .subtitle,
                  descStyle: subTitleStyle,
                ),
                if (Platform.isWindows && plPlayerController.nativeHdr)
                  _WindowsGeometrySettings(
                    geometry: plPlayerController.windowsGeometry,
                    titleStyle: titleStyle,
                  ),
                if (PlatformUtils.isMobile)
                  if (plPlayerController.hasEngine)
                    Builder(
                      builder: (context) {
                        final bounds = plPlayerController.backendBounds;
                        return ListTile(
                          dense: true,
                          leading: const Icon(Icons.volume_up, size: 20),
                          title: const Text('播放器音量'),
                          subtitle: Text(
                            bounds.isAvPlayer
                                ? '系统播放器上限 100%，不支持增益叠加'
                                : '当前: ${Pref.playerVolume.toStringAsFixed(0)}%',
                          ),
                          onTap: () {
                            if (bounds.isAvPlayer) {
                              SmartDialog.showToast(bounds.gainLimitHint);
                              return;
                            }
                            final player =
                                plPlayerController.videoPlayerController;
                            if (player == null) {
                              SmartDialog.showToast('当前没有可调的播放器');
                              return;
                            }
                            showPlayerVolumeDialog(
                              context,
                              () => (context as Element).markNeedsBuild(),
                              onChanged: (value) => unawaited(
                                plPlayerController.setPlayerVolumePercent(
                                  value,
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                if (!isFileSource)
                  ListTile(
                    dense: true,
                    title: const Text('CDN 设置', style: titleStyle),
                    leading: const Icon(MdiIcons.cloudPlusOutline, size: 20),
                    subtitle: Text(
                      '当前：${VideoUtils.cdnService.desc}，无法播放请切换',
                      style: subTitleStyle,
                    ),
                    onTap: () async {
                      Get.back();
                      final result = await showDialog<CDNService>(
                        context: context,
                        builder: (context) => CdnSelectDialog(
                          sample: videoInfo.dash?.video?.firstOrNull,
                        ),
                      );
                      if (result != null) {
                        VideoUtils.cdnService = result;
                        setting.put(SettingBoxKey.CDNService, result.name);
                        SmartDialog.showToast('已设置为 ${result.desc}，正在重载视频');
                        videoDetailCtr.queryVideoUrl(fromReset: true);
                      }
                    },
                  ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    spacing: 10,
                    children: [
                      if (PlatformUtils.isDesktop) ...[
                        ActionIconItem(
                          tooltip: '向左旋转',
                          onTap: () => videoDetailCtr.rotate = videoDetailCtr
                              .calcRotate(-90),
                          iconData: Icons.rotate_left,
                        ),
                        ActionIconItem(
                          tooltip: '向右旋转',
                          onTap: () => videoDetailCtr.rotate = videoDetailCtr
                              .calcRotate(90),
                          iconData: Icons.rotate_right,
                        ),
                      ],
                      _buildMirrorAction(horizontal: true),
                      _buildMirrorAction(horizontal: false),
                      if ((isFileSource &&
                              !(plPlayerController.dataSource as FileSource)
                                  .isMp4 &&
                              (!Platform.isWindows ||
                                  plPlayerController
                                          .dataSource
                                          .audioSource
                                          ?.isNotEmpty ==
                                      true)) ||
                          (!isFileSource &&
                              videoDetailCtr.audioUrl?.isNotEmpty == true))
                        Obx(
                          () {
                            final onlyPlayAudio =
                                plPlayerController.onlyPlayAudio.value;
                            return ActionRowLineItem(
                              iconData: Icons.headphones,
                              onTap: () {
                                final player =
                                    plPlayerController.videoPlayerController;
                                // 系统播放器没有 mpv 轨道切换接口，明确说明而不是静默忽略。
                                if (player == null) {
                                  SmartDialog.showToast(
                                    plPlayerController.backendBounds.isAvPlayer
                                        ? '系统播放器暂不支持切换纯听模式'
                                        : '当前没有可用的播放器',
                                  );
                                  return;
                                }
                                plPlayerController.onlyPlayAudio.value =
                                    !onlyPlayAudio;
                                if (videoDetailCtr.reopenForAudioMode) {
                                  videoDetailCtr.playedTime =
                                      player.state.position;
                                  videoDetailCtr.playerInit(
                                    autoplay: player.state.playing,
                                  );
                                } else if (onlyPlayAudio &&
                                    player.state.tracks.video.length <= 2) {
                                  videoDetailCtr.playerInit();
                                } else {
                                  player.setProperty(
                                    'file-local-options/vid',
                                    onlyPlayAudio ? 'auto' : 'no',
                                  );
                                }
                              },
                              text: " 听视频 ",
                              selectStatus: onlyPlayAudio,
                            );
                          },
                        ),
                      if (PlatformUtils.isMobile)
                        Obx(
                          () => ActionRowLineItem(
                            iconData: Icons.play_circle_outline,
                            onTap:
                                plPlayerController.setContinuePlayInBackground,
                            text: " 后台播放 ",
                            selectStatus: plPlayerController
                                .continuePlayInBackground
                                .value,
                          ),
                        ),
                    ],
                  ),
                ),
                if (!isFileSource) ...[
                  ListTile(
                    dense: true,
                    onTap: () {
                      Get.back();
                      showSetVideoQa();
                    },
                    leading: const Icon(Icons.play_circle_outline, size: 20),
                    title: const Text('选择画质', style: titleStyle),
                    subtitle: Text(
                      '当前画质 ${videoDetailCtr.currentVideoQa.value?.desc}',
                      style: subTitleStyle,
                    ),
                  ),
                  if (videoDetailCtr.currentAudioQa != null)
                    ListTile(
                      dense: true,
                      onTap: () {
                        Get.back();
                        showSetAudioQa();
                      },
                      leading: const Icon(Icons.album_outlined, size: 20),
                      title: const Text('选择音质', style: titleStyle),
                      subtitle: Text(
                        '当前音质 ${videoDetailCtr.currentAudioQa!.desc}',
                        style: subTitleStyle,
                      ),
                    ),
                  ListTile(
                    dense: true,
                    onTap: () {
                      Get.back();
                      showSetDecodeFormats();
                    },
                    leading: const Icon(Icons.av_timer_outlined, size: 20),
                    title: const Text('解码格式', style: titleStyle),
                    subtitle: Text(
                      '当前解码格式 ${videoDetailCtr.currentDecodeFormats.description}',
                      style: subTitleStyle,
                    ),
                  ),
                ],
                PopupListTile(
                  dense: true,
                  leading: const Icon(Icons.repeat, size: 20),
                  title: const Text('播放顺序', style: titleStyle),
                  titleStyle: theme.textTheme.bodyLarge,
                  value: () {
                    final value = plPlayerController.playRepeat;
                    return (value, value.label);
                  },
                  itemBuilder: (_) => enumItemBuilder(PlayRepeat.values),
                  onSelected: (value, setState) {
                    plPlayerController.setPlayRepeat(value);
                    setState();
                  },
                  descPosType: .subtitle,
                  descStyle: subTitleStyle,
                ),
                ListTile(
                  dense: true,
                  onTap: () {
                    Get.back();
                    showDanmakuPool();
                  },
                  leading: const Icon(CustomIcons.dm_on, size: 20),
                  title: const Text('弹幕列表', style: titleStyle),
                ),
                ListTile(
                  dense: true,
                  onTap: () {
                    Get.back();
                    showSetDanmaku();
                  },
                  leading: const Icon(CustomIcons.dm_settings, size: 20),
                  title: const Text('弹幕设置', style: titleStyle),
                ),
                ListTile(
                  dense: true,
                  onTap: () {
                    Get.back();
                    showSetSubtitle();
                  },
                  leading: const Icon(Icons.subtitles_outlined, size: 20),
                  title: const Text('字幕设置', style: titleStyle),
                ),
                ListTile(
                  dense: true,
                  onTap: () async {
                    Get.back();
                    try {
                      final result = await FilePicker.pickFile(
                        type: .custom,
                        allowedExtensions: SubtitleUtils.exts,
                      );
                      if (result != null) {
                        final file = result.xFile;
                        final path = file.path;
                        final name = file.name;
                        final length = videoDetailCtr.subtitles.length;
                        await videoDetailCtr.loadFileSubtitle(
                          path: path,
                          fileName: name,
                        );
                        videoDetailCtr.subtitles.add(
                          Subtitle(
                            id: null,
                            lan: '',
                            lanDoc: name.split('.').firstOrNull ?? name,
                          ),
                        );
                        await videoDetailCtr.setSubtitle(length + 1);
                      }
                    } catch (e) {
                      SmartDialog.showToast('加载字幕失败');
                    }
                  },
                  leading: const Icon(Icons.file_open_outlined, size: 20),
                  title: const Text('加载字幕', style: titleStyle),
                ),
                if (!videoDetailCtr.isFileSource &&
                    videoDetailCtr.subtitles.isNotEmpty)
                  ListTile(
                    dense: true,
                    onTap: () {
                      Get.back();
                      onExportSubtitle();
                    },
                    leading: const Icon(Icons.download_outlined, size: 20),
                    title: const Text('保存字幕', style: titleStyle),
                  ),
                if (plPlayerController.systemSession != null &&
                    plPlayerController.systemAudioTracks.length > 1)
                  ListTile(
                    dense: true,
                    title: const Text('音轨', style: titleStyle),
                    leading: const Icon(Icons.audiotrack, size: 20),
                    onTap: () {
                      Get.back();
                      _showSystemAudioTracksDialog(context);
                    },
                  ),
                if (videoDetailCtr.canCompareLocalSdr)
                  ListTile(
                    dense: true,
                    title: const Text(
                      '用 AVPlayer 对照播放当前 SDR 文件',
                      style: titleStyle,
                    ),
                    leading: const Icon(Icons.compare_outlined, size: 20),
                    onTap: () async {
                      Get.back();
                      await videoDetailCtr.compareLocalSdr();
                    },
                  ),
                ListTile(
                  dense: true,
                  title: const Text('播放信息', style: titleStyle),
                  leading: const Icon(Icons.info_outline, size: 20),
                  onTap: () => showPlayerInfo(
                    context,
                    controller: plPlayerController,
                  ),
                ),
                ListTile(
                  dense: true,
                  onTap: () {
                    if (!Accounts.main.isLogin) {
                      SmartDialog.showToast('账号未登录');
                      return;
                    }
                    Get.back();
                    PageUtils.reportVideo(videoDetailCtr.aid);
                  },
                  leading: const Icon(Icons.error_outline, size: 20),
                  title: const Text('举报', style: titleStyle),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 打开系统播放器的音轨列表；仅在仍是打开列表时的同一个系统会话时切换。
  void _showSystemAudioTracksDialog(BuildContext context) {
    final session = plPlayerController.systemSession;
    if (session == null) return;
    final tracks = plPlayerController.systemAudioTracks;
    if (tracks.length <= 1) return;
    showDialog(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('音轨'),
        children: [
          for (final t in tracks)
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(context);
                if (!identical(plPlayerController.systemSession, session)) {
                  return;
                }
                plPlayerController.selectSystemAudio(t.index);
              },
              child: Text(
                '${t.selected ? '✓ ' : ''}'
                '${t.title.isEmpty ? '音轨 ${t.index + 1}' : t.title}'
                '${t.language.isEmpty ? '' : ' (${t.language})'}',
              ),
            ),
        ],
      ),
    );
  }

  static void showPlayerInfo(
    BuildContext context, {
    Object? player,
    PlPlayerController? controller,
    String? dynamicRange,
    IosDisplayMonitor? iosDisplay,
  }) {
    final snapshot = _PlaybackInfoSnapshot.capture(
      controller: controller,
      player: player,
      dynamicRange: dynamicRange,
      iosDisplay: iosDisplay,
    );
    void copyText(String text, {String? toastText}) {
      Utils.copyText(
        DiagnosticsSanitizer.sanitize(text),
        toastText: toastText ?? '已复制脱敏诊断信息',
      );
    }

    Future<void> saveDiagnosticFile() async {
      final text = DiagnosticsSanitizer.sanitize(snapshot.exportText);
      final now = DateTime.now();
      await StorageUtils.saveBytes2File(
        name:
            'PiliPlus_playback_diagnostics_${DateFormat('yyyyMMdd_HHmmss').format(now)}.txt',
        bytes: utf8.encode(text),
      );
    }

    showDialog(
      context: context,
      builder: (context) {
        final colorScheme = ColorScheme.of(context);
        final structured = snapshot.structuredReport;
        final range = snapshot.dynamicRange;
        final showRange =
            range != null &&
            (structured == null || !structured.contains(range));
        return AlertDialog(
          title: const Text('播放信息'),
          contentPadding: const EdgeInsets.only(top: 16),
          content: Material(
            type: MaterialType.transparency,
            child: ListTileTheme(
              contentPadding: const .symmetric(horizontal: 24),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (structured != null)
                      ListTile(
                        dense: true,
                        contentPadding: const .symmetric(horizontal: 24),
                        title: const Text('播放诊断'),
                        subtitle: SelectableText(
                          structured,
                          style: const TextStyle(
                            fontFamily: 'Monospace',
                            fontSize: 13,
                          ),
                        ),
                      ),
                    if (showRange)
                      ListTile(
                        dense: true,
                        title: const Text('视频动态范围'),
                        subtitle: SelectableText(
                          range,
                          style: const TextStyle(
                            fontFamily: 'Monospace',
                            fontSize: 13,
                          ),
                        ),
                        onTap: () => copyText('视频动态范围\n$range'),
                      ),
                    for (final row in snapshot.rows)
                      ListTile(
                        dense: true,
                        title: Text(row.title),
                        subtitle: Text(row.value),
                        onTap: () => copyText('${row.title}\n${row.value}'),
                      ),
                    if (snapshot.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                        child: Text('播放器不存在或已释放，暂无可用播放信息'),
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => copyText(snapshot.exportText),
              child: const Text('复制诊断信息'),
            ),
            TextButton(
              onPressed: () async {
                await saveDiagnosticFile();
              },
              child: const Text('保存诊断文件'),
            ),
            TextButton(
              onPressed: Get.back,
              child: Text(
                '确定',
                style: TextStyle(color: colorScheme.outline),
              ),
            ),
          ],
        );
      },
    );
  }

  /// 选择画质
  void showSetVideoQa() {
    if (videoInfo.dash == null) {
      SmartDialog.showToast('当前视频不支持选择画质');
      return;
    }
    final VideoQuality? currentVideoQa = videoDetailCtr.currentVideoQa.value;
    if (currentVideoQa == null) return;

    final List<FormatItem> videoFormat = videoInfo.supportFormats!;
    final availableQa = videoInfo.dash!.video!.availableVideoQualities;

    showBottomSheet(
      (context, setState) {
        final theme = Theme.of(context);
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Material(
            clipBehavior: Clip.hardEdge,
            color: theme.colorScheme.surface,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 45,
                    child: GestureDetector(
                      onTap: () => SmartDialog.showToast(
                        '标灰画质需要bilibili会员（已是会员？请关闭无痕模式）；4k和杜比视界播放效果可能不佳',
                      ),
                      child: Row(
                        spacing: 8,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('选择画质', style: titleStyle),
                          Icon(
                            Icons.info_outline,
                            size: 16,
                            color: theme.colorScheme.outline,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SliverList.builder(
                  itemCount: videoFormat.length,
                  itemBuilder: (context, index) {
                    final item = videoFormat[index];
                    final isCurr = currentVideoQa.code == item.quality;
                    return ListTile(
                      dense: true,
                      onTap: () async {
                        if (isCurr && !videoDetailCtr.canRetryCurrentQuality) {
                          return;
                        }
                        Get.back();
                        await videoDetailCtr.selectVideoQuality(
                          item.quality!,
                        );
                      },
                      // 可能包含会员解锁画质
                      enabled: availableQa.contains(item.quality),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                      ),
                      title: Text(item.newDesc!),
                      trailing: isCurr
                          ? Icon(
                              Icons.done,
                              color: theme.colorScheme.primary,
                            )
                          : Text(
                              item.format!,
                              style: subTitleStyle,
                            ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 选择音质
  void showSetAudioQa() {
    final AudioQuality currentAudioQa = videoDetailCtr.currentAudioQa!;
    final List<AudioItem> audio = videoInfo.dash!.audio!;
    showBottomSheet(
      (context, setState) {
        final theme = Theme.of(context);
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Material(
            clipBehavior: Clip.hardEdge,
            color: theme.colorScheme.surface,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: CustomScrollView(
              slivers: [
                const SliverToBoxAdapter(
                  child: SizedBox(
                    height: 45,
                    child: Center(
                      child: Text('选择音质', style: titleStyle),
                    ),
                  ),
                ),
                SliverList.builder(
                  itemCount: audio.length,
                  itemBuilder: (context, index) {
                    final item = audio[index];
                    final isCurr = currentAudioQa.code == item.id;
                    return ListTile(
                      dense: true,
                      onTap: () async {
                        if (isCurr) {
                          return;
                        }
                        Get.back();
                        final int quality = item.id;
                        final newQa = AudioQuality.fromCode(quality);
                        videoDetailCtr
                          ..plPlayerController.cacheAudioQa = newQa.code
                          ..currentAudioQa = newQa
                          ..updatePlayer();

                        SmartDialog.showToast("音质已变为：${newQa.desc}");

                        // update
                        if (!plPlayerController.tempPlayerConf) {
                          setting.put(
                            await ConnectivityUtils.isWiFi
                                ? SettingBoxKey.defaultAudioQa
                                : SettingBoxKey.defaultAudioQaCellular,
                            quality,
                          );
                        }
                      },
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                      ),
                      title: Text(item.quality),
                      subtitle: Text(
                        item.codecs!,
                        style: subTitleStyle,
                      ),
                      trailing: isCurr
                          ? Icon(
                              Icons.done,
                              color: theme.colorScheme.primary,
                            )
                          : null,
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // 选择解码格式
  void showSetDecodeFormats() {
    final firstCode = videoDetailCtr.firstVideo.quality.code;
    // 当前视频可用的解码格式
    final list = videoInfo.dash?.video
        ?.where(
          (e) =>
              e.id == firstCode &&
              e.playUrls.isNotEmpty &&
              VideoDecodeFormatType.tryParse(e.codecs) != null,
        )
        .map((e) => e.codecs!)
        .toSet()
        .toList();
    if (list == null || list.isEmpty) {
      SmartDialog.showToast('当前视频不支持选择解码格式');
      return;
    }

    // 当前选中的解码格式
    final current = videoDetailCtr.currentDecodeFormats;
    showBottomSheet(
      (context, setState) {
        final colorScheme = ColorScheme.of(context);
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Material(
            clipBehavior: Clip.hardEdge,
            color: colorScheme.surface,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: Column(
              children: [
                const SizedBox(
                  height: 45,
                  child: Center(
                    child: Text('选择解码格式', style: titleStyle),
                  ),
                ),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverList.builder(
                        itemCount: list.length,
                        itemBuilder: (context, index) {
                          final item = list[index];
                          final format = VideoDecodeFormatType.fromString(item);
                          final isCurr = current == format;
                          return ListTile(
                            dense: true,
                            onTap: () {
                              if (isCurr) return;
                              Get.back();
                              videoDetailCtr
                                ..currentDecodeFormats = format
                                ..updatePlayer();
                              SmartDialog.showToast("解码已变为：${format.name}");
                            },
                            contentPadding: const .symmetric(horizontal: 20),
                            title: Text(format.description),
                            subtitle: Text(item, style: subTitleStyle),
                            trailing: isCurr
                                ? Icon(Icons.done, color: colorScheme.primary)
                                : null,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void onExportSubtitle() {
    showDialog(
      context: context,
      builder: (context) {
        SubtitleFormat format = .vtt;
        final subtitles = videoDetailCtr.subtitles;
        final secondary = ColorScheme.of(context).secondary;
        return SimpleDialog(
          clipBehavior: .hardEdge,
          contentPadding: const .only(bottom: 12),
          titlePadding: const .fromLTRB(20, 20, 20, 12),
          title: Row(
            children: [
              const Expanded(child: Text('保存字幕')),
              const Text('格式: ', style: TextStyle(fontSize: 14)),
              Builder(
                builder: (context) => PopupMenuButton<SubtitleFormat>(
                  tooltip: '',
                  initialValue: format,
                  onSelected: (value) {
                    format = value;
                    (context as Element).markNeedsBuild();
                  },
                  itemBuilder: (_) => SubtitleFormat.values
                      .map(
                        (e) => PopupMenuItem(
                          value: e,
                          height: 35,
                          child: Text(e.label),
                        ),
                      )
                      .toList(),
                  child: Padding(
                    padding: const .symmetric(horizontal: 2, vertical: 5),
                    child: Text.rich(
                      style: .new(fontSize: 14, color: secondary),
                      TextSpan(
                        children: [
                          TextSpan(text: format.label),
                          WidgetSpan(
                            alignment: .middle,
                            child: Icon(
                              size: 14,
                              MdiIcons.unfoldMoreHorizontal,
                              color: secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          children: List.generate(subtitles.length, (i) {
            final item = subtitles[i];
            return DialogOption(
              onPressed: () async {
                Get.back();
                final url = item.subtitleUrl;
                if (url == null || url.isEmpty) return;
                try {
                  final Uint8List bytes;
                  switch (format) {
                    case .vtt || .srt:
                      var subtitle = format == .vtt
                          ? videoDetailCtr.vttSubtitles[i]?.id
                          : null;
                      if (subtitle == null) {
                        final res = await VideoHttp.getSubtitles(
                          url,
                          format: format,
                        );
                        if (res == null) return;
                        subtitle = res;
                        if (format == .vtt) {
                          videoDetailCtr.vttSubtitles[i] = (
                            isData: true,
                            id: res,
                          );
                        }
                      }
                      bytes = utf8.encode(subtitle);
                    case .json:
                      final res = await SubtitleUtils.getSubtitle(url);
                      if (res == null) return;
                      bytes = res;
                  }
                  final videoDetail = introController.videoDetail.value;
                  final name =
                      '${videoDetail.title}-${videoDetail.owner?.name}(${videoDetail.owner?.mid})-${videoDetailCtr.bvid}-${videoDetailCtr.cid.value}-${item.lanDoc}.${format.name}'
                          .replaceAll(
                            Platform.isWindows ? RegExp(r'[<>:/\\|?*"]') : '/',
                            '_',
                          );
                  // Reserved characters may not be used in file names. See: https://docs.microsoft.com/en-us/windows/win32/fileio/naming-a-file#naming-conventions
                  StorageUtils.saveBytes2File(name: name, bytes: bytes);
                } catch (_) {
                  Utils.reportError('保存字幕失败');
                  SmartDialog.showToast('保存字幕失败');
                }
              },
              child: Text(item.lanDoc ?? item.lan),
            );
          }),
        );
      },
    );
  }

  double get subtitleFontScale => plPlayerController.subtitleFontScale;
  double get subtitleFontScaleFS => plPlayerController.subtitleFontScaleFS;
  int get subtitlePaddingH => plPlayerController.subtitlePaddingH;
  int get subtitlePaddingB => plPlayerController.subtitlePaddingB;
  double get subtitleBgOpacity => plPlayerController.subtitleBgOpacity;
  double get subtitleStrokeWidth => plPlayerController.subtitleStrokeWidth;
  int get subtitleFontWeight => plPlayerController.subtitleFontWeight;

  /// 字幕设置
  void showSetSubtitle() {
    showBottomSheet(
      padding: () => isFullScreen ? const .only(bottom: 70) : .zero,
      (context, setState) {
        final theme = Theme.of(context);

        const EdgeInsets sliderPadding = .symmetric(vertical: 16);

        final sliderTheme = SliderThemeData(
          trackHeight: 10,
          padding: const .symmetric(horizontal: 6),
          trackShape: const MSliderTrackShape(),
          thumbColor: theme.colorScheme.primary,
          activeTrackColor: theme.colorScheme.primary,
          inactiveTrackColor: theme.colorScheme.onInverseSurface,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.0),
        );

        void updateStrokeWidth(double val) {
          plPlayerController
            ..subtitleStrokeWidth = val
            ..updateSubtitleStyle();
          setState(() {});
        }

        void updateOpacity(double val) {
          plPlayerController
            ..subtitleBgOpacity = val.toPrecision(2)
            ..updateSubtitleStyle();
          setState(() {});
        }

        void updateBottomPadding(double val) {
          plPlayerController
            ..subtitlePaddingB = val.round()
            ..updateSubtitleStyle();
          setState(() {});
        }

        void updateHorizontalPadding(double val) {
          plPlayerController
            ..subtitlePaddingH = val.round()
            ..updateSubtitleStyle();
          setState(() {});
        }

        void updateFontScaleFS(double val) {
          plPlayerController
            ..subtitleFontScaleFS = val.toPrecision(2)
            ..updateSubtitleStyle();
          setState(() {});
        }

        void updateFontScale(double val) {
          plPlayerController
            ..subtitleFontScale = val.toPrecision(2)
            ..updateSubtitleStyle();
          setState(() {});
        }

        void updateFontWeight(double val) {
          plPlayerController
            ..subtitleFontWeight = val.toInt()
            ..updateSubtitleStyle();
          setState(() {});
        }

        void updateSubtitleDelay(double val) {
          videoDetailCtr.setSubtitleDelay(
            Duration(milliseconds: val.round()),
          );
          setState(() {});
        }

        return Padding(
          padding: const EdgeInsets.all(12),
          child: Material(
            clipBehavior: Clip.hardEdge,
            color: theme.colorScheme.surface,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: SliderTheme(
                data: sliderTheme,
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    const SizedBox(
                      height: 45,
                      child: Center(child: Text('字幕设置', style: titleStyle)),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '字体大小 ${(subtitleFontScale * 100).toStringAsFixed(1)}%',
                        ),
                        resetBtn(theme, '100.0%', () => updateFontScale(1.0)),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: 0.5,
                        max: 2.5,
                        value: subtitleFontScale,
                        divisions: 200,
                        label:
                            '${(subtitleFontScale * 100).toStringAsFixed(1)}%',
                        onChanged: updateFontScale,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '全屏字体大小 ${(subtitleFontScaleFS * 100).toStringAsFixed(1)}%',
                        ),
                        resetBtn(theme, '150.0%', () => updateFontScaleFS(1.5)),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: 0.5,
                        max: 2.5,
                        value: subtitleFontScaleFS,
                        divisions: 200,
                        label:
                            '${(subtitleFontScaleFS * 100).toStringAsFixed(1)}%',
                        onChanged: updateFontScaleFS,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('字体粗细 ${subtitleFontWeight + 1}（可能无法精确调节）'),
                        resetBtn(theme, 6, () => updateFontWeight(5)),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: 0,
                        max: 8,
                        value: subtitleFontWeight.toDouble(),
                        divisions: 8,
                        label: '${subtitleFontWeight + 1}',
                        onChanged: updateFontWeight,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('描边粗细 $subtitleStrokeWidth'),
                        resetBtn(theme, 2.0, () => updateStrokeWidth(2.0)),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: 0,
                        max: 5,
                        value: subtitleStrokeWidth,
                        divisions: 10,
                        label: '$subtitleStrokeWidth',
                        onChanged: updateStrokeWidth,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('左右边距 $subtitlePaddingH'),
                        resetBtn(theme, 24, () => updateHorizontalPadding(24)),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: 0,
                        max: 100,
                        value: subtitlePaddingH.toDouble(),
                        divisions: 100,
                        label: '$subtitlePaddingH',
                        onChanged: updateHorizontalPadding,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('底部边距 $subtitlePaddingB'),
                        resetBtn(theme, 24, () => updateBottomPadding(24)),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: 0,
                        max: 200,
                        value: subtitlePaddingB.toDouble(),
                        divisions: 200,
                        label: '$subtitlePaddingB',
                        onChanged: updateBottomPadding,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '背景不透明度 ${(subtitleBgOpacity * 100).toStringAsFixed(1)}%',
                        ),
                        resetBtn(theme, '67%', () => updateOpacity(0.67)),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: 0,
                        max: 1,
                        divisions: 100,
                        value: subtitleBgOpacity,
                        onChanged: updateOpacity,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '字幕偏移 ${(videoDetailCtr.subtitleDelayMs.value / 1000).toStringAsFixed(2)} 秒（正数延后）',
                        ),
                        resetBtn(
                          theme,
                          '0.00 秒',
                          () => updateSubtitleDelay(0),
                        ),
                      ],
                    ),
                    Padding(
                      padding: sliderPadding,
                      child: Slider(
                        min: -5,
                        max: 5,
                        divisions: 200,
                        value: (videoDetailCtr.subtitleDelayMs.value / 1000)
                            .clamp(-5.0, 5.0)
                            .toDouble(),
                        label:
                            '${(videoDetailCtr.subtitleDelayMs.value / 1000).toStringAsFixed(2)} 秒',
                        onChanged: (value) => updateSubtitleDelay(value * 1000),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    )?.whenComplete(plPlayerController.putSubtitleSettings);
  }

  void showDanmakuPool() {
    final ctr = plPlayerController.danmakuController;
    if (ctr == null) return;
    showBottomSheet((context, setState) {
      final theme = Theme.of(context);
      return Container(
        margin: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
        ),
        child: Column(
          children: [
            Container(
              height: 45,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: theme.colorScheme.outline.withValues(alpha: 0.1),
                  ),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('弹幕列表'),
                  iconButton(
                    onPressed: () => setState(() {}),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Material(
                type: .transparency,
                clipBehavior: .hardEdge,
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(12),
                ),
                child: CustomScrollView(
                  slivers: [
                    ?_buildDanmakuList(ctr.staticDanmaku.nonNulls.toList()),
                    ?_buildDanmakuList(
                      ctr.scrollDanmaku.expand((e) => e).toList(),
                    ),
                    ?_buildDanmakuList(ctr.specialDanmaku.toList()),
                    const SliverToBoxAdapter(child: SizedBox(height: 12)),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget? _buildDanmakuList(List<DanmakuItem<DanmakuExtra>> list) {
    if (list.isEmpty) return null;

    return SliverList.builder(
      itemCount: list.length,
      itemBuilder: (context, index) {
        final item = list[index];
        final extra = item.content.extra! as VideoDanmaku;
        return ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          onLongPress: () => Utils.copyText(item.content.text),
          title: Text(
            item.content.text,
            style: const TextStyle(fontSize: 14),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Builder(
                builder: (context) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    iconButton(
                      onPressed: () async {
                        if (await HeaderControl.likeDanmaku(
                              extra,
                              plPlayerController.cid!,
                            ) &&
                            context.mounted) {
                          (context as Element).markNeedsBuild();
                        }
                      },
                      icon: extra.isLike
                          ? const Icon(CustomIcons.player_dm_tip_like_solid)
                          : const Icon(CustomIcons.player_dm_tip_like),
                    ),
                    if (extra.like > 0)
                      Positioned(
                        left: 24.5,
                        top: 1.5,
                        child: Text(
                          extra.like.toString(),
                          style: const TextStyle(
                            fontSize: 10.5,
                            letterSpacing: 0,
                            // fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (item.content.selfSend)
                iconButton(
                  onPressed: () => HeaderControl.deleteDanmaku(
                    extra.id,
                    plPlayerController.cid!,
                  ).then((_) => item.expired = true),
                  icon: const Icon(CustomIcons.player_dm_tip_recall),
                )
              else
                iconButton(
                  onPressed: () => HeaderControl.reportDanmaku(
                    context,
                    extra: extra,
                    ctr: plPlayerController,
                  ),
                  icon: const Icon(CustomIcons.player_dm_tip_back),
                ),
            ],
          ),
        );
      },
    );
  }

  late final isFileSource = videoDetailCtr.isFileSource;

  static const btnWidth = 42.0;
  static const btnHeight = 34.0;
  static const btnStyle = ButtonStyle(padding: WidgetStatePropertyAll(.zero));

  Widget _buildLocalVerificationHeader(BuildContext context) {
    final isFullScreen = this.isFullScreen;
    final input = plPlayerController.systemSession?.input;
    final onlineDash = input is RegisteredManifestSystemInput;
    final sdrComparison = input is LocalSystemInput && input.sdrFormat != null;
    showCurrTimeIfNeeded(isFullScreen);
    return Padding(
      padding: const .symmetric(vertical: 12),
      child: PlayerBar(
        left: Row(
          mainAxisSize: .min,
          children: [
            SizedBox(
              width: btnWidth,
              height: btnHeight,
              child: IconButton(
                tooltip: '返回',
                style: btnStyle,
                icon: const Icon(
                  FontAwesomeIcons.arrowLeft,
                  size: 15,
                  color: Colors.white,
                ),
                onPressed: () =>
                    plPlayerController.onPopInvokedWithResult(false, null),
              ),
            ),
            SizedBox(
              width: btnWidth,
              height: btnHeight,
              child: IconButton(
                tooltip: '返回原视频',
                style: btnStyle,
                icon: const Icon(
                  Icons.replay_circle_filled_outlined,
                  size: 19,
                  color: Colors.white,
                ),
                onPressed: () => videoDetailCtr.exitLocalVerification(),
              ),
            ),
          ],
        ),
        right: Row(
          mainAxisSize: .min,
          children: [
            ...?timeBatteryWidgets,
            Obx(() {
              plPlayerController.outputEpoch.value;
              if (plPlayerController.systemAudioTracks.length <= 1) {
                return const SizedBox.shrink();
              }
              return SizedBox(
                width: btnWidth,
                height: btnHeight,
                child: IconButton(
                  tooltip: '音轨',
                  style: btnStyle,
                  icon: const Icon(
                    Icons.audiotrack,
                    size: 19,
                    color: Colors.white,
                  ),
                  onPressed: () => _showSystemAudioTracksDialog(context),
                ),
              );
            }),
            SizedBox(
              width: btnWidth,
              height: btnHeight,
              child: IconButton(
                tooltip: '播放信息',
                style: btnStyle,
                icon: const Icon(
                  Icons.info_outline,
                  size: 19,
                  color: Colors.white,
                ),
                onPressed: () => showPlayerInfo(
                  context,
                  controller: plPlayerController,
                ),
              ),
            ),
          ],
        ),
        title: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Text(
              onlineDash
                  ? '在线双轨受控验证'
                  : sdrComparison
                  ? '本地 SDR 同源对照'
                  : '本地杜比视界验证',
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
            Text(
              onlineDash
                  ? '系统播放器 · 受控验证 · 原生 DV 未验证'
                  : sdrComparison
                  ? 'AVPlayer · 返回原视频可恢复进度'
                  : '系统播放器 · 结果不代表已验证',
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (plPlayerController.isVerificationSession ||
        plPlayerController.isLocalVerification ||
        videoDetailCtr.isLocalVerificationActive) {
      return _buildLocalVerificationHeader(context);
    }
    final isFullScreen = this.isFullScreen;
    final isFSOrPip = isFullScreen || plPlayerController.isDesktopPip;
    final showFSActionItem =
        !isFileSource && plPlayerController.showFSActionItem && isFSOrPip;
    showCurrTimeIfNeeded(isFullScreen);

    Widget? title;
    if (introController.videoDetail.value.title != null &&
        (isFullScreen ||
            ((!horizontalScreen || plPlayerController.isDesktopPip) &&
                !isPortrait))) {
      title = Padding(
        key: titleKey,
        padding: isPortrait
            ? EdgeInsets.zero
            : const EdgeInsets.only(right: 10),
        child: Obx(
          () {
            final videoDetail = introController.videoDetail.value;
            final String title;
            if (isFileSource || videoDetail.videos == 1) {
              title = videoDetail.title!;
            } else {
              title =
                  videoDetail.pages
                      ?.firstWhereOrNull(
                        (e) => e.cid == videoDetailCtr.cid.value,
                      )
                      ?.part ??
                  videoDetail.title!;
            }
            return MarqueeText(
              title,
              spacing: 30,
              velocity: 30,
              strutStyle: const StrutStyle(fontSize: 16, leading: 0),
              style: const TextStyle(color: Colors.white, fontSize: 16),
              provider: effectiveProvider,
            );
          },
        ),
      );
      if (introController.isShowOnlineTotal) {
        title = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            title,
            Obx(
              () => Text(
                '${introController.total.value}人正在看',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        );
      }
    }

    return Padding(
      padding: const .symmetric(vertical: 12),
      child: Column(
        mainAxisSize: .min,
        children: [
          PlayerBar(
            left: Row(
              mainAxisSize: .min,
              children: [
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: IconButton(
                    tooltip: '返回',
                    style: btnStyle,
                    icon: const Icon(
                      FontAwesomeIcons.arrowLeft,
                      size: 15,
                      color: Colors.white,
                    ),
                    onPressed: () =>
                        plPlayerController.onPopInvokedWithResult(false, null),
                  ),
                ),
                if (!plPlayerController.isDesktopPip &&
                    (!isFullScreen || !isPortrait))
                  SizedBox(
                    width: btnWidth,
                    height: btnHeight,
                    child: IconButton(
                      tooltip: '返回主页',
                      style: btnStyle,
                      icon: const Icon(
                        FontAwesomeIcons.house,
                        size: 15,
                        color: Colors.white,
                      ),
                      onPressed: plPlayerController.onCloseAll,
                    ),
                  ),
              ],
            ),
            right: Row(
              mainAxisSize: .min,
              children: [
                // show current datetime
                ...?timeBatteryWidgets,
                if (PlatformUtils.isDesktop && !plPlayerController.isDesktopPip)
                  Obx(() {
                    final isAlwaysOnTop =
                        plPlayerController.isAlwaysOnTop.value;
                    return SizedBox(
                      width: btnWidth,
                      height: btnHeight,
                      child: IconButton(
                        style: btnStyle,
                        tooltip: '${isAlwaysOnTop ? '取消' : ''}置顶',
                        onPressed: () =>
                            plPlayerController.setAlwaysOnTop(!isAlwaysOnTop),
                        icon: isAlwaysOnTop
                            ? const Icon(
                                size: 19,
                                Icons.push_pin,
                                color: Colors.white,
                              )
                            : const Icon(
                                size: 19,
                                Icons.push_pin_outlined,
                                color: Colors.white,
                              ),
                      ),
                    );
                  }),
                if (!isFileSource) ...[
                  if (!isFSOrPip) ...[
                    if (videoDetailCtr.isUgc)
                      SizedBox(
                        width: btnWidth,
                        height: btnHeight,
                        child: IconButton(
                          tooltip: '听音频',
                          style: btnStyle,
                          onPressed: videoDetailCtr.toAudioPage,
                          icon: const Icon(
                            Icons.headphones_outlined,
                            size: 19,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    SizedBox(
                      width: btnWidth,
                      height: btnHeight,
                      child: IconButton(
                        tooltip: '投屏',
                        style: btnStyle,
                        onPressed: videoDetailCtr.onCast,
                        icon: const Icon(
                          Icons.cast,
                          size: 19,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                  if (kDebugMode || plPlayerController.enableSponsorBlock)
                    SizedBox(
                      width: btnWidth,
                      height: btnHeight,
                      child: IconButton(
                        tooltip: '提交片段',
                        style: btnStyle,
                        onPressed: () => videoDetailCtr.onBlock(context),
                        icon: const Icon(
                          CustomIcons.shield_play_arrow,
                          size: 20,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
                if (plPlayerController.enableBlock)
                  Obx(
                    () => videoDetailCtr.segmentProgressList.isNotEmpty
                        ? SizedBox(
                            width: btnWidth,
                            height: btnHeight,
                            child: IconButton(
                              tooltip: '片段信息',
                              style: btnStyle,
                              onPressed: videoDetailCtr.showSBDetail,
                              icon: const Icon(
                                MdiIcons.advertisements,
                                size: 19,
                                color: Colors.white,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                if (!isPortrait || isFullScreen || PlatformUtils.isDesktop) ...[
                  SizedBox(
                    width: btnWidth,
                    height: btnHeight,
                    child: IconButton(
                      tooltip: '发弹幕',
                      style: btnStyle,
                      onPressed: videoDetailCtr.showShootDanmakuSheet,
                      icon: const Icon(
                        Icons.comment_outlined,
                        size: 19,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: btnWidth,
                    height: btnHeight,
                    child: Obx(
                      () {
                        final enableShowDanmaku =
                            plPlayerController.enableShowDanmaku.value;
                        return IconButton(
                          tooltip: "${enableShowDanmaku ? '关闭' : '开启'}弹幕",
                          style: btnStyle,
                          onPressed: () {
                            final newVal = !enableShowDanmaku;
                            plPlayerController.enableShowDanmaku.value = newVal;
                            if (!plPlayerController.tempPlayerConf) {
                              setting.put(
                                SettingBoxKey.enableShowDanmaku,
                                newVal,
                              );
                            }
                          },
                          icon: enableShowDanmaku
                              ? const Icon(
                                  size: 20,
                                  CustomIcons.dm_on,
                                  color: Colors.white,
                                )
                              : const Icon(
                                  size: 20,
                                  CustomIcons.dm_off,
                                  color: Colors.white,
                                ),
                        );
                      },
                    ),
                  ),
                ],
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: IconButton(
                    tooltip: '弹幕设置',
                    style: btnStyle,
                    onPressed: showSetDanmaku,
                    icon: const Icon(
                      size: 20,
                      CustomIcons.dm_settings,
                      color: Colors.white,
                    ),
                  ),
                ),
                if ((Platform.isAndroid && PiliAndroidHelper.isPipAvailable) ||
                    (Platform.isIOS && IOSPipHelper.isAvailable) ||
                    (PlatformUtils.isDesktop && !isFullScreen))
                  SizedBox(
                    width: btnWidth,
                    height: btnHeight,
                    child: IconButton(
                      tooltip: '画中画',
                      style: btnStyle,
                      onPressed: () {
                        if (PlatformUtils.isDesktop) {
                          plPlayerController.toggleDesktopPip();
                        } else {
                          plPlayerController.togglePip();
                        }
                      },
                      icon: const Icon(
                        Icons.picture_in_picture_outlined,
                        size: 19,
                        color: Colors.white,
                      ),
                    ),
                  ),
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: IconButton(
                    tooltip: "更多设置",
                    style: btnStyle,
                    onPressed: showSettingSheet,
                    icon: const Icon(
                      Icons.more_vert_outlined,
                      size: 19,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            title: title,
          ),
          if (showFSActionItem)
            Row(
              mainAxisAlignment: .end,
              crossAxisAlignment: .start,
              children: [
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: Obx(
                    () => ActionItem(
                      expand: false,
                      icon: const Icon(
                        FontAwesomeIcons.thumbsUp,
                        color: Colors.white,
                      ),
                      selectIcon: const Icon(FontAwesomeIcons.solidThumbsUp),
                      selectStatus: introController.hasLike.value,
                      semanticsLabel: '点赞',
                      animation: introController.tripleAnimation,
                      onStartTriple: () {
                        plPlayerController.tripling = true;
                        introController.onStartTriple();
                      },
                      onCancelTriple: ([bool isTapUp = false]) {
                        plPlayerController
                          ..tripling = false
                          ..hideTaskControls();
                        introController.onCancelTriple(isTapUp);
                      },
                    ),
                  ),
                ),
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: Obx(
                    () => ActionItem(
                      expand: false,
                      animation: introController.tripleAnimation,
                      icon: const Icon(
                        FontAwesomeIcons.b,
                        color: Colors.white,
                      ),
                      selectIcon: const Icon(FontAwesomeIcons.b),
                      onTap: introController.actionCoinVideo,
                      selectStatus: introController.hasCoin,
                      semanticsLabel: '投币',
                    ),
                  ),
                ),
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: Obx(
                    () => ActionItem(
                      expand: false,
                      animation: introController.tripleAnimation,
                      icon: const Icon(
                        FontAwesomeIcons.star,
                        color: Colors.white,
                      ),
                      selectIcon: const Icon(FontAwesomeIcons.solidStar),
                      onTap: () => introController.showFavBottomSheet(context),
                      onLongPress: () => introController.showFavBottomSheet(
                        context,
                        isLongPress: true,
                      ),
                      selectStatus: introController.hasFav.value,
                      semanticsLabel: '收藏',
                    ),
                  ),
                ),
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: ActionItem(
                    expand: false,
                    icon: const Icon(CustomIcons.download, color: Colors.white),
                    onTap: () => videoDetailCtr.onDownload(context),
                    text: '缓存',
                    semanticsLabel: '缓存',
                  ),
                ),
                SizedBox(
                  width: btnWidth,
                  height: btnHeight,
                  child: ActionItem(
                    expand: false,
                    icon: const Icon(
                      FontAwesomeIcons.shareFromSquare,
                      color: Colors.white,
                    ),
                    onTap: () => introController.actionShareVideo(context),
                    semanticsLabel: '分享',
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Native Windows gpu-next geometry controls.
///
/// The same values are editable from the player surface with Ctrl+wheel,
/// Ctrl+drag, Shift/Alt+wheel and trackpad gestures. This panel exists because
/// Windows desktop users may not discover the modifiers.
class _WindowsGeometrySettings extends StatelessWidget {
  const _WindowsGeometrySettings({
    required this.geometry,
    required this.titleStyle,
  });

  final WindowsGeometryStore geometry;
  final TextStyle titleStyle;

  static const _zoomOptions = <double>[1, 1.25, 1.5, 2, 3, 4];

  static double _nearestZoom(double zoom) {
    var best = _zoomOptions.first;
    for (final option in _zoomOptions.skip(1)) {
      if ((option - zoom).abs() < (best - zoom).abs()) best = option;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<WindowsGeometry>(
      valueListenable: geometry,
      builder: (context, value, _) {
        final zoom = _nearestZoom(value.zoom);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PopupListTile<WindowsAspectMode>(
              dense: true,
              leading: const Icon(Icons.aspect_ratio, size: 20),
              title: Text('画面比例', style: titleStyle),
              value: () => (value.aspect, value.aspect.label),
              itemBuilder: (_) => enumItemBuilder(WindowsAspectMode.values),
              onSelected: (aspect, setState) {
                geometry.setAspect(aspect);
                setState();
              },
              descPosType: .subtitle,
            ),
            PopupListTile<WindowsCropMode>(
              dense: true,
              leading: const Icon(Icons.crop, size: 20),
              title: Text('画面裁剪', style: titleStyle),
              value: () => (value.crop, value.crop.label),
              itemBuilder: (_) => enumItemBuilder(WindowsCropMode.values),
              onSelected: (crop, setState) {
                geometry.setCrop(crop);
                setState();
              },
              descPosType: .subtitle,
            ),
            PopupListTile<double>(
              dense: true,
              leading: const Icon(Icons.zoom_in, size: 20),
              title: Text('画面缩放', style: titleStyle),
              value: () => (zoom, '${(value.zoom * 100).round()}%'),
              itemBuilder: (_) => _zoomOptions
                  .map(
                    (option) => PopupMenuItem<double>(
                      value: option,
                      child: Text('${(option * 100).round()}%'),
                    ),
                  )
                  .toList(),
              onSelected: (zoom, setState) {
                geometry.setZoom(zoom);
                setState();
              },
              descPosType: .subtitle,
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.restart_alt, size: 20),
              title: Text('重置画面', style: titleStyle),
              onTap: geometry.reset,
            ),
          ],
        );
      },
    );
  }
}

class _PlaybackInfoRow {
  const _PlaybackInfoRow(this.title, this.value);

  final String title;
  final String value;
}

class _PlaybackInfoSnapshot {
  const _PlaybackInfoSnapshot({
    required this.hasController,
    required this.structuredReport,
    required this.structuredExportReport,
    required this.dynamicRange,
    required this.rows,
  });

  factory _PlaybackInfoSnapshot.capture({
    PlPlayerController? controller,
    Object? player,
    String? dynamicRange,
    IosDisplayMonitor? iosDisplay,
  }) {
    String? clean(Object? value) {
      if (value == null) return null;
      final text = value.toString().trim();
      if (text.isEmpty) return null;
      return DiagnosticsSanitizer.sanitize(text);
    }

    String? structured;
    String? structuredExport;
    if (controller != null) {
      try {
        // 一次读取同一份报告，分别保留显示文本与结构化导出文本。
        final report = controller.playbackReport;
        try {
          structured = clean(report.toDisplayText());
        } catch (_) {
          structured = null;
        }
        try {
          structuredExport = clean(report.toExportText());
        } catch (_) {
          structuredExport = null;
        }
      } catch (_) {
        structured = null;
        structuredExport = null;
      }
    }

    String? range = clean(dynamicRange);
    if (range == null && controller != null) {
      try {
        range = clean(controller.dynamicRangeReport);
      } catch (_) {
        range = null;
      }
    }
    if (range == null && iosDisplay != null) {
      try {
        range = clean(iosDisplay.value.report);
      } catch (_) {
        range = null;
      }
    }

    Object? playerInfo = player;
    if (playerInfo == null && controller != null) {
      try {
        playerInfo = controller.videoPlayerController;
      } catch (_) {
        playerInfo = null;
      }
    }

    return _PlaybackInfoSnapshot(
      hasController: controller != null,
      structuredReport: structured,
      structuredExportReport: structuredExport,
      dynamicRange: range,
      rows: _readPlayerInfoRows(playerInfo),
    );
  }

  final bool hasController;
  final String? structuredReport;
  final String? structuredExportReport;
  final String? dynamicRange;
  final List<_PlaybackInfoRow> rows;

  bool get isEmpty =>
      structuredReport == null &&
      structuredExportReport == null &&
      dynamicRange == null &&
      rows.isEmpty;

  String get exportText {
    if (hasController) {
      final report = structuredExportReport;
      if (report != null && report.isNotEmpty) {
        return DiagnosticsSanitizer.sanitize(report);
      }
      return '当前没有可用的播放信息';
    }
    final buffer = StringBuffer();
    if (dynamicRange case final range?) buffer.writeln(range);
    for (final row in rows) {
      buffer.writeln('${row.title}: ${row.value}');
    }
    if (buffer.isEmpty) return '当前没有可用的播放信息';
    return DiagnosticsSanitizer.sanitize(buffer.toString().trim());
  }
}

List<_PlaybackInfoRow> _readPlayerInfoRows(Object? player) {
  if (player == null) return const [];

  String? sanitize(Object? value) {
    if (value == null) return null;
    final text = value.toString().trim();
    if (text.isEmpty) return null;
    return DiagnosticsSanitizer.sanitize(text);
  }

  String? numericText(Object? value) {
    if (value is num) {
      if (!value.isFinite) return null;
      return sanitize(value);
    }
    if (value is String) {
      final parsed = num.tryParse(value.trim());
      if (parsed == null || !parsed.isFinite) return null;
      return sanitize(parsed);
    }
    return null;
  }

  String readNumber(Object? Function() read) {
    try {
      return numericText(read()) ?? '未确认';
    } catch (_) {
      return '未确认';
    }
  }

  String readResolution() {
    try {
      final dynamic target = player;
      final dynamic state = target.state;
      final width = state.width;
      final height = state.height;
      if (width is num && height is num && width.isFinite && height.isFinite) {
        return sanitize('${width.toInt()}x${height.toInt()}') ?? '未确认';
      }
    } catch (_) {}
    return '未确认';
  }

  String readMediaCount() {
    try {
      final dynamic target = player;
      final dynamic state = target.state;
      final dynamic medias = state.playlist.medias;
      if (medias is List) {
        return sanitize(medias.length) ?? '未确认';
      }
    } catch (_) {}
    return '未确认';
  }

  String readVolume() {
    try {
      final dynamic target = player;
      final dynamic state = target.state;
      final fromState = numericText(state.volume);
      if (fromState != null) return fromState;
    } catch (_) {}
    try {
      final dynamic target = player;
      return readNumber(() => target.getProperty('volume'));
    } catch (_) {
      return '未确认';
    }
  }

  String readHwdec() {
    try {
      final dynamic target = player;
      final raw = target.getProperty('hwdec-current');
      final text = raw?.toString().trim().toLowerCase();
      if (text != null && _safeHwdecValues.contains(text)) {
        return sanitize(text) ?? '未确认';
      }
    } catch (_) {}
    return '未确认';
  }

  String readRate() {
    try {
      final dynamic target = player;
      final dynamic state = target.state;
      return numericText(state.rate) ?? '未确认';
    } catch (_) {
      return '未确认';
    }
  }

  return [
    _PlaybackInfoRow('Resolution', readResolution()),
    _PlaybackInfoRow('Media', readMediaCount()),
    _PlaybackInfoRow('rate', readRate()),
    _PlaybackInfoRow('Volume', readVolume()),
    _PlaybackInfoRow('hwdec', readHwdec()),
  ];
}

const _safeHwdecValues = <String>{
  'no',
  'yes',
  'auto',
  'auto-safe',
  'videotoolbox',
  'videotoolbox-copy',
  'mediacodec',
  'mediacodec-copy',
  'd3d11va',
  'd3d11va-copy',
  'dxva2',
  'dxva2-copy',
  'nvdec',
  'nvdec-copy',
  'cuda',
  'cuda-copy',
  'vaapi',
  'vaapi-copy',
  'vdpau',
  'drm',
  'rkmpp',
  'vulkan',
};
