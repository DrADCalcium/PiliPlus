# PiliPlus 原生 HDR 与杜比视界功能支持实施方案

**首个交付目标是让 Windows 在同一安装包内完成 SDR → HDR10 → SDR 切换，并保留播放进度、弹幕、字幕和控件。** 当设备、片源和播放链路已验证支持原生 Dolby Vision（DV）时，优先原生播放。否则尽量利用 DV 动态元数据映射到 HDR，再依次评估兼容基础层、独立 HDR 片源和 SDR。

| 项目 | 内容 |
|---|---|
| 文档状态 | 技术设计与验收计划 · 2026-12-14 整理 · 尚未实施、编译或真机验收 |
| 分析基线 | [PiliPlus 5501a60e1](https://github.com/DrADCalcium/PiliPlus/tree/5501a60e1fc4a92d4fc3affb3369d2d3185976be) · [Flutter 3.47.9](../.fvmrc) · [依赖锁定版本](../pubspec.lock) |
| 适用范围 | Windows、Android 手机与平板、iOS、iPadOS、macOS。其他平台沿用现有实现 |
| 业务入口 | 普通视频、番剧及课程点播、下载与旧缓存、直播。保留纯音频模式，兼容相册动态照片等独立播放器 |
| 文档分工 | 本文定义产品行为、架构、实施顺序和验收方法。[插件接入专项方案](./PiliPlus_HDR与杜比视界_media_kit_hdr_接入方案.md)补充依赖替换和原生库构建细节 |

**按任务阅读** · [支持范围](#支持范围) · [现状与改造位置](#现状与改造位置) · [播放架构](#播放架构) · [选流与回退](#选流与回退) · [平台实施](#平台实施) · [交互与诊断](#交互与诊断) · [交付计划](#交付计划) · [验收与发布](#验收与发布)

## 支持范围

### 怎样才算支持

画质菜单描述服务端提供的源。播放器详情分别显示源格式、处理方式、应用输出和系统显示状态。只有拿到相应证据，才显示下表中的结果。无法确认的环节标为“未确认”。

| 显示结果 | 必要证据 | 用户实际得到的画面 |
|---|---|---|
| 原生杜比视界 | 对应 Profile、Level 和封装的样片通过系统 DV 路径验证，运行时命中该路径，设备和当前显示模式均支持 | 系统处理 DV 视频及动态元数据。外接设备是否收到 DV 信号需要另行确认 |
| 杜比视界映射到 HDR | 解析并应用受支持的逐帧 RPU 元数据，完成颜色重塑，确认最终 HDR 输出 | 保留可用的 DV 映射信息，实际输出标明 HDR10、scRGB 或 EDR |
| HDR10 或 HLG 兼容层 | 确认 DV 基础层兼容标识和视频颜色参数，按相应传递函数显示 | 以该基础层播放，明确标记未应用 DV 动态元数据 |
| 原生 HDR | HDR10 或 HLG 源经正确的高精度颜色处理，原生输出及系统合成均保留高动态范围 | 显示实际输出路径。HLG 转 PQ、映射至 scRGB 或 EDR 时说明转换关系 |
| SDR | 已验证色调映射至 SDR，或已切换至独立 SDR 流 | 说明采用哪一种路径和回退原因。普通 SDR 片源保持原样 |

HDR10 常用 PQ 传递函数，HLG 采用不同的传递函数。scRGB 是 Windows 可用的线性扩展色彩空间，EDR 是 Apple 系统利用显示亮度余量呈现高动态范围的机制。这些输出信息与片源编码分开记录。单看 10-bit、BT.2020、硬解成功、屏幕变亮或系统 HDR 开关都无法证明当前视频已正确输出。

### 平台目标与运行时选择

下表描述已完成对应验证后的运行时选择。开发先后见[交付计划](#交付计划)。所有组合当前均待验证。

| 平台 | HDR10 与 HLG | 原生 DV 首选 | 原生 DV 不可用时 |
|---|---|---|---|
| Windows | mpv `gpu-next`、libplacebo 与 D3D11，按实际显示能力选择 PQ 或 FP16 scRGB | 预留系统播放器验证。首版不宣称原生 DV | 优先验证 RPU 映射至 HDR，失败再用兼容层或换流 |
| Android | 先验证 mpv 直连 MediaCodec 和 SurfaceView，必要时使用 Media3 | 采用已验证能处理该 Profile 的系统解码显示路径，优先保证颜色与叠加正确 | 已验证的 GPU 映射，或兼容层、备用流 |
| iOS / iPadOS | 系统兼容资源可用 AVPlayerLayer，mpv 分轨资源可用已验证的插件 EDR 输出 | AVPlayer 与 AVPlayerLayer，共用 Apple 媒体适配层 | 按系统版本和设备选择 EDR 映射、兼容层或备用流 |
| macOS | mpv 经 Metal 图层输出 EDR，系统兼容资源可复用 AVPlayerLayer | 与 iOS 共用 AVFoundation 能力判断、资源适配及播放事件 | 按窗口所在屏幕重新判断 EDR、映射与兼容层 |

**本期只处理有播放权限且实际取得的媒体。** 投屏由接收端解码，须另做验证。杜比全景声属于音频能力，独立于 DV。首版不做 SDR 增亮或完整双层 DV 增强层重建。HDR Vivid 单独评估，首版验证其兼容基础层播放或换流。

## 现状与改造位置

### 从取流到显示

```text
视频详情页 / 直播间 / 下载播放
          ↓
接口返回的档位、编码、分轨地址、备用地址或本地文件
          ↓
VideoUtils 与页面控制器选流 → NetworkSource / FileSource
          ↓
PlPlayerController → media_kit → libmpv / FFmpeg → 硬解或软解
          ↓
media_kit_video → Flutter Texture → SimpleVideo
          ↓
Flutter 叠加字幕、弹幕、操作控件
```

当前点播以 `qn=129` 发起探测，请求包含 `fnval=4048` 和 `fourk=1`。实际播放再根据网络、画质和编码偏好选流。`125`、`126`、`129` 是 HDR 真彩、杜比视界、HDR Vivid 的菜单入口。音频列表中的 `dolby.audio` 和直播的“杜比”档位都不足以判断视频格式。

项目的定制 [media_kit 73771ec3](https://github.com/My-Responsitories/media-kit/tree/73771ec38176be2d984a3049c28177bce23b54a0) 管理播放和事件，定制 [media_kit_video 85f0a69e](https://github.com/bggRGjQaUbCoE/media-kit/tree/85f0a69ea66b100882b27a3375c72e5155375343/media_kit_video) 管理视频纹理。硬件解码选项影响解码阶段。切换硬解器或开启峰值分析不能单独改变最终图层。

| 平台 | 已核对的输出实现 | 需要补齐的能力 |
|---|---|---|
| Windows | [ANGLE 共享纹理](https://github.com/bggRGjQaUbCoE/media-kit/blob/85f0a69ea66b100882b27a3375c72e5155375343/media_kit_video/windows/angle_surface_manager.cc#L195)使用 `B8G8R8A8_UNORM`，向 Flutter 注册 BGRA8888 | 独立 HDR 交换链、色彩空间协商、视频矩形与透明叠加 |
| Apple | [iOS](https://github.com/bggRGjQaUbCoE/media-kit/blob/85f0a69ea66b100882b27a3375c72e5155375343/media_kit_video/ios/Classes/plugin/gles/OpenGLESHelpers.swift#L39) 和 [macOS](https://github.com/bggRGjQaUbCoE/media-kit/blob/85f0a69ea66b100882b27a3375c72e5155375343/media_kit_video/macos/Classes/plugin/gl/OpenGLHelpers.swift#L73) 最终使用 `kCVPixelFormatType_32BGRA` | 系统视频图层或高精度 EDR 图层，画中画另行处理 |
| Android | [原生插件](https://github.com/bggRGjQaUbCoE/media-kit/blob/85f0a69ea66b100882b27a3375c72e5155375343/media_kit_video/android/src/main/java/com/alexmercerind/media_kit_video/VideoOutput.java#L72)创建 Flutter SurfaceTexture，再包装为 Surface | 直接验证系统视频 Surface 的格式、dataspace 和合成结果。当前插件未明确保证 HDR，也无法仅凭源码断言所有设备的缓冲位深 |

### 未来改造清单

以下路径均指现有文件。新增模块只在本文中定义，实施时按职责拆分。

| 位置 | 现有行为与实施动作 | 对应验收 |
|---|---|---|
| [点播请求](../lib/http/video.dart) · [播放响应](../lib/models/video/play/url.dart) | 延续权限和请求逻辑。保留实际候选、初始化段、索引、帧率及备用 CDN，区分缺失信息和已确认 SDR | A01、A02 |
| [画质](../lib/models/common/video/video_quality.dart) · [编码](../lib/models/common/video/video_decode_type.dart) · [选流](../lib/utils/video_utils.dart) | 扩展安全解析，消除未知编码及空列表的直接取值。保留用户选择，按实际可播放轨道排序 | A01、A02 |
| [视频控制器](../lib/pages/video/controller.dart) · [数据源](../lib/plugin/pl_player/models/data_source.dart) | 初播、手动切画质、切音轨、补档、续播共用策略。把分轨和备用信息传到会话，EDL 留给 mpv | A02、A06 |
| [核心控制器](../lib/plugin/pl_player/controller.dart) | 分离创建播放器、挂载画面、打开媒体、确认首帧及释放。将错误监听和延迟重试纳入会话管理 | A03、A06、A09 |
| [点播页面](../lib/pages/video/view.dart) · [播放器视图](../lib/plugin/pl_player/view/view.dart) | 移除对纹理控制器的强制依赖，处理透明背景、字幕事件、手势和输出尺寸 | A03、A07 |
| [直播控制器](../lib/pages/live_room/controller.dart) · [尺寸监听](../lib/pages/live_room/controller_mixin/size.dart) · [直播页面](../lib/pages/live_room/view.dart) | 改用统一的视频尺寸和状态事件。换线路、转屏与重连时重评实际格式 | A08 |
| [下载](../lib/http/download.dart) · [缓存元数据](../lib/models_new/download/bili_download_media_file_info.dart) | 新字段可选，旧条目按文件探测。下载偏好与本机输出能力分别管理 | A08 |
| [画中画](../ios/Runner/PipPlugin.swift) · [音量处理](../lib/models/common/audio_normalization.dart) · [动图导出](../lib/plugin/pl_player/widgets/mpv_convert_webp.dart) | 消除无效纹理访问，明确增益、滤镜和导出能力，保留原有 SDR 行为 | A07、A10 |
| [设置](../lib/pages/setting/models/video_settings.dart) · [存储键](../lib/utils/storage_key.dart) · [偏好](../lib/utils/storage_pref.dart) · [播放详情](../lib/pages/video/widgets/header_control.dart) | 统一持久化策略、解释回退原因，去除详情面板对 NativePlayer 的硬依赖 | A05、A09 |

## 播放架构

**一个会话只允许一个音频时钟、一个有效视频输出和一组生效的事件订阅。** 复用已有 `PlPlayerController` 对外提供的播放业务。内核负责打开与同步媒体，输出层负责显示，策略层只决定采用哪一种组合。

```text
原始轨道与用户选择 ──┐
当前屏幕和解码能力 ──┼─→ 有序候选 → 播放会话 → 状态、字幕、弹幕时钟和诊断
用户策略与网络约束 ──┘                   │
                        ┌──────────────┼──────────────┐
                       mpv           Media3        AVPlayer
                        │              │               │
              纹理 / HDR 插件 / 直出   SurfaceView    AVPlayerLayer
```

### 建议模块与数据约定

在 `lib/plugin/pl_player/` 内按 `hdr/`、`backend/` 和 `output/` 分组。下表为拟议接口，最终文件名可沿用项目习惯。能力查询要能表达“支持、缺失、未知”，不可把信息缺失当成肯定结果。

| 对象 | 必需信息或职责 | 更新时机 |
|---|---|---|
| `StreamMetadata` | 轨道标识、实际画质、容器、编码及 Level、位深、色域、传递函数、矩阵、范围、DV 配置与兼容标识、RPU 证据、信息来源 | 解析响应、读取初始化段、收到解码参数或直播格式改变时 |
| `PlaybackSource` | 可用音视频轨道、语言、时长、分片索引、起始时间、备用地址、请求上下文引用、本地文件及可寻址性 | 切集、换轨、链接续期、离线加载时 |
| `DisplayCapabilities` | 显示器标识、当前模式、HDR 可用状态、EDR 余量、支持格式、输出精度、系统版本及采集时间 | 开播、迁屏、热插拔、系统模式改变、恢复前台时 |
| `BackendCapabilities` | 可用内核与输出配对、解码 Profile/Level 和尺寸上限、原生 DV、RPU 重塑、色调映射、字幕与画中画能力 | 构建或设备改变时更新，失败只限制相应组合 |
| `PlaybackCandidate` | 选中的音视频轨道、内核、输出、颜色处理、必要条件、顺序及回退理由 | 每次选择返回一组有序可尝试的候选 |
| `PlayerAdapter` | 打开、播放、暂停、拖动、倍速、音量、切轨和释放。统一上报缓冲、位置、时长、尺寸、字幕、首帧、完成和错误 | 每次切换内核重新绑定。所有事件携带会话及尝试编号 |
| `VideoOutput` | 创建原生宿主或纹理、绑定、更新矩形和显示参数、解绑、销毁 | 按实际输出创建。纯音频无需视频宿主 |
| `PlaybackReport` | 区分请求档位、实际轨道、预期处理、已确认输出、证据来源、未确认项和回退原因 | 每次尝试单独记录，切集清空上次输出标签 |

### 首帧和资源释放

1. **准备会话。** 保存内容 ID、当前播放位置、暂停状态、倍速、音量、音轨、字幕、画面适配和全屏状态。新请求递增会话编号，取消旧计时器、网络任务和订阅。用户切集时使用新集的续播点。
2. **先挂载宿主。** [点播入口](../lib/pages/video/view.dart#L1217)目前在 `videoController` 为空时隐藏播放器，[视图初始化](../lib/plugin/pl_player/view/view.dart#L279)又强制取它。改为先构建有尺寸的视频区域和加载层，允许无纹理控制器的原生视图挂载。区分“宿主就绪”“输出已启动”“首帧已显示”。
3. **只绑定目标输出。** mpv 纹理路径才创建原 `VideoController`。插件路径先做可用性检查，挂载 `HdrVideo` 后调用 `attach()`，成功再打开媒体。轨道就绪后调用 `awaitVideoOutput()`。系统播放器按各自生命周期绑定图层。每个异步返回点都要核对会话编号和尝试编号。
4. **核对首帧并提交状态。** 输出启动只证明渲染器已工作。收到可信首帧事件再撤掉遮罩，单独核实输出色彩。对无法确认首帧或颜色的后端保留相应未知状态。恢复播放意图，避免暂停切换变成自动播放，也避免重复发出播放心跳。
5. **切换或退出。** 先暂停旧音频和取消监听，在宿主仍存在时解绑输出，再销毁宿主和内核。插件即使挂载失败也执行安全清理。只有确认输出可重绑时才复用同一播放器，解绑异常走受控重建。旧回调只能清理自己的资源，不能接管新会话。

[插件生命周期说明](https://pub.dev/packages/media_kit_hdr)规定视图与播放器的先后关系。需要分别测试页面退出、快速切集、挂载超时和暂停中切画质，避免播放器等视图、视图又等播放器的相互等待。

## 选流与回退

### 先选可播放资源，再决定怎样显示

1. **建立实际轨道集合。** 以 `dash.video`、`dash.audio` 和本地可读文件为依据。菜单可以保留无权限的灰色档位。`support_formats` 和 `accept_quality` 只辅助描述与补档。复用 [补档逻辑](../lib/pages/video/controller.dart#L849)，补回后按轨道和编码去重、重新排序，空集合返回明确错误。
2. **保留约束。** 明确的选集、语言、手动画质、网络流量限制、硬解偏好和音轨选择优先。自动模式不因存在 DV 档就越过用户的流量或画质限制。失效链接先更新同轨 URL，避免把 CDN 故障误判为格式不支持。
3. **逐步辨认格式。** 先安全解析 `dvh1`、`dvhe`、`hev1`、`hvc1`、`av01` 和 `avc1`。只对优先候选读取必要的初始化段与解码信息，不并发下载所有视频。保留 HEVC 或 AV1 编码与 DV 配置的独立字段。缺少元数据时标记未知，避免未知编码抛错或直接选取第一条。
4. **验证颜色信息。** 检查容器的色彩与 DV 配置、基础层兼容标识、位深、PQ/HLG、色域、矩阵和范围。`dvh1.08.07` 表示 Profile 8、Level 7，无法据此区分 8.1 与 8.4。初始化段能提示格式，逐帧 RPU 是否存在、被传递和被应用需分别确认。
5. **按显示条件过滤。** 枚举可用的“轨道、内核、输出、颜色处理”组合。先排除不安全的格式组合，再依据策略和可用证据排序。开播后用实际输出校正判断。探测与实播不一致时停止错误画面，重新决策。

### 杜比视界回退顺序

用户选中 DV 或自动策略选到 DV，且当前允许 HDR 时按下表处理。每一级都要能处理当前输入。跳过不具备条件的步骤，避免用不兼容的画面试播。

| 顺序 | 条件与动作 | 示例状态 |
|---|---|---|
| 1 · 系统原生 | 解码器、系统显示路径、封装和具体 Profile 已验证。保留 DV 信令，避免重复色调映射 | 杜比视界 · 系统原生 |
| 2 · 动态映射 | 具备可信的 RPU 应用和颜色重塑能力，输出可保持 HDR。目标按设备选择 PQ、scRGB 或 EDR | 杜比视界 → HDR10 · 已应用动态元数据 |
| 3 · 兼容层 | 片源有已确认的 HDR10 或 HLG 兼容层，后端可以正确显示该层 | 杜比视界 8.4 · HLG 兼容层 |
| 4 · 同内容换流 | 查找独立 HDR10 或 HLG 轨道，保留用户的音轨、当前时间和播放状态 | 已从杜比视界切至 HDR 真彩 |
| 5 · SDR | 可正确还原颜色时映射到 SDR，或使用可播放的独立 SDR 轨道。无安全候选则结束并提示 | 已切换 SDR · 当前屏幕未启用 HDR |

**强制 SDR 或屏幕仅支持 SDR 时**，直接规划安全的 SDR 路径，优先避免不必要的高带宽下载。强制 SDR 只改变本次应用的输出，不能擅自修改系统 HDR 开关。单一 DV 输入在映射至 SDR 前仍需正确还原颜色。

| 输入 | 必须验证 | 无法正确处理时 |
|---|---|---|
| DV Profile 5 | 专用色彩表示、动态元数据传递与重塑。禁止按普通 HEVC 或 HDR10 基础层显示 | 跳过兼容层，改选独立流。离线且无可用转换器时提示该文件所需的播放能力 |
| DV Profile 8.1 | 检查基础层兼容标识与 PQ 信令，验证动态处理与基础层对照 | 可使用 HDR10 兼容层 |
| DV Profile 8.4 | 检查 HLG 兼容标识。若目标只接受 PQ，执行 HLG 到 PQ 的正确转换 | 保留 HLG 兼容播放或换流，禁止只把 HLG 重新标记为 PQ |
| DV Profile 7 及其他格式 | 逐个核实基础层、增强层及解码器支持。双层资源若只读出基础层，明确标注 | 仅开放已验证路径。未知 Profile 不默认归入 8.1 |
| HDR10、HLG 与 HDR Vivid | 按实际传递函数处理。HDR Vivid 单独识别，检查兼容基础层与动态元数据应用情况 | 允许正确的基础层、备用流或 SDR 转换，不伪报完整动态格式 |

依据见 [Dolby 的 Profile 兼容说明](https://professionalsupport.dolby.com/s/article/Dolby-Vision-Encoding-of-mezzanine-assets)、[Apple HLS 的 CODECS 与 SUPPLEMENTAL-CODECS 规范](https://developer.apple.com/streaming/hls-authoring-specification-for-apple-devices.html) 和 [mpv 对动态元数据的说明](https://mpv.io/manual/stable/#options-target-colorspace-hint-mode)。这些资料解释格式能力，实际下发的 Bilibili 样片仍待采集确认。

### 三个可直接复现的决策案例

| 场景 | 正确路径 | 验收重点 |
|---|---|---|
| Windows HDR 屏，P5 和普通 HDR 流均可用 | 先尝试已验证的 P5 映射。没有映射能力时直接取独立 HDR 流 | 无紫绿帧，原始请求、最终档位与回退原因可查 |
| iPad 播放 8.4，系统路径不支持当前封装 | 尝试已验证的 RPU 映射，其次使用 HLG 兼容层 | 输出明确标注动态映射或兼容层。仅凭 `dvh1` 无法确认 |
| 下载的 P5 在 SDR 屏离线打开 | 若能正确重塑颜色再进行 SDR 映射，否则显示“该文件需要支持杜比视界转换的播放器”并允许退出 | 不联网获取备用轨道，不循环重开，不显示错误色彩 |

### 按故障类型恢复

| 事件 | 恢复动作 | 退出条件 |
|---|---|---|
| 链接失效、网络中断 | 同轨备用 CDN → 更新授权范围内的播放地址 → 恢复位置。直播重新请求线路和当前直播点 | 地址刷新有上限，权限不足或用户取消时停止。不要把网络失败写成设备不支持 HDR |
| 解码器不支持、颜色参数冲突 | 按用户硬解偏好选择其他有效解码组合，必要时换轨。遇到无法正确解析的 DV 画面，先停止显示 | 只淘汰失败组合，避免反复套用错误的颜色处理方式 |
| 原生视图创建失败、输出拒绝或首帧超时 | 关闭尝试，解绑并恢复背景，再尝试候选。网络缓冲与输出启动使用不同超时 | 仅在已具备可解码视频帧或轨道就绪后判断渲染超时 |
| 显示器切换、系统 HDR 关闭、外屏移除 | 合并重复通知，重查当前输出。优先重配颜色空间，再重建图层，最后才换源 | 设备稳定后停止重试。短时 EDR 余量下降不触发连续切流 |
| 快速切集、画质切换、离开页面 | 失效旧回调与 [延迟重试](../lib/plugin/pl_player/controller.dart#L1120)，取消订阅，释放宿主，只接受最后一次请求 | 旧会话不得重开视频、写入新进度或恢复音频 |

**防止重试循环。** 在同一内容和显示条件下，以轨道 ID、播放内核、输出方式、颜色处理及能力版本组成失败记录。地址轮换与媒体格式回退分别计数，更新签名 URL 不清除格式失败记录。首版建议同轨地址只主动刷新一次，其他候选逐个尝试一次。全部耗尽时显示原因及“重试”“选择其他画质”，手动重试或有效的能力变化才重新计算。

## 平台实施

### 依赖与版本

保留现有定制播放核心，优先在独立适配分支验证 `media_kit_hdr`。输出插件承担画面显示，应用继续管理取流、字幕、状态、诊断和回退。专项方案已记录的部署目标作为本设计的接入基线，仓库当前配置仍未变动。

| 项目 | 差异和接入动作 | 验证要求 |
|---|---|---|
| Dart 接口 | [项目配置](../pubspec.yaml#L193)使用定制 `media_kit 1.1.11` 和 `media_kit_video 1.2.5`。[插件 0.1.0](https://github.com/getmydia/media_kit_hdr/blob/c85adf46bf6e7934f369a88a043ef3d50f6e2809/packages/media_kit_hdr/pubspec.yaml#L21)依赖 `media_kit ^1.2.6` | [插件控制器](https://github.com/getmydia/media_kit_hdr/blob/c85adf46bf6e7934f369a88a043ef3d50f6e2809/packages/media_kit_hdr/lib/src/controller.dart#L208)按异步句柄处理。适配现有同步 `int handle`、取消、销毁和 `videoParams` 事件。只改版本约束无法验证兼容 |
| 原生库 | 拆分聚合包 `media_kit_libs_video`，同步审查旧覆盖项。接入平台改用对应 HDR 库，其他平台和事件循环保持显式依赖 | 每个平台仅打包一份 libmpv。核查 DLL、Framework、架构、符号、签名和校验值，确认纹理回退使用同一份库 |
| Apple 构建 | 当前 `media_kit_video` 和 `media_kit_native_event_loop` 的库查找脚本都按旧包名识别。移植新包名与框架搜索路径支持 | 两者都必须编入真实实现。验证播放事件、普通纹理、纯音频和动态照片，防止只构建出占位插件 |
| 系统要求 | 项目目前 [iOS 14](../ios/Podfile) 和 [macOS 10.14](../macos/Podfile)，macOS 工程中另有 11.0。插件接入目标为 iOS/iPadOS 15+、macOS 12+、Windows 10+。Android 维持 [现有 minSdk](../android/app/build.gradle.kts) | Apple 的 Podfile、各 Xcode 构建配置和归档产物一致。**iOS 15 可安装，插件 EDR 需 iOS 16+**。AVPlayer 的能力独立判断 |
| 集成顺序 | 先做 Windows 独立原型。注册跨平台插件时同步检查 Apple 端依赖，即使该端的功能开关仍关闭 | 验证干净构建和锁文件可复现。若适配失败，优先移植必要输出实现，再评估升级定制播放器的成本 |

库说明分别见 [Windows](https://pub.dev/packages/media_kit_hdr_libs_windows)、[macOS](https://pub.dev/packages/media_kit_hdr_libs_macos)、[iOS](https://pub.dev/packages/media_kit_hdr_libs_ios) 与 [上游适配说明](https://github.com/getmydia/media_kit_hdr/blob/c85adf46bf6e7934f369a88a043ef3d50f6e2809/README.md)。实现时固定实际使用的插件提交、补丁和原生二进制哈希。记录发布许可材料，特别核查 Windows 包说明中的 GPLv3 组件。

### Windows

**主路径** · 复用 mpv 的 HTTP、音视频分轨 EDL 和播放控制，使用插件的宿主窗口让 mpv 自己创建 D3D11 输出。现有 [mpv 43b14a4 的嵌入渲染接口](https://github.com/mpv-player/mpv/blob/43b14a4c9fba1d4149460464a5bc8ab01de5dff7/include/mpv/render.h#L468)仅列 OpenGL 和软件接口。通过窗口句柄运行 `gpu-next` 与把视频画进应用提供的 D3D11 目标是两种不同的接入方式。

1. **独立验证。** 对实际打包的 DLL 检查 `gpu-next`、D3D11、硬件解码及 libplacebo 能力。固定 HDR10、HLG 和 P5 样片，记录实际输出、用到的解码器与失败日志。同名独立 mpv 播放器成功只能作为参考。
2. **协商显示。** 查询窗口所在显示器的高级颜色状态、可用色彩空间与亮度信息。PQ 路径检查 10 位交换链和 `RGB_FULL_G2084_NONE_P2020`，scRGB 路径检查 FP16 线性扩展值和系统合成。mpv 管理交换链时由 mpv 设置，应用读取日志和平台证据，避免重复转换。
3. **解决内嵌黑屏。** [视频页](../lib/pages/video/view.dart#L1457)有不透明黑底，插件将视频置于 Flutter 窗口后方。只让有效视频区域及必要祖先透出底层，其他 UI 正常绘制。监听布局、可见区域、裁切和 DPI，保证窗口实际视频矩形与 Flutter 对齐。离开页面、弹出遮挡窗口和回退时恢复遮罩。
4. **保留交互。** 检查 [窗口消息转发](../windows/runner/flutter_window.cpp#L55)和其他窗口插件的消息消费顺序。焦点、输入法、键盘音量快捷键、滚轮、菜单和弹幕点击继续由 Flutter 处理。测试全屏、置顶、最小化、贴靠、跨屏和睡眠恢复。
5. **决策条件。** 只有窗口合成无法稳定满足内嵌、裁剪或遮挡要求时，再验证支持 D3D11 Render API 的新构建与自管合成。未验证的桌面 DV 系统模式不显示为原生 DV。首轮重点验收 P5 映射与 P8 兼容层。

依据见 [Windows 插件设计](https://github.com/getmydia/media_kit_hdr/blob/c85adf46bf6e7934f369a88a043ef3d50f6e2809/packages/media_kit_hdr/doc/windows.md) 和 [Microsoft Advanced Color](https://learn.microsoft.com/en-us/windows/win32/direct3darticles/high-dynamic-range)。

### Android

**验证顺序** · 先试现有 mpv 直连真正的 SurfaceView，降低重写分轨和状态机的成本。对原生 DV 支持不足或稳定性不达标的设备和格式，使用 Media3。选择结果按能力记录，允许同一设备的 HDR10 与 DV 使用不同后端。

1. **能力采集。** API 34 及以上使用当前 `Display.Mode` 的 HDR 类型，较旧的支持版本使用 `Display.HdrCapabilities`。结合 `MediaCodecList`、当前分辨率和帧率查询 MIME、Profile、Level。外接屏和显示模式改变后重查。
2. **视图生命周期。** 通过 Flutter PlatformView 的 Hybrid Composition 挂载 SurfaceView。等待 Surface 有效后绑定，销毁前解绑。验证 Surface 重建、旋转、分屏、画中画、锁屏恢复、触摸和弹幕遮挡。
3. **mpv 直出。** 检查每个发布 ABI 是否编入 `mediacodec_embed`。支持时用 `hwdec=mediacodec` 直送 Surface。检查实际选用的解码器、Surface 的 dataspace 与系统合成结果。该模式限制 mpv 内部字幕渲染、OSD 和视频滤镜，不能由此推断已实现 RPU 映射。
4. **Media3。** 有合法 MPD 时使用 DASH 媒体源。独立可读的 fMP4 音视频轨道先验证时间轴、分段数和可寻址性，适配后再用 `MergingMediaSource`。若条件不满足，构造正确的清单或回退。保留必要请求头、Range、起始偏移和备用地址，验证拖动与末尾同步。
5. **映射补充。** 直出无法处理 DV 时，评估独立的高精度 GPU 路径。验证 RPU 重塑、PQ/HLG、大范围颜色转换、EGL 配置和 Surface 色彩标记。没有证据时走兼容层或换流。仅参考 [PiliPlus-SDR2HDR](https://github.com/feice11/PiliPlus-SDR2HDR) 的 Surface 和 EGL 实现，普通 SDR 保持原样。

参考 [Android HDR 播放](https://developer.android.com/media/grow/hdr-playback)、[显示模式查询](https://developer.android.com/reference/android/view/Display.HdrCapabilities)、[Media3 格式支持](https://developer.android.com/media/media3/exoplayer/supported-formats)、[分轨合并接口](https://developer.android.com/reference/androidx/media3/exoplayer/source/MergingMediaSource) 和 [mpv 直出限制](https://mpv.io/manual/stable/#video-output-drivers-mediacodec-embed)。

### iOS、iPadOS 与 macOS

**Apple 两端共用媒体适配和播放策略。** 先用插件 EDR 路径复用 mpv 的分轨、HTTP 和同步能力，同时用真实分轨样本验证 AVPlayer 的输入适配。系统路径通过相应 Profile 验收后，运行时优先用它播放原生 DV。这样既能先交付 HDR，也能让 iPhone、iPad 和 Mac 共用处理原生 DV 的代码。

| 共用组件 | 实施内容 | 通过条件 |
|---|---|---|
| 显示能力 | 查询 `AVPlayer.eligibleForHDRPlayback`，监听资格变化，并单独评估屏幕 EDR 余量、媒体格式与输出层 | 能区分系统总体资格、当前屏幕和当前媒体的实际状态 |
| mpv EDR | 使用插件的原生视图，经 libplacebo、MoltenVK 和 Metal 图层提交高动态画面。检查 PQ、HLG、SDR 切换时的目标色彩空间、浮点或高精度输出及图层提交 | 从 HDR 切回普通视频时黑位、对比度与 UI 白色恢复。进程内标志与实际屏幕表现相符 |
| AVFoundation | 共享 Swift 播放会话、格式判断、AVPlayerItem 状态、时间观察、错误转换及音视频适配。由 UIKit 和 AppKit 分别挂载 AVPlayerLayer | 同一合规样片在支持的系统设备上保持 DV 信息，并能暂停、切轨、续播及回退 |
| 失败隔离 | 系统路径无法打开某个封装时，仅将该次的媒体组合移出候选。保留原始分轨给 mpv | 不因单条资源失败而全局禁用该机型的 HDR 或 DV |

#### 从 Bilibili 双轨进入 AVPlayer

1. **选择输入。** 已兼容的本地文件或网络资源先尝试直接打开。对双轨资源，从数据源读取原始视频与音频地址、分片索引、初始化段和时间信息。mpv 专用的 [EDL 串](../lib/plugin/pl_player/controller.dart#L931)只在 mpv 适配器内部生成。
2. **验证封装。** 检查 fMP4 初始化段、分片边界、可随机访问位置、音视频起始偏移、各自时间基和关键帧。若索引缺失或无法保证时间轴一致，停止该路径，避免仅修改文件扩展名或 MIME。
3. **组织可播放资源。** 优先只重组清单和字节范围。按真实分片构造 HLS 主列表、视频及音频子列表，描述初始化段、时长、音频组和 Range。按实际编码声明 `CODECS`、`SUPPLEMENTAL-CODECS` 与 `VIDEO-RANGE`，保留 DV 配置和逐帧元数据。验证无需重编码的前提，不默认把所有 DASH 片段视为合规 HLS。
4. **管理资源请求。** 复用应用授权范围内的请求头与地址刷新，按目标主机限制请求头转发。若需要本地适配服务，仅允许本机当前会话访问已登记的媒体，不接收任意远程地址。处理取消、重复 Range、超时、切换 CDN 和退出清理。离线播放不访问外网。
5. **确认播放正确。** 对比相同内容的原始分轨和适配结果，覆盖首帧、中途拖动、末尾、长时间播放、语言切换和签名失效。若 DV 元数据丢失或音画无法对齐，回退并记录原因，不允许继续显示原生 DV 标签。

#### 设备差异

| 设备 | 专项处理 | 必测场景 |
|---|---|---|
| iPhone | AVPlayer 路径优先使用系统播放器图层的画中画。当前 [PiP 插件](../ios/Runner/PipPlugin.swift#L320)读取纹理并复制为 32BGRA，不能直接沿用到无纹理的 HDR 图层 | 旋转、锁屏、来电中断、画中画往返、前后台、亮度与音量手势 |
| iPad | 共用 iOS 实现，跟随窗口与外接显示器更新输出能力和内容矩形 | 分屏、窗口缩放、外接屏热插拔、画中画、键盘和触控切换 |
| Mac | 在 NSView 中挂载原生宿主，观察窗口所在屏幕的当前及潜在 EDR 余量。输入与焦点继续归 Flutter | 内屏和外屏互移、休眠、全屏、多显示器缩放、字幕拖动、控件命中区域 |

**画中画兼容规则。** mpv 的无纹理 HDR 输出若暂未支持独立画中画，进入时先保存播放状态，切至已验证的兼容输出，再进入画中画。退出时重新评估当前屏幕。若没有能正确显示该片源的兼容路径，说明原因并保持主画面正常播放，不能读取过期纹理。iOS 15 单独验证系统路径和 SDR 回退，不调用插件的 EDR 输出。

依据见 [Apple Dolby Vision 播放说明](https://developer.apple.com/av-foundation/Incorporating-HDR-video-with-Dolby-Vision-into-your-apps.pdf)、[HDR 播放资格](https://developer.apple.com/documentation/avfoundation/avplayer/eligibleforhdrplayback)、[Metal 与 EDR](https://developer.apple.com/documentation/metal/displaying-hdr-content-in-a-metal-layer) 和 [插件 Apple 平台实现说明](https://github.com/getmydia/media_kit_hdr/blob/c85adf46bf6e7934f369a88a043ef3d50f6e2809/packages/media_kit_hdr/doc/darwin.md)。

## 交互与诊断

### 设置与播放状态

建议在“音视频设置”增加“视频动态范围”。稳定版默认自动。开发阶段仅对已验证的平台和组合启用新输出，未通过的组合保留兼容路径。

| 设置 | 行为 |
|---|---|
| 自动 | 尊重手动和网络偏好，优先选择可正确播放的源。选到 DV 时走完整回退序列 |
| 优先 HDR | 同等限制下优先独立 HDR10 或 HLG 流。当只有 DV 流可用时按实际可用能力选择 |
| 优先杜比视界 | 在授权和画质限制内优先原生 DV、已验证的 DV 映射。缺少可用组合时显示原因 |
| 强制 SDR | 屏蔽 HDR 输出候选，选取安全的 SDR 片源或已验证的 SDR 转换路径。允许用户随时切回自动 |

全局设置只持久化策略。会话内选择和实际播放结果独立保存。切换设备、显示器或片源后重新判定，避免把某次失败写成用户永久选择。自动降级只提示一次，详细原因可在播放器信息面板查看。

**诊断示例，数据仅用于说明显示方式**

| 字段 | 示例一 | 示例二 |
|---|---|---|
| 请求与实际轨道 | 请求 126，实际 126 | 请求 126，实际 125 |
| 输入 | HEVC · DV 8.1 · 10-bit | HEVC · HDR10 · PQ |
| 内核与输出 | mpv · D3D11VA · gpu-next | Media3 · MediaCodec · SurfaceView |
| 动态元数据 | 未应用，播放基础层 | 独立 HDR10 流，无 DV 处理 |
| 已确认输出 | HDR10 兼容层 | HDR10 |
| 回退原因 | 此组合未验证 RPU 映射 | 当前设备不支持该 DV Profile |

日志记录会话和尝试编号、耗时、实际解码器、显示模式、视频参数、输出证据、失败原因与最终候选。区分 `sourceUnavailable`、`profileUnsupported`、`surfaceRejected`、`outputTimeout`、`displayChanged` 和 `userForcedSdr`。复制诊断信息前移除完整 URL、查询参数、令牌、Cookie、用户标识和本地私有路径。没有可用数据的字段显示“未确认”。

### 现有功能如何保留

| 功能 | 处理与回归要求 |
|---|---|
| 字幕与弹幕 | [字幕控件](../lib/plugin/pl_player/view/view.dart#L1440)和[字幕轨道设置](../lib/pages/video/controller.dart#L1102)当前依赖 media_kit。由统一字幕事件或应用解析后的字幕配合媒体时钟驱动，保留语言、拖动、偏移、样式和显隐。弹幕沿用 Flutter 绘制，暂停、拖动和倍速后重同步 |
| 手势与画面 | 将适配比例、缩放、平移、裁剪、镜像和旋转同步给输出层。原生层无法实现某项功能时明确说明，避免控件变化而画面没变。验证亮度、音量、键盘、输入法和全屏返回 |
| 续播与切换 | 同一内容恢复位置、播放意图、倍速、音轨和字幕，保留跳过片段、后台通知与历史记录。新集读取自己的续播点。切换时不重复发送完成事件或触发自动下一集 |
| 音频 | 纯听模式不创建 HDR 视频图层。保留语言和音质选择。系统后端不支持 mpv 增益或归一化滤镜时限制到安全的可用范围并说明，不重复增益 |
| Anime4K 与截图 | 对未验证的 HDR 着色器暂时停用并保存原设置，回到 SDR 恢复。截图与 WebP 导出使用可正确转换颜色的取帧路径，普通图片按 SDR 输出。不可取帧时明确提示，避免黑图或偏色 |
| 直播 | 以实际流和解码参数识别 HDR，换线路后重建尺寸订阅，断流回到直播点。无时长、不可拖动和音频直播保持原有交互 |
| 下载与旧缓存 | 下载按用户选择记录**实际保存**的编码、档位和已知色彩信息。旧条目在本地探测，单文件与分轨均可读取。未保存的备用流不可作为离线候选 |
| 独立播放入口 | [音频页面](../lib/pages/audio/controller.dart)和[动态照片查看器](../lib/common/widgets/image_viewer/gallery_viewer.dart)仍可使用定制播放器。原生库替换后验证打开、关闭、重复进入与主播放器互不抢占 |

## 交付计划

**实施时依次完成基础验证和 Windows 首版。** 通用接口稳定后，Apple 与 Android 可独立推进。Apple 的原生 DV 输入验证从准备期开始，避免到发布前才发现分轨资源无法兼容。下表均为待办，不代表已完成。

| 阶段 | 前置条件 | 开发与交付物 | 结束条件 |
|---|---|---|---|
| P0 · 依赖和样片验证 | 当前版本可复现 | 固定依赖与参考样片，记录旧版性能。独立验证 Windows 原生输出、Apple 双轨输入、Android 直出可用性。建立设备与能力清单 | 明确每条可行路径的证据和未解决问题。P5 颜色重塑缺失时能正确跳过，不阻塞普通 HDR10 |
| P1 · 公共能力与 Windows 首版 | P0 的 Windows 输出实验通过 | 接入选流和会话、统一事件、图层挂载、诊断与强制 SDR。解决窗口遮挡。按需同步平台构建配置 | 同一安装包、同一份 libmpv 完成 SDR → HDR10 → SDR。A01、A02、A03、A06、A07、A09 相关用例通过 |
| P2 · Apple 输出 | P1 接口稳定，Apple 原生库和部署目标通过验证 | 共用 Swift 媒体适配和插件 EDR 输出，验证 AVPlayerLayer 原生 DV、分轨、画中画和外接屏 | 分别记录 iOS 15、16+、iPadOS、macOS 的可用组合。对未通过的 Profile 保留映射与回退 |
| P3 · Android 输出 | P1 接口稳定，有对应真机 | 交付 SurfaceView 与 MediaCodec 路径。根据直出结果补 Media3 和必要的 GPU 映射 | DV 机、仅 HDR 机、SDR 机均按能力选择。通过旋转、分屏、画中画和分轨拖动测试 |
| P4 · 完整性与发布 | P2、P3 已有设备记录 | 补齐 DV 映射、HLG、直播、离线、跨屏与故障恢复，执行全量验收并更新支持矩阵 | A01 至 A10 全部给出结果。未测或失败的组合不对外标为支持，保留明确的兼容路径 |

### 首个开发版本的任务边界

- [ ] 为已授权的点播资源收集脱敏轨道样本，保存 SDR、HDR10、HLG 和 DV 的参考输出。
- [ ] 完成未知编码、缺档、空列表和兼容层判断的自动化测试，再接通会话与视图挂载。
- [ ] 完成 Windows 原生窗口、真实颜色输出核验、透明裁剪和输入焦点回归。
- [ ] 验证强制 SDR、启动失败与跨屏回退，记录 P5 和 8.1 的实际结果。
- [ ] 对所有受依赖变化影响的平台做构建检查，附上版本、失败样本和回退记录。

## 验收与发布

### 样片、设备和证据

样片只使用有测试权限的资源。固定本地样片的哈希值及参考时间点。线上用例记录脱敏内容标识、实际下发档位和编码，不依赖过期直链复现。每份样片记录位深、色域、传递函数、范围、DV Profile 和兼容标识。将已知 P5 重塑结果及 P8 动态处理与基础层的对照画面纳入参考组。

| 场景 | 最少覆盖 | 验收证据 |
|---|---|---|
| 基础颜色 | SDR Rec.709、HEVC Main10 HDR10、HLG、可用的 AV1 HDR、HDR Vivid | 片源元数据、灰阶和高光测试图、解码信息、实际输出色彩空间 |
| DV | P5、8.1、8.4，至少一份无法处理的 Profile 或缺失元数据样本 | 有效的逐帧处理日志或受控对照。区分完整系统处理、动态映射、基础层和换流 |
| Windows | HDR 与 SDR 双屏、不同 DPI、HDR 开关、核显与独显环境 | DXGI 输出、交换链格式与颜色空间、系统显示状态、跨屏前后日志 |
| Android | 支持 DV、仅 HDR、仅 SDR 各一类，覆盖不同系统版本 | 实际 MediaCodec、轨道格式、Surface 及系统合成信息。可使用设备允许的 SurfaceFlinger 诊断交叉核实 |
| Apple | iOS/iPadOS 15 兼容设备与 16+ HDR 设备、支持 EDR 的 Mac 及外接 SDR 屏 | AVPlayer 资产格式、图层和显示状态、当前与潜在 EDR 余量、系统参考播放对照 |

**原生 HDR 的通过证据**需要同时覆盖片源、解码或颜色处理、应用输出和系统显示。硬解日志、图层挂载成功、屏幕 HDR 图标或截图只能作为辅助。若系统无法报告 DV 元数据是否被使用，记录“系统播放，DV 处理未确认”，不自动记为完整原生 DV。

### 可执行测试清单

| 编号 | 操作 | 通过条件 |
|---|---|---|
| A01 · 解析 | 向[现有选流测试](../test/utils/video_quality_select_test.dart)补入空 codec、未知编码、`dvhe`、相同 Profile 8 不同兼容标识和缺失字段 | 无异常。8.1 与 8.4 分别识别为 HDR10、HLG 兼容，未知状态不会自动升格 |
| A02 · 选流 | 模拟菜单有档但实际轨道缺失、补档成功或无结果、多编码同档、蜂窝网限制、手动切音轨 | 只返回存在且有权限的候选，同输入同结果。无空列表访问，保留音轨和流量偏好 |
| A03 · 首帧与 SDR 切换 | 冷启动无纹理视频页，播放 SDR → HDR10 → SDR，再强制 SDR。Windows 在内嵌和全屏各做一次 | 可先创建宿主，无等待死锁、黑底遮挡或残留透明区域。已确认 HDR 输出，切回 SDR 后黑位与界面白色正常 |
| A04 · DV 回退 | 分别播放 P5、8.1、8.4，依次模拟原生不可用、动态映射不可用、无备用 HDR 流 | 每次只进入有效候选。P5 无紫绿画面，8.4 不冒充 HDR10，所有回退原因可查 |
| A05 · 跨屏和模式 | Windows、Mac 跨 HDR 与 SDR 屏拖动，切换系统 HDR、拔插外屏、休眠再恢复 | 重新评估实际输出，画面位置准确，UI 亮度正常。未确认状态不显示上一个屏幕的标签 |
| A06 · 播放连续性 | 选择独立音轨和字幕，暂停后切画质，倍速拖动，再快速连续切集 10 次 | 最后一次选择生效。无双声、旧回调、重复心跳或错误串集。同一内容保留暂停与位置，切集采用新集位置 |
| A07 · 交互 | 验证弹幕、字幕拖动、播放比例、镜像、输入法、键盘与手势、全屏、旋转、画中画和后台音频 | 操作命中正确，字幕弹幕随媒体时钟，进出画中画不中断会话。受限功能有明确说明 |
| A08 · 业务入口 | 点播、番剧、课程、单文件与双轨缓存、旧缓存、直播换线路与断流、纯音频分别打开 | 分轨持续同步。离线不联网。直播恢复到直播点，纯音频不创建视频层。不可播放时可退出且无循环 |
| A09 · 故障注入 | 注入挂载拒绝、无首帧、解码失败、CDN 过期、打开中退出和快速返回 | 格式与网络分开恢复，失败重试有界。无遗留窗口、无无效句柄访问、无旧计时器重播。复制诊断无敏感地址 |
| A10 · 构建与性能 | 对同设备同片段比较旧版和候选版，重复进出播放器，导出截图或 WebP，并打开动态照片与音频页 | 每平台只有一份原生库。可用的导出画面正确，无持续资源增长，记录首帧、丢帧、CPU、GPU、内存和功耗 |

建议用固定本地样片排除网络波动，每个关键组合冷启动 10 次，记录中位数和最慢值。长播至少 30 分钟，在开头、中段、末尾检查音画与字幕同步。再进行 10 次进入与退出，核查活动播放器、音频会话和原生窗口是否恢复基线。这些是首轮建议的测试规模，正式性能阈值由 P0 基线确定。

### 交付记录与回滚

自动化检查覆盖解析、策略排序、重试上限、过期回调和状态恢复。构建检查对照 [Android](../.github/workflows/build.yml)、[Windows](../.github/workflows/win_x64.yml)、[iOS](../.github/workflows/ios.yml) 和 [macOS](../.github/workflows/mac.yml) 的现有流程。构建通过只能说明集成结果，原生 HDR 和 DV 仍需真实显示设备验收。

每个“设备 × 片源 × 后端”组合单独登记。以下为空白记录模板，执行验收时复制填写。

| 记录项 | 待填内容 |
|---|---|
| 环境 | 应用提交、插件提交与原生库哈希，设备型号、系统、显卡与驱动、显示器和系统 HDR 状态 |
| 输入 | 样片 ID 与校验值、网络或本地、视频编码、Profile、兼容标识、音轨、参考时间点 |
| 决策 | 用户策略、候选序列、实际内核与解码器、动态元数据是否应用、回退原因 |
| 输出 | 应用图层和色彩空间、系统显示证据、参考对照、首帧和长播数据 |
| 结果 | 测试编号、通过或失败或未验证、证据位置、限制和复测版本 |

**发布与恢复顺序**

1. 新路径按平台和能力分批启用。单独控制原生输出、系统 DV 和动态映射。对外只列出已验证的组合。
2. 某一格式异常时，先关闭对应候选，继续使用其他安全路径。用户可以强制 SDR，下一次打开时遵循该选择。
3. 若出现黑屏、严重偏色、退出崩溃、双声或回退循环，停止扩大范围，保留脱敏诊断并用同一样片复测上一可用版本。
4. 若新原生库无法加载、旧纹理实现被编成占位插件或安装包缺少框架，运行时开关无法修复。恢复上一套依赖、原生包、部署配置和锁文件，重新构建并验证普通视频、音频和动态照片。

**只有通过实测的组合才进入支持清单。** 每个平台都要记录 HDR10、HLG、DV 与 SDR 的结果。可原生播放 DV 的组合优先走系统路径，其余组合记录动态映射、兼容层、换流或不可播放的原因。保留原始版本与回归证据，避免用单个设备的结果代表整个平台。
