# PiliPlus iOS HDR 与杜比视界开发文档

更新于 2026-12-16，代码基线为 `main` 的 `c84b1f74b`。本文记录 iPhone、iPad 点播播放器的实现和验收方法。跨平台设计见[功能支持实施方案](PiliPlus_HDR与杜比视界_功能支持实施方案.md)，原生依赖沿革见[接入方案](PiliPlus_HDR与杜比视界_media_kit_hdr_接入方案.md)。

**当前主路径是 mpv 解码与渲染，iOS Metal 图层显示，Core Animation 负责高光映射。** HDR10、HLG 和杜比视界（DV）映射均有运行时校验。AVPlayer 系统播放链路已接入，但主线默认验证矩阵为空，不能据此宣布系统原生 DV 已开放。本文核对了代码和历史日志，未对当前版本重新进行真机亮度或色准测量。

## 1. 如何判断一次播放成功

先在「播放信息 → 视频动态范围」点击复制报告。按下面顺序读，前一项缺失时先查对应环节。

| 问题 | 查看什么 | 可得出的结论 |
| --- | --- | --- |
| 实际拿到了什么视频？ | 请求档位、接口可用档位、实际轨道、初始化段 | 请求 126 但实际 125，只能用于验收 HDR。126 本身也不能确定 Profile |
| 解码有没有丢精度？ | 解码器、硬件像素格式、源与滤镜后位深 | VideoToolbox 输出 P010 说明解码保留了 10 位，还需核对后续处理 |
| DV 动态信息有没有生效？ | 初始化段配置、前后矩阵、当前 `vo-passes` | mpv 路径要有当前重塑证据。仅使用 HDR10/HLG 基础层时应单独标记 |
| HDR 帧是否送到正确图层？ | mpv 目标、图层色彩空间与位深、EDR 开关、窗口状态、当前代已呈现帧 | 全部吻合才确认对应输出。仅有 `gpu-next`、PQ 标签或 AVPlayer 支持标志均不够 |
| 高光是否正确？ | 当前与潜在 headroom、映射元数据、同屏同片段系统参考 | 软件状态可定位故障。高光细节、肤色、中灰和亮度需在相同环境下单独验收 |

### 历史回归样例

早期原型 `5ff6ad4d5` 出现过 Profile 5 / 8.4 播放失败、HDR 偶发提示「输出或帧信息未确认」后卡死、单击无法唤出控制栏。调整 P010、宿主挂载和交互后，`35e54abf2` 阶段反馈已能播放，仍有过曝和亮度未提升。两份真机报告的关键字段相同。

```text
请求 126 → 实际 125，可用 125/120/116/80/64/32/16
输入及滤镜后 bt.2020 / pq / bt.2020-ncl，hwfmt p010
gpu-next (configured=yes) / videotoolbox
headroom 1.20/8.00，AVPlayer HDR 支持
目标 bt.2020 / pq，EDR层 关 (kCGColorSpaceITUR_2100_PQ)
```

这组数据可确认该次播放拿到 PQ 轨、硬解输出 P010、Metal 图层未开启 EDR。旧宿主在 EDR 关闭时直接返回，重复提交事务也无法首次开启。潜在余量 8.00 不代表当时能达到 8 倍亮度。两份记录均没有 126，无法判断 Profile 5 的重塑效果，也无法据此确定接口缺轨原因。后续应分别保留真实 125、126 和缺轨回退三类样本。

## 2. 代码入口与选路

| 维护任务 | 入口 | 职责 |
| --- | --- | --- |
| 画质与片源 | [视频页控制器](../lib/pages/video/controller.dart)、[选轨](../lib/plugin/pl_player/hdr/track_selection.dart)、[初始化段探测](../lib/plugin/pl_player/hdr/dv_probe.dart) | 区分用户偏好、实际可用轨和流内元数据 |
| 设备与播放策略 | [显示能力](../lib/plugin/pl_player/hdr/ios_display.dart)、[候选排序](../lib/plugin/pl_player/hdr/playback_policy.dart)、[验证矩阵](../lib/plugin/pl_player/hdr/verification_matrix.dart) | 为已选视频轨确定可尝试的输出，另行处理换轨 |
| 播放与首帧 | [播放器控制器](../lib/plugin/pl_player/controller.dart)、[挂载](../lib/plugin/pl_player/output/ios_video_mount.dart)、[输出判定](../lib/plugin/pl_player/hdr/ios_surface.dart) | 绑定宿主、遮罩预播、验证首帧、释放或切换输出 |
| 原生显示 | [Metal 宿主](../packages/media_kit_libs_ios_video/ios/Classes/MpvHostView+iOS.swift)、[iOS 显示事件](../packages/media_kit_libs_ios_video/ios/Classes/MpvSurfacePlugin+iOS.swift) | 请求 EDR、管理元数据、跟踪帧呈现和屏幕变化 |
| 恢复与诊断 | [失败记录](../lib/plugin/pl_player/hdr/recovery_ledger.dart)、[播放报告](../lib/plugin/pl_player/hdr/playback_report.dart)、[脱敏](../lib/plugin/pl_player/hdr/diagnostics_sanitizer.dart) | 隔离旧回调、控制重试范围、保存失败证据 |

[视频动态范围设置](../lib/plugin/pl_player/hdr/dynamic_range_mode.dart)有自动、优先 HDR、优先杜比视界、强制 SDR 四种模式。偏好受接口授权、画质和网络条件限制。单次失败不应改写全局偏好。

**系统版本边界。** [Podfile](../ios/Podfile) 的最低版本为 iOS 15。普通 SDR 可继续走 Flutter 纹理。iOS 15 不启用 mpv EDR。iOS 16 及以上在活动屏幕可识别、潜在 EDR 余量大于 1 时允许遮罩试播，还要检查对应 PQ 或 HLG 能力。当前余量在申请 EDR 前可能只有 1，不能据此提前排除设备，也不能用余量的短暂波动反复触发切流。

### 轨道和兼容层

| 片源 | mpv 路径的关键条件 | 失败时的边界 |
| --- | --- | --- |
| HDR10 / HLG | 普通 HDR 的输入和滤镜后均需 BT.2020 与有效 PQ 或 HLG，目标与图层匹配 | 输出证据不足时保持遮罩，转入恢复流程 |
| DV Profile 5 | 有效 `dvcC` / `dvvC`，Profile 5、兼容 ID 0、RPU 和 BL 存在、EL 不存在 | 无 HDR10/HLG 兼容层。缺少重塑时换候选，禁止直接显示未重塑画面 |
| DV Profile 8.1 | 兼容 ID 1、传递特性 16，优先动态重塑 | 满足策略时可用同轨 HDR10 基础层 |
| DV Profile 8.4 | 兼容 ID 4、传递特性 18，优先动态重塑 | 满足策略时可用同轨 HLG 基础层 |

详见[流元数据](../lib/plugin/pl_player/hdr/stream_metadata.dart)和[杜比播放模式](../lib/plugin/pl_player/hdr/dolby_playback.dart)。iOS 不沿用 Windows 对缺失传递特性的临时推断。动态路径要求源与滤镜后矩阵均为 `dolbyvision`，且本次渲染有新的 libplacebo 重塑过程。若矩阵明确记录动态映射失败，基础层也必须有独立通过记录才能尝试。重塑成功记为 `edrMapped`，兼容层按实际 PQ 或 HLG 输出记录。

### AVPlayer 系统路线的开放条件

[DASH 输入适配](../lib/plugin/pl_player/output/dash/dash_system_input.dart)与[清单生成](../lib/plugin/pl_player/output/dash/hls_manifest.dart)负责将符合条件的分轨组织成 HLS fMP4 输入，交给[系统播放器](../lib/plugin/pl_player/output/system_player.dart)及 [Swift 会话](../packages/media_kit_libs_ios_video/ios/Classes/AVPlaybackSession.swift)。该路线与 mpv 直接读取 DASH 分轨分别验证。

1. 按设备、完整系统版本、显示能力、Profile、封装、后端六项精确匹配验证记录。未知组合不自动放行，同一组合的失败记录优先。
2. 设备须具备对应显示和系统播放资格，且当前音视频组合能生成有效、已登记的正式 HLS 清单。本地验证输入和失效清单均不进入自动播放。
3. 同轨系统候选满足条件时排在 mpv EDR 前。默认 `VerificationMatrix.empty`，临时验证菜单已在 `1d57bf45c` 移除。新增记录前应保留脱敏真机证据，不能将 mpv 映射结果登记为 AVPlayer 原生通过。

## 3. 从解码到显示

1. **建立输出。** 绑定当前 mpv 句柄与原生视图，媒体打开前设置 `gpu-next`、Vulkan、MoltenVK、`target-colorspace-hint=yes`。仅在使用 VideoToolbox 的 EDR 路径请求 `hwdec-image-format=p010`。当前依赖的旧纹理补丁可能让自动格式落到 8 位 BGRA，需回读实际位深。
2. **主动启用 EDR。** Swift 宿主在符合条件时显式设置 `wantsExtendedDynamicRangeContent = true`。不能假定 MoltenVK 选择了 PQ 色彩空间就会替 iOS 开启 EDR。退出时撤销请求，只清理宿主自己写入的元数据。
3. **配置高光映射。** [峰值策略](../lib/plugin/pl_player/hdr/ios_hdr_mapping.dart)设置 `target-colorspace-hint-mode=source`。从目标、滤镜后和源的 `max-luma`、`max-cll` 取 203–10000 范围内最高可信值。缺失时回退到 PQ 上限 10000，这个值不代表屏幕实测亮度。系统元数据可用时，PQ 使用 `CAEDRMetadata.hdr10`，最小亮度 0、最大亮度取上述峰值、`opticalOutputScale=10000`。HLG 使用 `CAEDRMetadata.hlg`。保留其他组件写入的元数据。
4. **遮罩预播。** [预播逻辑](../lib/plugin/pl_player/output/ios_preroll.dart)在静音状态下有限推进。当前控制器传入 2800 ms 的推进上限，区别于类默认值和整体加载超时。页面失活、用户暂停或音频中断时停止推进。检查恢复位置、音量和播放意图，避免首帧泄露或提前出声。
5. **确认当前帧。** Metal 宿主跟踪 drawable 呈现回调及 `presentedTime`，按代次隔离旧帧。Dart 同时检查图层在窗口内、已呈现、图层与视频精度至少 10 位、EDR 已开、潜在余量大于 1、色域和传递函数相符。扩展线性图层若缺少实际线性转换证据，仍判为未知。通过后才移除[视频遮罩](../lib/pages/video/widgets/ios_video_mask.dart)。

## 4. 故障定位与功能边界

| 现象 | 优先检查 | 处理原则 |
| --- | --- | --- |
| 126 变成 125 | 可用档位、实际选轨、探测结果、回退原因 | 区分接口未返回、策略跳过与播放失败。缺轨时换已确认的 126 样片再测 |
| 黑屏、无首帧或卡住 | 视图是否在窗口内、尺寸、当前代呈现事件、预播是否被暂停 | 只在实测 VideoToolbox 位深不足时重试一次软解，并重新执行全部校验。单纯超时不触发软解 |
| 过曝、亮度不升 | 对比源、滤镜后、目标和图层，记录 EDR 开关、元数据、两种余量和亮度设置 | 先排除 8 位降级和图层未开启，再查峰值、传递函数和重复映射。用相同片段对照系统播放 |
| 切轨后反复重试 | 会话、候选、尝试编号和失败类型 | 旧回调忽略。网络错误可换备用地址，单轨主动续期最多一次。解码、封装、输出和显示失败单独处理 |
| 点击失效、缩放错位或后台恢复异常 | [手势分发](../lib/plugin/pl_player/view/view.dart)、[音频生命周期](../lib/plugin/pl_player/hdr/ios_audio_lifecycle.dart)、[后台挂起](../packages/media_kit_libs_ios_video/ios/Classes/BackgroundSuspension.swift) | 分别验证单击和拖动、双指缩放和复位、后台返回及中断后保持用户暂停意图 |

截图、动态 WebP、画面变换等能力由[后端能力表](../lib/plugin/pl_player/hdr/backend_feature_bounds.dart)控制。当前 iOS mpv EDR 缺少已核实的 SDR 取帧转换，禁止普通截图。画中画需要已确认的兼容输出，不能直接拿旧 Flutter 纹理。排查时同时记录功能限制提示和当前后端。

## 5. 构建与回归

**依赖维护。** 使用[本地 iOS 覆盖包](../packages/media_kit_libs_ios_video/README.md)，保留包名和 `Frameworks/.symlinks/mpv/{ios,ios-simulator}` 结构，确保视频插件和事件循环链接同一份 Mpv。版本为 `v0.7.3-mydia.5`，升级时同步修改[下载脚本](../packages/media_kit_libs_ios_video/ios/prepare_frameworks.rb)中的版本与 SHA-256，复查补丁、许可证、P010 和图层行为。

在仓库根目录、Flutter 依赖已解析的环境下手动运行以下回归。[iOS 工作流](../.github/workflows/ios.yml) 只负责发行构建、产物检查和打包上传。模拟器冒烟测试在本地 macOS 上单独运行。

```sh
flutter test --no-pub test/plugin/pl_player test/pages/video/ios_video_mask_test.dart

# macOS，完成工作流中的 Release 构建后检查 Runner.app
bash tool/check_ios_player.sh build/ios/iphoneos/Runner.app
# macOS，使用工作流对应的模拟器环境
bash tool/ios_player_smoke.sh
```

[产物检查](../tool/check_ios_player.sh)验证最低系统版本、单份 Mpv、arm64 架构、插件注册及关键符号。[模拟器冒烟测试](../tool/ios_player_smoke.dart)用于基础播放回归。两者均不能验收真机高光和 DV 动态重塑。

### 真机验收顺序

1. 固定设备、系统版本、亮度和环境光。选一段含暗部、肤色和高光的 HDR10 样片，对照系统播放器，记录启动前后和稳定播放时的 headroom。
2. 依次播放 SDR → HDR10 → HLG → SDR。检查首帧、字幕、弹幕、单击控制栏、缩放和退回 SDR 后的图层状态。
3. 用已确认的 Profile 5、8.1、8.4 分别测试动态映射。另测重塑失败、兼容层和接口缺少 126。逐条标注实际输出，不能共用一份报告。
4. 覆盖冷启动、关闭自动播放、拖动、切画质、后台返回、音频中断、画中画、外接 SDR 屏和 iOS 15 降级。记录是否丢进度、抢播、黑屏或反复重试。
5. 保存脱敏报告与对照结果。只有能复现且证据完整的组合，才进入对应后端的验证矩阵。

```text
提交 / 设备 / 完整 iOS 版本 / 屏幕类型 / 亮度与环境：
样片编号 / 请求与实际档位 / Profile / 兼容 ID / 封装 / 后端：
解码器 / 源与滤镜后位深、矩阵、传递函数 / 重塑证据：
目标 / Metal 格式与色彩空间 / EDR 开关与元数据 / 当前及潜在余量 / 已呈现帧：
参考画面对比 / 操作与复现步骤 / 回退原因 / 结论（通过、失败、未确认）：
```

报告中不要附带 Cookie、令牌、完整播放地址或本机私有路径。
