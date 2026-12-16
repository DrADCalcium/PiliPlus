# PiliPlus iOS 播放性能实验 V2

本轮基于 `0f08b13c5`。正式播放仍按原有能力记录和选轨规则选择后端。所有性能实验都由编译参数单独开启。对比前先测原提交和当前默认构建，再在当前构建上一次改变一个参数。

**本地验证范围**　Windows、Flutter 3.47.9、Dart 3.13.7。播放器、弹幕、视频页和播放器输入法回归 247 项通过。开启全部实验编译参数，按 iOS 工作流清单在 Windows 本地运行的 158 项通过，两组有重叠。测试使用模拟通道，无法验证 iOS 原生编译、实际解码、内存峰值、掉帧和功耗。旧版模拟器数据见 [原验收清单](ios-player-performance-checklist.md)。

## 默认构建中的改动

- 本地纳入锁定版本的 [media_kit](../packages/media_kit/README.piliplus.md) 和 [media_kit_video](../packages/media_kit_video/README.piliplus.md)。前者修复缺失属性及异常路径的内存释放。分配器测试覆盖十万次空返回，原生长播还需要 Instruments 检查。后者调整 Darwin 纹理池、尺寸通知和暂停时的重绘，macOS 也需要编译与回归。
- iOS 硬件与 Darwin 软件纹理在三个新缓冲区均创建成功后才替换旧池。失败时已有池按原尺寸绘制，首次分配完全失败时不会发布有效矩形。初始 OpenGL 上下文、缓存和 mpv 渲染器初始化仍沿用上游处理。
- 弹幕在隐藏、透明、暂停、缓冲和拖动期间停止投放。隐藏会清屏，暂停和缓冲保留现有内容。后台保留已有画中画弹幕逻辑。直播弹幕和字幕时钟使用各自原有实现。
- 每次打开重新读取缓存设置，直播和本地文件单独处理。HDR 后台停止周期检查，前台重新确认显示证据后才能显示画面。

## 编译与取样

在可构建项目的 macOS 环境，沿用当前签名和发行配置。下面的命令以已连接的 iPhone 为例，先用第一条评估诊断本身的开销，再与第二条比较。正式能耗比较应让两侧的诊断设置一致，并复核关闭诊断时的结果。

```sh
flutter run --profile --dart-define=PILIPLUS_PLAYER_DIAGNOSTICS=true
flutter run --profile --dart-define=PILIPLUS_PLAYER_DIAGNOSTICS=true --dart-define=PILIPLUS_IOS_SDR_TEXTURE_MAX_EDGE=1920
```

| 阶段 | 编译参数示例 | 观察和放行条件 |
| --- | --- | --- |
| V2.1 诊断 | `PILIPLUS_PLAYER_DIAGNOSTICS=true` | 在播放信息中复制诊断或保存文件。前台活动时每 2 秒读取 mpv 属性，保留最近 240 个 Flutter 帧的 build/raster P95。比对请求和实际硬解、拷贝、回退、丢帧、音画偏差、RSS 和采样耗时。Flutter 帧数不能代表视频实际呈现帧数。 |
| V2.2 SDR 纹理 | `PILIPLUS_IOS_SDR_TEXTURE_MAX_EDGE=1920` | 仅在符合条件的 iOS 纹理输出上限制长边。0 关闭。核对原始显示尺寸、请求尺寸、实际原生矩形，检查旋转、长宽比、暂停、切集、画中画与超分切换。分开记录换池峰值和稳态。确认收益与画质后再接入动态视口尺寸。 |
| V2.3 弹幕 | 使用相同片段切换弹幕与字幕 | 覆盖隐藏再显示、拖动、倍速、切集、前后台和画中画。检查旧弹幕堆积、漏发、字幕同步和渲染开销。只有采样显示瓶颈时才做限帧或纹理回调合并。 |
| V2.4 缓冲 | `PILIPLUS_IOS_ADAPTIVE_BUFFER=true` | 适用于有双轨码率的 iOS 网络点播。用户已设置容量或时长时优先使用设置。按 10 秒实际播放时间、1.3 倍余量估算，每个解复用器前向 4～32 MiB、后向 4 MiB。倍速稳定 750 ms 后尝试更新当前文件选项，核对实际读回。EDL 可能创建多个解复用器。对照弱网停顿、回拖恢复、网络字节和 RSS。 |
| V2.5 HDR 检查 | `PILIPLUS_IOS_ADAPTIVE_HDR_INSPECTION=true` | 首帧流程保留 80 ms 步长。首帧、拖动或显示变化后 4 秒内按 500 ms 检查，稳定 HDR 为 2 秒，动态 DV 为 1 秒，异常为 250～500 ms。持续不安全有独立 4 秒计时，后台清零。检查回前台、外接屏、证据丢失和延迟返回。 |
| V2.5 GPU | `PILIPLUS_IOS_EDR_EXPERIMENT=dscale-bilinear` | 每次选择一个值，检查 mpv 读回、帧调度、细节和颜色。保留 VideoToolbox、P010、10 位输出、PQ/HLG 和动态重塑检查。 |
| V2.6 AVPlayer | `PILIPLUS_IOS_SDR_AVPLAYER_COMPARE=true` | 在 mpv 纹理播放离线单文件 MP4 时，从更多菜单选择“用 AVPlayer 对照播放当前 SDR 文件”。仅接受文件自身明确标记 SDR 的 AVC / HEVC。系统播放器从片头开始，退出或失败时恢复原视频。先比同一区间，关闭弹幕、字幕、超分和其他实验。 |

GPU 可选值为 `scale-bilinear`、`dscale-bilinear`、`correct-downscaling-no`、`sigmoid-upscaling-no`、`video-sync-audio`。空值与无法识别的值沿用现有参数。移除相应编译参数后重新构建即可关闭实验。

## 设备验收顺序

1. 在 macOS 上分别编译 iOS 与 macOS，验证本地依赖及符号链接。用模拟器跑软件纹理冒烟，真机验证硬件纹理。用调试构建分别模拟第一个、中间和最后一个缓冲区分配失败，观察旧池画面、尺寸通知、重试及退出清理。
2. 固定设备、系统、亮度、温度、供电、片源、音轨、倍速和网络。按 [原清单的 T01](ios-player-performance-checklist.md#t01-真机基线与性能对照) 交叉测量至少三轮，分别保留起播与稳态数据。每轮记录首帧、拖动恢复、停顿次数与总时长、音画偏差、掉帧、峰值和稳态 RSS、CPU、GPU、热状态和能耗。保留脱敏报告和 Instruments 轨迹。
3. 依次完成 SDR、弹幕、缓存、HDR10、HLG、DV 5/8.1/8.4 和 AVPlayer 同源验证。比较中位数及最差一轮。出现色彩错误、持续黑屏、错误回退、音画失步、画中画失效或内存恶化时，关闭相应实验并追查原因。
4. 取得本地同源数据后再决定网络对照。网络测量需包含 DASH 转 HLS 的准备、读取、复制、重试和释放成本。弱网反馈、内存压力响应、后台停视频及画中画拷贝优化仍需设备证据。正式验证矩阵需逐项验收后更新。
