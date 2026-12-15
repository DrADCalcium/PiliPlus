# PiliPlus 原生 HDR 与杜比视界接入方案

**采用 `media_kit_hdr` 作为 Windows、macOS、iOS 和 iPadOS 的 HDR 视频输出插件，保留 PiliPlus 定制的 mpv 播放核心。** Android 单独接入原生 SurfaceView。优先让系统处理支持的 Dolby Vision（DV）格式，无法原生播放时尽量保留动态元数据并映射到 HDR。

| 项目 | 决定 |
|---|---|
| 文档状态 | 2026-12-13 技术方案，尚未接入、构建或真机验收 |
| 项目基线 | [PiliPlus 5501a60e1](https://github.com/DrADCalcium/PiliPlus/tree/5501a60e1fc4a92d4fc3affb3369d2d3185976be) · Flutter 3.47.9 |
| 系统版本 | 已接受提高最低系统版本。按插件要求将 iOS/iPadOS 定为 15.0、macOS 定为 12.0。Windows 插件路径面向 Windows 10 及以上，Android 沿用项目现有最低版本 |
| 首个可交付版本 | Windows 点播能显示真实 HDR10、正常叠加弹幕字幕，并能在关闭系统 HDR 后恢复 SDR |
| 范围边界 | 覆盖普通视频、番剧、下载播放和直播。其余平台维持现状。投屏设备自行解码，杜比全景声、SDR 增亮和 HDR Vivid 动态元数据另行评估 |

## 1. 路线与取舍

保留此前方案中的设备能力检测、候选播放顺序、失败恢复和真机验收。调整 Apple 端的实施顺序，先用插件复用 mpv 已有的 HTTP、分轨、缓存和音画同步，再为适合系统原生 DV 播放的媒体接入 AVFoundation。这样，首次交付 HDR 不必等待 Bilibili 双轨资源到 HLS 的适配工作完成。

| 平台 | HDR 首选输出 | 原生 DV 与降级 |
|---|---|---|
| Windows | 插件创建原生窗口，mpv `gpu-next` 通过 D3D11 输出 HDR10 或 FP16 scRGB | 首期验证 DV 动态元数据映射。只有未来系统播放路径获得独立验证后才标记原生 DV |
| macOS 12+ | 插件通过 libplacebo、MoltenVK 和 Metal 图层输出 EDR | 支持的媒体优先使用经验证的 AVPlayerLayer。其余由 mpv 映射或播放兼容层 |
| iOS/iPadOS 16+ | 插件的原生视图和 EDR 图层 | 与 macOS 共用 AVFoundation 媒体适配层，另接系统画中画 |
| iOS/iPadOS 15.x | 可安装应用，插件的 EDR 输出不可用 | 系统播放器若已接入且通过验证，可单独使用。否则保持 SDR 播放 |
| Android 手机和平板 | 先验证 mpv 直连 MediaCodec 与 SurfaceView，必要时采用 Media3 | 设备支持对应 DV Profile、封装和解码器时使用系统路径。无法直出时按第 4 节回退 |

**插件负责显示视频。** PiliPlus 仍负责选流、字幕弹幕、播放器控制、失败处理和输出状态。插件报告能创建图层、播放启动成功、显示器支持 HDR，三者都不能单独证明当前视频已输出 HDR。原生 DV 也不能由插件名称或画质编号推断。

依据见 [插件支持表与生命周期](https://pub.dev/packages/media_kit_hdr)、[Apple 原生输出说明](https://github.com/getmydia/media_kit_hdr/blob/main/packages/media_kit_hdr/doc/darwin.md) 和 [Windows 原生输出说明](https://github.com/getmydia/media_kit_hdr/blob/main/packages/media_kit_hdr/doc/windows.md)。

## 2. 解决三个接入问题

### 2.1 保留定制播放器，适配插件 API

[项目依赖声明](https://github.com/DrADCalcium/PiliPlus/blob/5501a60e1fc4a92d4fc3affb3369d2d3185976be/pubspec.yaml#L193) 和 [锁文件](https://github.com/DrADCalcium/PiliPlus/blob/5501a60e1fc4a92d4fc3affb3369d2d3185976be/pubspec.lock#L1169) 对应两套定制源码。将下表作为适配起点，首次集成时记录实际使用的 Git 提交、原生库来源和校验值。

| 组件 | 已核实的差异 | 处理方式 |
|---|---|---|
| `media_kit` 1.1.11 · `73771ec3` | 定制版的 `Player` 是 `NativePlayer` 的别名，`handle` 同步返回 `int` | 保留 `Player.create()`、请求头、事件与音频逻辑。仅在插件边界把句柄归一化为异步返回，保留取消和释放检查 |
| `media_kit_hdr` 0.1.0 | [依赖声明](https://github.com/getmydia/media_kit_hdr/blob/main/packages/media_kit_hdr/pubspec.yaml#L21) 要求 `media_kit ^1.2.6`。[控制器](https://github.com/getmydia/media_kit_hdr/blob/main/packages/media_kit_hdr/lib/src/controller.dart#L208) 将句柄传给接收 `Future<T>` 的函数 | 维护小范围适配分支。核对 `stream.videoParams`、`state.videoParams`、`gamma` 和播放器销毁时序。修改版本约束后仍需编译和运行验证 |
| `media_kit_video` 1.2.5 · `85f0a69e` | 上游示例使用修改过的 2.0.1。当前版本的 Apple 构建脚本按旧包名查找原生库 | 移植[原生库识别补丁](https://github.com/getmydia/media_kit_hdr/blob/main/forks/media_kit_video/PATCHES.md#L127)。保留定制字幕、纹理接口，验证回退路径确实编入完整插件 |
| `media_kit_native_event_loop` 1.0.9 | 当前 Apple 端的 `media_kit_utils.rb` 也按旧包名查找库，Podspec 依赖查找结果 | 同步适配库名和框架路径。验证进度、暂停、结束及错误事件，避免只检查首帧 |

优先保留现有 Dart 接口。若小范围适配后仍出现不可兼容的原生接口或生命周期差异，再评估把项目定制改动移植到新版 media_kit。禁止通过强制版本覆盖掩盖编译或运行问题。

### 2.2 每个平台只打包一份 libmpv

当前 `media_kit_libs_video 1.0.5` 会引入多个平台的原生库和事件循环。接入时拆开聚合依赖，同时清理对应的 `dependency_overrides`。逐平台替换，尚未接入的平台显式保留原有依赖，事件循环也要显式保留。检查最终依赖树和安装包，防止间接依赖重新带回旧库。

| 目标 | 使用的原生库 | 必查项 |
|---|---|---|
| Windows | [media_kit_hdr_libs_windows](https://pub.dev/packages/media_kit_hdr_libs_windows) | 只打包一份 `libmpv-2.dll`，核对导入库、ANGLE、事件循环及 `gpu-next` 可用性 |
| macOS | [media_kit_hdr_libs_macos](https://pub.dev/packages/media_kit_hdr_libs_macos) | 只链接一份 `Mpv.framework`，确认宿主视图嵌入及 EDR 工作 |
| iOS/iPadOS | [media_kit_hdr_libs_ios](https://pub.dev/packages/media_kit_hdr_libs_ios) | 核查真机与模拟器架构、签名、VideoToolbox 及 EDR 运行时判断 |
| Android | 现有定制 `media_kit_libs_android_video` | 保持现有 ABI 和原生库，检查所带 mpv 是否编入 `mediacodec_embed` |

**运行时回退使用同一份 libmpv。** HDR 失败后切回原有纹理输出。若新原生库本身无法加载，应用内的 SDR 开关也无法修复，应恢复对应平台的依赖和锁文件并重新构建。发布前按实际二进制核查许可证与分发材料，Windows 插件包说明其预编译 DLL 使用 GPLv3。

### 2.3 统一最低系统版本

| 平台 | 当前工程声明 | 接入动作 |
|---|---|---|
| iOS/iPadOS | Podfile、Runner 的部署目标为 14.0 | 同步设为 15.0，检查 Debug、Profile、Release、Pods 和归档结果。插件 EDR 在 16.0 及以上才尝试启用 |
| macOS | Podfile 为 10.14，Xcode 项目同时出现 10.14 和 11.0 | 统一为 12.0，检查各配置及打包后应用声明的最低版本 |
| Windows | 插件要求 Windows 10+ | 保留现有 x64 构建，验证目标系统、驱动和实际显示输出。系统版本只负责准入 |
| Android | `minSdk = flutter.minSdkVersion` | 此插件不提供 Android 输出，无需为它提高 Android 最低版本 |

[插件 Podspec](https://github.com/getmydia/media_kit_hdr/blob/main/packages/media_kit_hdr/darwin/media_kit_hdr.podspec#L23) 同时声明了两个 Apple 平台的部署要求。即使先交付 Windows，主工程一旦注册跨平台插件，也应在同一批依赖变动中验证 Apple 构建。Windows 独立原型可先于主工程接入。

## 3. 播放器接入方式

### 3.1 分开管理播放会话和输出图层

`PlPlayerController` 继续管理播放、进度、音量、倍速、历史记录、弹幕时钟和后台通知。新增的策略层按“媒体轨道、播放内核、输出方式、回退原因”返回有序候选。一次播放中只有一个音频时钟，一个 mpv 实例同时只绑定一个视频输出。

```text
Bilibili 视频轨道、音频轨道、备用地址、请求头 或 本地媒体
                         ↓
      片源信息 + 当前屏幕 + 解码能力 + 用户偏好
                         ↓
                  有序播放候选
                         ↓
       ┌─────────────────┴──────────────────┐
       │                                    │
  定制 media_kit / mpv                系统原生播放器
       │                                    │
  ┌────┴──────────┬────────────┐      ┌──────┴──────┐
原有纹理       HdrVideo    Android 直出  Media3    AVPlayerLayer
  └───────────────┴────────────┴──────┴─────────────┘
                         ↓
            统一播放事件、字幕、弹幕与诊断
```

建议在 `lib/plugin/pl_player/` 下新增 `hdr/` 管理流信息、设备能力、候选策略与诊断，新增 `output/` 管理普通纹理、插件和原生视图的挂载。系统播放器需要单独的播放适配器。Windows 与 Apple 使用 mpv 时共享现有 EDL 音视频组合逻辑。

### 3.2 先消除两个首帧阻塞点

**播放器页面可能根本不创建原生视图。** [视频页入口](https://github.com/DrADCalcium/PiliPlus/blob/5501a60e1fc4a92d4fc3affb3369d2d3185976be/lib/pages/video/view.dart#L1217) 在 `videoState` 未就绪或 `videoController` 为空时隐藏播放器。Apple 插件的 `attach()` 又需要先等视图创建。若继续等播放器加载成功后才构建视图，两边会互相等待。把“可以挂载视频区域”和“首帧已经显示”拆成两个状态，独立显示加载提示。

**Windows 视频会被黑底挡住。** [页面视频区域](https://github.com/DrADCalcium/PiliPlus/blob/5501a60e1fc4a92d4fc3affb3369d2d3185976be/lib/pages/video/view.dart#L1452) 有整块不透明黑色背景。插件把视频窗口放在 Flutter 窗口后方。HDR 启用时需要使视频矩形和相关祖先图层透明，其他区域保持原色。对窗口内嵌播放，还要验证宿主窗口的位置、大小与裁剪是否确实匹配视频矩形。若插件只跟随整个主窗口，在适配分支中同步布局矩形和 DPI。

### 3.3 挂载、切流和退出顺序

| 步骤 | 正常路径 | 异常处理 |
|---|---|---|
| 1. 选流 | 记录播放会话编号，收集候选轨道和显示能力。先用 `hdrSurfaceEligibility()` 检查插件可用性 | 未通过时跳过该输出。Windows 插件的可用性检查不能充当屏幕 HDR 检测 |
| 2. 建立视图 | 创建播放器并保留网络头、事件订阅。HDR 分支创建 `HdrVideoController`，先构建 `HdrVideo`，再等待 `attach()` | 只有 `attached` 可以继续。失败也要执行 `detach()`，恢复不透明背景 |
| 3. 打开媒体 | 挂载后调用 `player.open`。轨道信息就绪后调用 `awaitVideoOutput()` | 失败或超时则清理后推进下一候选。返回 `started` 仅说明输出已启动 |
| 4. 确认输出 | 结合实际解码器、输出色彩空间和当前显示状态更新界面。监听 `controller.display`、显示器切换及系统 HDR 变化 | 先重评当前输出，再决定是否切换图层、重开媒体或换流。失去高动态输出能力时保持正常 SDR |
| 5. 切换或退出 | 保存进度、暂停状态、音轨、字幕、倍速及音量。取消旧订阅，先 `detach()`，再释放图层和待销毁的播放器 | 忽略过期会话回调。若旧输出无法可靠解绑，安全销毁旧实例后重建，避免双声和旧句柄继续访问 |

当前 [播放器初始化](https://github.com/DrADCalcium/PiliPlus/blob/5501a60e1fc4a92d4fc3affb3369d2d3185976be/lib/plugin/pl_player/controller.dart#L843) 无条件创建纹理控制器。改为按输出方式延迟创建。切换时优先保留同一播放实例，前提是验证现有插件能释放并重新绑定输出。首版可以通过受控重建保证正确性。点播恢复原播放位置，直播重新连接直播点，纯音频跳过视频图层。

### 3.4 保留原有体验

| 功能 | 工程处理 |
|---|---|
| 字幕与弹幕 | [字幕控件](https://github.com/DrADCalcium/PiliPlus/blob/5501a60e1fc4a92d4fc3affb3369d2d3185976be/lib/plugin/pl_player/view/view.dart#L1440) 目前需要纹理控制器。改由统一字幕流提供数据，沿用拖动、样式和 Flutter 弹幕。所有后端都要提供时间事件 |
| 画中画 | [iOS 当前实现](https://github.com/DrADCalcium/PiliPlus/blob/5501a60e1fc4a92d4fc3affb3369d2d3185976be/ios/Runner/PipPlugin.swift#L320) 读取纹理并复制成 32BGRA。AVPlayer 走系统画中画。mpv HDR 路径若未接通独立画中画，进入时转入已验证的 SDR 播放并在退出时恢复，禁止继续读取无效纹理 |
| 缩放、裁剪和全屏 | 将 Flutter 的适配模式、旋转、镜像、缩放和视频矩形同步到原生层。验证小窗、旋转及跨屏，避免只移动上层控件 |
| Anime4K、截图与录制 | HDR 默认暂停未经验证的着色器，恢复 SDR 时还原原偏好。截图优先使用支持色彩转换的播放器取帧，普通图片按 SDR 导出。原生图层可能不出现在 Flutter 截图中 |
| 选流和下载 | [播放源模型](https://github.com/DrADCalcium/PiliPlus/blob/5501a60e1fc4a92d4fc3affb3369d2d3185976be/lib/plugin/pl_player/models/data_source.dart#L4) 扩展为可携带候选轨道、格式和请求参数。旧缓存缺元数据时探测文件，直播在实际格式变化后重评。下载选择和播放设备能力分开管理 |

## 4. Dolby Vision 识别与回退

### 4.1 先识别实际轨道

保留当前点播多画质请求以及用户的清晰度、网络和编码偏好。`125`、`126`、`129` 分别代表 HDR 真彩、杜比视界和 HDR Vivid 画质入口。以服务端实际返回且有权限播放的轨道建立候选，直播的“杜比”标签同样仅作提示。

1. 安全解析 `dvh1`、`dvhe`、`hvc1`、`hev1`、`av01` 等标识。遇到未知或缺省值时继续探测，修复[未知编码直接抛错](https://github.com/DrADCalcium/PiliPlus/blob/5501a60e1fc4a92d4fc3affb3369d2d3185976be/lib/models/common/video/video_decode_type.dart#L15)和[空候选取首项](https://github.com/DrADCalcium/PiliPlus/blob/5501a60e1fc4a92d4fc3affb3369d2d3185976be/lib/utils/video_utils.dart#L184)的问题。
2. 必要时读取初始化段和解码器报告，记录位深、色域、PQ/HLG、矩阵、DV Profile、Level、基础层兼容标识和逐帧 RPU 元数据。仅凭 `dvh1.08.xx` 不能区分 8.1 与 8.4，最后一段表示 Level。
3. 仅对拟播放的轨道进行必要探测。候选缺失时复用现有补档接口，保留备用 CDN、独立音轨、分片索引和请求头。离线播放只使用已下载资源。

### 4.2 按目标选择候选

用户选择杜比视界、设备能够输出 HDR 时，按下列顺序尝试。跳过无能力或未验证的组合。每次打开媒体记录已失败的“轨道、后端、输出模式”组合，避免在相同条件下循环重试。

| 优先级 | 采用条件 | 展示给用户的结果 |
|---|---|---|
| 1 | 系统播放器、设备、封装及当前 Profile 的原生 DV 路线已经验证 | 杜比视界 · 原生 |
| 2 | 能解析并应用 RPU，重塑颜色，且当前输出链路确认 HDR 有效 | 杜比视界 → HDR10、scRGB 或 EDR |
| 3 | 片源确有兼容基础层，且显示路径支持对应格式 | HDR10 兼容层或 HLG 兼容层 |
| 4 | 同一内容另有可用 HDR10/HLG 轨道 | 已切换 HDR 片源，注明原因 |
| 5 | 仅支持 SDR、用户强制 SDR 或前述路径均不可用 | 经过验证的 SDR 色调映射，或切换 SDR 片源 |

对于 SDR 屏幕或强制 SDR，直接选择可正确转换为 SDR 的轨道或独立 SDR 流。遇到只能提供不兼容 DV 的离线文件时，显示具体原因并允许退出。不能将未经处理的 Profile 5 视频送到普通 HEVC 显示路径。

| 输入类型 | 回退约束 |
|---|---|
| Profile 5 | 没有 HDR10 兼容基础层。必须验证动态元数据应用与颜色重塑，能力不足时换流 |
| Profile 8.1 | 动态映射失败时，确认兼容标识后可用 HDR10 基础层 |
| Profile 8.4 | 确认兼容标识后可用 HLG 基础层。只有 PQ 输出时须先正确执行 HLG 到 PQ 的转换 |
| Profile 7 | 只对实际验证的基础层作能力声明，增强层未处理时不显示完整 DV |
| HDR Vivid | 独立判断基础层和动态元数据。基础层可用时明确标出实际输出，否则换流 |

格式依据见 [Dolby Profile 兼容性说明](https://professionalsupport.dolby.com/s/article/Dolby-Vision-Encoding-of-mezzanine-assets)、[Apple HLS 编码与补充标识规范](https://developer.apple.com/streaming/hls-authoring-specification-for-apple-devices.html) 与 [mpv 色彩空间和元数据选项](https://mpv.io/manual/stable/#options-target-colorspace-hint-mode)。目前未取得 PiliPlus 实际下发的视频样本，各 Profile 的可用性均待实测。

## 5. 平台实施与验证重点

### Windows

第一轮使用插件自带的宿主窗口和 D3D11 方案。当前定制包对应的 [mpv 43b14a4 渲染接口](https://github.com/mpv-player/mpv/blob/43b14a4c9fba1d4149460464a5bc8ab01de5dff7/include/mpv/render.h#L468) 仅列出 OpenGL 和软件渲染。插件通过窗口句柄驱动 mpv 自有视频输出，从而避开 Flutter 纹理的 BGRA8888 限制。

- 验证 `gpu-next`、实际硬解方式和交换链。HDR10 检查 10 位输出与 BT.2020/PQ 色彩空间，scRGB 检查 FP16 线性输出和系统高级颜色状态。参见 [Microsoft Advanced Color](https://learn.microsoft.com/en-us/windows/win32/direct3darticles/high-dynamic-range)。
- 检查 [Runner 窗口消息转发](https://github.com/DrADCalcium/PiliPlus/blob/5501a60e1fc4a92d4fc3affb3369d2d3185976be/windows/runner/flutter_window.cpp#L55)。验证拖动、置顶、缩放、最小化、双屏不同 DPI 和窗口关闭。弹幕、菜单、键盘与鼠标输入仍归 Flutter。
- 在 HDR 播放中关闭系统 HDR、跨到 SDR 屏或模拟挂载失败，验证视频与 UI 亮度恢复正常，退出后无残留窗口。仅在确认插件宿主窗口无法满足内嵌合成时，再比较自建 D3D11 输出层的成本。

### macOS、iOS 和 iPadOS

使用同一套 Swift 桥接与 Dart 播放策略。macOS 关注窗口迁移和 EDR 余量，iOS/iPadOS 关注旋转、前后台、画中画及能耗。保留插件对 PQ/HLG 与 SDR 切换的处理，检查切回普通视频后黑位和 UI 白色是否恢复。

原生 DV 增强使用 `AVPlayer + AVPlayerLayer`。项目当前用 [mpv EDL](https://github.com/DrADCalcium/PiliPlus/blob/5501a60e1fc4a92d4fc3affb3369d2d3185976be/lib/plugin/pl_player/controller.dart#L931) 组合分离的音视频地址。AVPlayer 优先打开兼容的媒体资源。对独立音视频，验证能否利用初始化段、分片索引和时间轴构造合规 HLS/fMP4，保持原编码与 DV 信令，处理 Range、请求头、地址刷新与拖动。封装不兼容时回到已验证的 mpv 路径。参考 [Apple Dolby Vision 播放说明](https://developer.apple.com/av-foundation/Incorporating-HDR-video-with-Dolby-Vision-into-your-apps.pdf)。

### Android

`media_kit_hdr` 0.1.0 未提供 Android 后端。复用通用选流、能力判断和诊断接口，原生显示按以下顺序验证。

1. 在 Flutter Hybrid Composition 中挂载真正的 SurfaceView。按当前显示模式检测 HDR 类型，结合 MediaCodec 支持的 MIME、Profile 和 Level 判断候选。
2. 检查现有 Android 库是否提供 `vo=mediacodec_embed`。若可用，使用 `hwdec=mediacodec` 将视频直送原生 Surface，验证硬解、HDR、系统 DV、字幕和旋转。此输出限制 mpv 内部滤镜及字幕渲染。
3. 若原生 DV 或播放稳定性不达标，接入 Media3。合法 MPD 使用 DASH 媒体源，独立可播放的 fMP4 音视频可尝试 `MergingMediaSource`，重点验证时间轴、拖动、重试和鉴权。
4. 无原生 DV 能力时，仅在确认 GPU 路径正确处理 RPU 后启用 DV 映射。直连 MediaCodec 本身不承担自定义映射。可参考 [PiliPlus-SDR2HDR](https://github.com/feice11/PiliPlus-SDR2HDR) 的 Surface/EGL 实现，普通 SDR 保持原样。

参见 [Android HDR 播放文档](https://developer.android.com/media/grow/hdr-playback)、[Media3 支持格式](https://developer.android.com/media/media3/exoplayer/supported-formats) 和 [mpv Android 直出限制](https://mpv.io/manual/stable/#video-output-drivers-mediacodec-embed)。

## 6. 设置、诊断和验收

在现有音视频设置中增加“自动（默认）”“优先 HDR”“优先杜比视界”“强制 SDR”。用户的分辨率、流量、硬解和音轨偏好仍然有效。若后端不能满足某项偏好，明确说明正在使用的模式。保留一键切回原有 SDR 输出的开关。

扩展[播放器详细信息](https://github.com/DrADCalcium/PiliPlus/blob/5501a60e1fc4a92d4fc3affb3369d2d3185976be/lib/pages/video/widgets/header_control.dart#L775)，分开显示片源、播放器、动态元数据处理结果、实际输出和回退原因。无法核实的字段显示“未确认”。诊断记录只保留必要的技术信息，移除完整媒体地址、签名参数、Cookie 和会话凭据。

**界面示例**

片源 DV 8.1 · 解码 D3D11VA · 动态元数据未应用 · 输出 HDR10 兼容层 · 原因为当前后端未验证该 Profile 的映射。此时画质菜单仍可显示原始 126 档，播放状态只显示实际确认的输出。

| 测试组 | 最少覆盖场景 | 通过条件 |
|---|---|---|
| 流识别与策略单测 | SDR Rec.709、HDR10、HLG、DV 5/8.1/8.4、HDR Vivid、未知编码、空轨道、缺档、离线单流 | 扩展[现有选流测试](https://github.com/DrADCalcium/PiliPlus/blob/5501a60e1fc4a92d4fc3affb3369d2d3185976be/test/utils/video_quality_select_test.dart)。候选顺序确定、无异常或循环，8.4 不误判为 HDR10 |
| 输出与颜色 | 同一片段的 SDR/HDR 参考版本、亮度与灰阶测试图、已知含 RPU 的样片 | 联合核实片源、解码、原生输出与显示状态。核对暗部、高光、肤色和字幕亮度。仅凭截图、亮屏或硬解标记不通过 |
| DV 专项 | 有已知参考输出的 P5，以及 P8.1/P8.4 动态处理与兼容层对照 | P5 无紫绿偏色。要宣称动态映射，需提供元数据确实被应用的日志或受控参考对照。只能确认基础层时明确降级 |
| 功能回归 | 点播、番剧、直播、旧缓存、分离音轨、字幕、弹幕、倍速、旋转、画中画、全屏和后台 | 音画与字幕同步，原有操作可用，切换保持状态。记录首帧耗时、丢帧、内存和功耗，与同设备旧版对比 |
| 故障恢复 | 插件拒绝挂载、无视频输出、快速切集、退出、跨屏、休眠恢复、地址过期 | 不黑屏、不双声、不遗留窗口或无效句柄。用户能查到失败原因，强制 SDR 能生效 |

设备至少覆盖 Windows HDR 与 SDR 双屏、macOS 内外屏、iOS/iPadOS 15 的兼容路径与 16 以上的 EDR 设备，以及 Android 原生 DV、仅 HDR 和 SDR 三类设备。编译通过和模拟器结果只用于集成检查。发布清单按实测设备、系统、片源、后端和输出状态填写，未测组合保持“待验证”。

## 7. 实施顺序与交付条件

| 阶段 | 工作内容 | 可交付结果 |
|---|---|---|
| 0 · 依赖验证 | 固定插件与库版本，适配句柄、事件循环和原生库发现。独立验证 Windows 的 HDR 挂载与 SDR 回退 | 一份可复现的依赖清单，确认每个平台使用的 libmpv 来源、已知能力和未验证项 |
| 1 · Windows 首版 | 接入统一候选策略、播放器挂载状态、窗口合成和诊断。同步调整 Apple 构建目标，检查其他平台依赖 | Windows 应用内真实 HDR10 和可靠 SDR 回退，弹幕与字幕通过回归。先用 P5 样片验证映射可行性 |
| 2 · Apple 插件输出 | 接入 macOS 与 iOS/iPadOS EDR，处理画中画和跨屏，验证旧版 iOS 的 SDR 路径 | 两端共用插件及策略，分别有输出证据和兼容性记录 |
| 3 · Android | 验证 MPV 直出，按结果决定是否引入 Media3 | 按设备列出原生 HDR、原生 DV、兼容层和可用回退路径 |
| 4 · DV 增强与发布 | 接入可用的 Apple 原生 DV，补齐分轨封装、各端动态映射与回退测试 | 发布支持矩阵、最低系统要求、依赖及许可证说明、故障恢复方案 |

**首轮验收要求同一个 Windows 安装包使用同一份 libmpv**，在播放器内完成“SDR → HDR10 → SDR”，同时保留音频、进度、弹幕、字幕和控制栏。验证通过后，再扩展动态元数据处理和其他平台。
