# Windows HDR 与杜比视界阶段任务

分支为 `feature/windows-hdr-dolby-vision`，基线为 `5501a60e1`。适用范围是 Windows x64 的 DASH 点播和应用下载的视频。直接在播放器选画质即可。应用不修改 Windows 的 HDR 设置，旧的「视频动态范围」偏好不再生效。

## 使用与诊断

| 选中视频 | 开启 HDR 的屏幕 | SDR 屏或关闭 HDR |
| --- | --- | --- |
| 普通画质 | 原 Flutter 纹理 | 原 Flutter 纹理 |
| HDR 真彩（125） | PQ 或 HLG 输入，输出 BT.2020/PQ | 保留 125，映射到 BT.709 |
| 杜比视界（126）Profile 5 | GPU 按 RPU 重塑并输出 BT.2020/PQ | 保留 126，重塑后映射到 BT.709 |
| 杜比视界（126）8.1 / 8.4 | 优先重塑，必要时使用同轨 HDR10 / HLG 兼容层 | 保留 126，重塑或兼容层映射到 BT.709 |

- 打开「播放信息 → 视频动态范围」可复制脱敏报告。检查请求和实际档位、RPU 重塑、滤镜后信号、DXGI 和 D3D11 目标。跨屏后重新打开即可读取当前数据。画质编号代表媒体轨，目标代表渲染输出，不能由此断言屏幕最终亮度或原生 DV 已启用。
- 自动选择遵循画质上限和可播放轨道。初始化段无法确认时，自动模式可选择独立 HDR 或普通轨道。手动选择不以其他清晰度替代，缺少可验证视频轨时保留原播放并提示。显示器不支持 HDR 本身不触发换轨、重新请求或提示。
- 原生画面可用播放器底部或设置面板调整画面比例。面板支持居中裁剪、1 到 4 倍缩放、镜像和重置。Ctrl + 滚轮或触控板捏合缩放，Ctrl + 左键拖动平移。Shift 或 Alt 加滚轮分别平移水平和垂直方向。普通截图保存渲染窗口的 PNG，包含画面变换，不包含 Flutter 弹幕。动态 WebP 截图暂未接入。
- 直播沿用原路径。未验证 HDR Vivid 动态元数据、双层 DV、scRGB 输出或原生 DV 直通。未更改 Android、iOS 或 macOS 的渲染路径。

## 阶段与保护措施

| 阶段 | 实现和验收边界 |
| --- | --- |
| P0–P4 | 固定播放器核心。Windows Runner 创建独立视频宿主，按视频组件物理像素定位和裁剪。通过 Flutter 清空视频区域，复用字幕、弹幕和控制层。异步结果按会话核验。 |
| P5–P6 | 常规 HDR 可用，播放信息区分输入、滤镜后信号、渲染目标和显示器状态。用户已确认 HDR 画面。 |
| P7–P8 | 解析容器和 HEVC SPS VUI，支持 8.1 / 8.4 兼容层和 Profile 5 重塑。用户已确认 8.4 兼容层和 Profile 5 画面。 |
| P9、P14 | 移除动态范围选单，选轨与输出能力分离。125 和 126 使用同一个 gpu-next 原生窗口，可在 SDR 屏冷启动。 |
| P10 | 有 RPU 的单层 Profile 8 先验证重塑。无法确认时仅为该视频追加 `format=dolbyvision=no`，验证滤镜后 HLG 或 PQ、BT.2020 与非恒定亮度矩阵。8.1 已覆盖合成配置测试，尚缺实片。 |
| P11 | 比例、裁剪、缩放和平移通过 mpv 画面参数实现，镜像显式开关 libplacebo 的 distort。普通截图取自 gpu-next 的 window 模式。两套 Anime4K 着色器在本机实测均保留重塑和 D3D11VA。 |
| P12 | 按实际视频窗口所在显示器检查目标。若驱动持续给 SDR 屏分配 PQ 目标，关闭 `target-colorspace-hint` 并核验 SDR。回到 HDR 屏后恢复自动协商。 |
| P13 | Windows x64 Release、两块屏幕、实片长测与基线对比见下文。 |

### 选流和恢复

1. 在线每条候选 DV 轨最多尝试两个 HTTPS 地址，每次 2 秒、最多 256 KiB。处理 206 和忽略 Range 的 200 响应，只允许同端口同主机或指定 B 站 CDN 域名的两次 HTTPS 跳转。播放使用实际通过验证的地址。缓存直接读取本地配置，不因显示器状态联网。
2. Profile 5 要求兼容 ID 0、RPU 和基础视频存在且无增强层。Profile 8 要求基础层存在且无增强层，兼容 ID 1 对应 PQ，ID 4 对应 HLG。容器与码流信令冲突时拒绝该配置。缺少传递函数时仍需核验实际渲染帧。
3. 首帧通过前遮挡原生画面。动态路径检查解码与输出矩阵均为 `dolbyvision`、输出 BT.2020/PQ 和 `vo-passes.fresh` 中的 `reshaping`。每 500 毫秒抽查一次，跳转中或暂无帧时等待，无法保证捕获每一帧的异常。升级 mpv 时需复核渲染记录格式。
4. Profile 8 动态映射失效时原地验证兼容层。Profile 5 不可直接按常规 YUV 解读，重塑失效时遮挡画面并停止，保留画质选择。解码器或渲染器本身失败仍会提示，避免展示偏色画面。

## 两个分集的实测

[测试视频 BV1kX4y197P4](https://www.bilibili.com/video/BV1kX4y197P4/) 的两份 126 档缓存都没有 `colr`。按分集和内容检查，文件无需转码。以下为本地视频轨检查结果，未在仓库保存媒体文件。

| 分集 | 容器和色彩证据 | Windows 测试入口 |
| --- | --- | --- |
| P1，CID 1127214165 | `dvh1`、`dvcC`、Profile 5 Level 7、兼容 ID 0 | D3D11VA，确认 Dolby Vision 输入、GPU 颜色重塑和 BT.2020/PQ 目标，跳转后可切回 SDR |
| P2，CID 1026939788 | `hvc1`、`dvvC`、Profile 8 Level 6、兼容 ID 4，SPS VUI 为 9/18/9 | D3D11VA，动态路径重塑后为 PQ。禁用 RPU 后可读取 HLG 兼容层 |

P1 的视频轨 SHA-256 为 `2ed99a49b1545e7a8f1c9d24939b452676e4c590a15a1ac239f9c325a9df6fd8`。本地 3996 × 2160 视频在隐藏窗口连续播放 189 秒。独立探针按约 250 毫秒间隔完成 663 次采样，均检测到重塑和 PQ 目标，观察到 67 组不同的 `max-pq-y` / `avg-pq-y`，mpv 报告 0 丢帧。Flutter 测试入口用 P1 的独立视频轨和音频轨构造 EDL，在起播及跳转到 35、92、160 秒后均通过重塑检查。

对照时将同一 DLL 的隐藏窗口固定为 640 × 360，在 35、92、160 秒分别暂停并用 `screenshot-to-file` 的 `window` 模式读取 RGB。D3D11VA 与软件解码的平均绝对差均为 0。仅在隐藏对照中禁用 DV 元数据后，重塑记录消失，三处平均绝对差依次为 15.433、3.977、29.377（8 位 RGB）。对照说明渲染结果受动态元数据影响，不代表与专业母版逐像素一致。仓库不保存截图。

P2 在 35、92、160 秒的硬解与软解截图平均绝对差均为 0。关闭动态元数据后，平均绝对差为 2.369、1.569、11.181。P2 的 `video-params/gamma` 显示 PQ。使用 `video-out-params/gamma` 才能看到关闭 DV 元数据后的 HLG 基础层。原有逻辑既缺少 SPS 颜色信息，又校验了滤镜前的传递函数。修复后在隐藏测试窗口中用真实 4K 视频和独立音频构造 EDL，播放进度前进，测试入口返回 0。测试关闭声音，未验证听感、可见画面、登录态在线播放或系统原生杜比视界。

## 双屏和恢复测试（P12）

用户已在本机 HDR 外屏和 SDR 内屏之间手动切换播放窗口，确认跨屏播放正常。

Windows x64 Release 的独立 Flutter 测试入口完成三轮切换。每轮依次播放普通 SDR、PQ、普通 SDR、HLG、普通 SDR、8.4、普通 SDR、5、普通 SDR。共创建并释放 12 个原生宿主，关闭后逐个用 Win32 `IsWindow` 验证句柄失效，进程退出码为 0。

- HLG 可直接在 SDR 内屏起播。两个 DV 分集各在起播、35、92、160 秒检查进度、色彩矩阵、重塑和目标，得到 24 张可解码截图。启用镜像、裁剪、比例、缩放和平移后跨屏，再复位移回。外屏目标为 PQ，内屏目标为 gamma 2.2，重新回到外屏时恢复 PQ。
- 每轮在 8.4 播放中追加过滤器模拟动态元数据丢失。三轮都在原 URL 上恢复 HLG，进度继续前进。P5 无兼容层的异常分支由自动测试覆盖。
- 独立 libmpv 探针另行验证跨屏，使用真实视频和隐藏宿主，音频关闭。该项只检验播放器核心和显卡链路，不代表测试者实际观看了所有帧，也不涵盖系统睡眠或物理拔线。

两份实片各完整播放 5 次，每段 189 秒。独立探针在同一 libmpv 实例上交替加载，逐次停播并确认视频输出退出。累计约 31 分 30 秒，20 次跨屏，1,810 次采样均观察到预期目标、DV 矩阵和重塑，10 段的 mpv 丢帧计数均为 0。

内存仍需跟踪。在每段第 150 秒采样，P5 首次和末次私有内存为 442.8 和 475.8 MiB，8.4 为 439.4 和 463.8 MiB。对应进程句柄数为 784 → 777 和 787 → 783。采样包含 Python、驱动、播放器与缓存。另做 20 次短播放，停播并确认视频输出退出 350 毫秒后，进程句柄数由 311 降至 303，私有内存有多次回落，末次仍为 316.1 MiB，高于首次的 236.2 MiB。该现象不足以断定存在泄漏，也无法据此认定长期内存稳定。后续宜在完整应用中分开观测销毁前后、驱动缓存和延迟回收。

## Windows x64 Release 资源对比（P13）

对比本地 `main` 的 `5501a60e1` 和本轮原生输出实现。主程序和基准程序分别构建。运行时采样使用独立入口调用两侧实际的 `PlPlayerController`，未修改基线的播放器或 Runner 源码。两侧都使用独立的空偏好目录，不连接用户账号。测试包含播放器和 Flutter 视频组件，不包含首页、网络、音频和弹幕。基线按原有纹理路径播放同一文件，不代表能正确呈现 DV 色彩。

机器为 Ryzen 9 9955HX、RTX 5070 Laptop 和 AMD 核显。640 × 360 逻辑像素视频区域，前四项在外接 HDR 屏，最后一项在内置 SDR 屏。普通和 HDR 使用 3840 × 2160 的 HEVC Main 10 合成样片，DV 使用上述两份实片。每组独立起进程三次，第二轮调换顺序。DV 从 35、92、150 秒起播。预热 4 秒后按进程每秒采 1 次，每次 11 个样本，表中为每组 33 个样本的中位数。数据顺序为 main → 当前实现。

| 输入及目标 | CPU % | 私有内存 MiB | 工作集 MiB | GPU 3D % | GPU 解码 % | 专用显存 MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 普通 SDR | 1.10 → 1.28 | 708.2 → 710.9 | 507.8 → 507.3 | 10.30 → 10.90 | 5.58 → 5.39 | 881.9 → 881.9 |
| HDR 真彩 | 1.22 → 0.47 | 703.0 → 376.9 | 496.3 → 276.7 | 10.70 → 1.23 | 5.40 → 3.99 | 881.9 → 752.0 |
| DV 8.4 | 1.32 → 0.49 | 742.5 → 405.1 | 535.2 → 313.8 | 10.81 → 1.11 | 5.67 → 4.46 | 881.9 → 747.3 |
| DV 5 | 1.33 → 0.42 | 777.3 → 426.2 | 561.8 → 332.6 | 10.84 → 1.14 | 6.20 → 4.61 | 928.9 → 789.7 |
| DV 5 → SDR | 1.46 → 0.57 | 813.4 → 513.2 | 598.4 → 394.0 | 16.18 → 17.44 | 6.44 → 4.64 | 930.8 → 793.2 |

CPU 为进程 CPU 时间增量除以墙钟时间和 32 个逻辑处理器。GPU 为 Windows 性能计数器中该进程各适配器同类引擎的合计，不能当成整机 GPU 利用率。专用显存列取 GPU Process Memory 的 Dedicated Usage。长测在后台运行，部分时段另有编译，结果用于估计本机量级，不作跨设备性能保证。

两侧主程序使用常规入口单独构建，分别为 111,475,844 和 111,660,116 字节（不计调试符号），增加约 180 KiB。两侧播放基准及主程序使用相同 SHA-256 的 libmpv。各组预热后的 19 秒观察期均未新增 mpv 报告的丢帧。基线和普通 SDR 采用 d3d11va-copy，新版原生路径采用 d3d11va。

在外接屏播放 HDR 和两份 DV 时，私有内存下降约 45%–46%，GPU 3D 下降约 9.5–9.7 个百分点。普通 SDR 仍走原路径，CPU 高约 0.18 个百分点，私有内存高约 2.7 MiB。内屏将 P5 映射到 SDR 时，CPU 和内存下降，但 GPU 3D 高约 1.26 个百分点，复制引擎由 0.32% 升至 1.58%。不宜从这台混合显卡笔记本推断其他机器上的跨屏开销。

## 显示器与系统原生杜比视界（P16）

在 Windows PowerShell 5.1 运行 `powershell.exe -NoProfile -File tool/windows_dv_display.ps1`。只读查询显示器的 CTA 厂商视频块和 WinRT 属性，不打印原始 EDID、序列号或设备路径。空白表示无法判断。

- 本机外接 Mi Monitor 通过 HDMI 连接。EDID 中存在杜比视频声明（OUI `00-D0-46`），DXGI 报告 10 bpc、BT.2020/PQ、峰值约 1015 尼特。内屏 NE160QDM-NYM 为 8 bpc、BT.709，未检测到该声明。两者 `IsDolbyVisionSupportedInHdrMode` 均为 `False`。
- [2026 款规格报道](https://post.smzdm.com/p/a95op2mp/)列出杜比视界。[小米 G Pro 27U 产品页](https://www.mi.com/redmi-monitors/g-pro-27u)说明 HDMI 需要兼容信号源，部分 PC 和 DP 输入可能受限。该页面未标明 2026 款，不能据此判定这一代的所有接口。
- [微软属性定义](https://learn.microsoft.com/en-us/uwp/api/windows.devices.display.displaymonitor.isdolbyvisionsupportedinhdrmode?view=winrt-26100)只涉及屏幕是否声明把 HDR 当作特殊杜比视界模式。该属性无法单独证明显卡不支持 DV 或 Windows 主动屏蔽 DV。
- 在 Windows「设置 → 系统 → 显示」选中外接屏，展开 HDR，检查「使用 Dolby Vision 模式」。[微软说明](https://support.microsoft.com/en-us/windows/hardware/display-graphics/hdr-settings-in-windows)指出此项只对识别出的认证显示器提供。即使该选项存在，仍需使用兼容信号源及屏幕信息菜单验证原生信号。当前播放器验证到 GPU 重塑与 HDR 或 SDR 输出，未改动 EDID、驱动、注册表及系统 HDR 开关。

## 可复现的本机检查

使用 Flutter 3.47.9、Dart 3.13.7、VS 2022 和 NuGet，按项目 Windows 工作流预先应用 SDK 与组件补丁。保持 `pubspec.lock` 中 `media_kit 73771ec3` 和 `media_kit_video 85f0a69e`。仅移植 [media_kit_hdr c85adf46 的 Windows 宿主逻辑](https://github.com/getmydia/media_kit_hdr/tree/c85adf46bf6e7934f369a88a043ef3d50f6e2809/packages/media_kit_hdr/windows)，保留 [MIT 许可](../windows/runner/media_kit_hdr.LICENSE)。没有注册跨平台插件或新增原生库。

1. 运行 `flutter test --no-pub test/plugin/pl_player test/utils/video_quality_select_test.dart`。
2. 准备三个至少 2 秒的本地 HEVC Main 10 样片，依次为 BT.709、BT.2020/PQ、BT.2020/HLG。本轮采用合成测试图，640 × 360，24 fps。生成 PQ 和 HLG 时需给 x265 设置 `colorprim=bt2020:colormatrix=bt2020nc` 和相应的 `transfer=smpte2084` 或 `transfer=arib-std-b67`。
3. 可在已有 FFmpeg 和 libx265 的环境中用下列命令生成测试图。文件写入新的临时目录。仅用于验证信令，不作亮度、色彩或动态元数据参考。

```powershell
$sampleDir = New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid()))
foreach ($gamma in 'bt709','smpte2084','arib-std-b67') {
  $color = if ($gamma -eq 'bt709') {
    'colorprim=bt709:transfer=bt709:colormatrix=bt709'
  } else {
    "colorprim=bt2020:transfer=${gamma}:colormatrix=bt2020nc"
  }
  ffmpeg -f lavfi -i 'testsrc2=size=640x360:rate=24:duration=2' -pix_fmt yuv420p10le -c:v libx265 -preset ultrafast -x265-params "pools=2:$color" "$sampleDir/$gamma.mp4"
}
```

4. 用以下 PowerShell 命令验证。单独测试入口会覆盖 Debug 目录的正常入口，结束后务必重新构建主程序。

```powershell
flutter build windows --debug --no-pub -t tool/windows_hdr_smoke.dart
$dir = (Resolve-Path build/windows/x64/runner/Debug).Path
$clips = @("$sampleDir/bt709.mp4", "$sampleDir/smpte2084.mp4", "$sampleDir/arib-std-b67.mp4")
python tool/windows_hdr_probe.py "$dir\libmpv-2.dll" $clips[1] $clips[2]
$process = Start-Process -FilePath "$dir\piliplus.exe" -WorkingDirectory $dir -ArgumentList ($clips | ForEach-Object { '"'+$_+'"' }) -WindowStyle Hidden -Wait -PassThru
$process.ExitCode
Get-Content "$dir\hdr-smoke.log" -Tail 7
flutter build windows --debug --no-pub -t lib/main.dart
```

本轮 DLL 为 `mpv v0.41.0-725-g43b14a4c9`，SHA-256 为 `4b517ce76493c7d6b6568dde6e2839e3bb6a41c4b46b0e972492f354ad444ba4`。独立探针记录到 `R10G10B10A2_UNORM` 和 `RGB_FULL_G2084_NONE_P2020` 协商成功。Flutter 测试入口使用同一进程、同一 DLL，依次运行纹理 SDR → gpu-next PQ → 纹理 SDR → gpu-next HLG 转 PQ → 纹理 SDR。五段均有播放进度。原生路径使用 d3d11va，纹理使用 d3d11va-copy。

若有授权的本地 8.4 和 Profile 5 样片，在上面第 4 步启动进程前按顺序追加以下路径。最后两个音轨参数可省略。独立探针的 `--profile5` 会播放完整片源并检查映射，增加 `--software` 可验证软件解码。

```powershell
$clips += @($video84, $video5, $audio84, $audio5)
python tool/windows_hdr_probe.py "$dir\libmpv-2.dll" $video84 --base-layer
python tool/windows_hdr_probe.py "$dir\libmpv-2.dll" $video5 --profile5
# 按实际屏幕坐标设置。省略 --seconds 即可完整播放每份样片。
python tool/windows_hdr_probe.py "$dir\libmpv-2.dll" $video5 $video84 --dv --x 200 --sdr-x -1400 --rounds 5 --seconds 12
```

双屏测试在构建命令追加 `--dart-define=PILIPLUS_TEST_SDR_X=-1100 --dart-define=PILIPLUS_TEST_ROUNDS=3 --dart-define=PILIPLUS_TEST_RECOVERY=true`。X 坐标需按实际桌面调整，测试窗口起点 (100, 100) 应位于 HDR 屏。测试中会将窗口移到 SDR 屏再移回，核对两种目标，模拟 8.4 丢失 RPU 后的同轨恢复，并在关闭时检查宿主句柄已失效。

该测试入口关闭音频输出，跳过业务页面。测试结束等待 6 秒，让定制播放器完成延迟销毁，再沿用项目 Windows 的 `DeviceUtils.exitApp()`。直接调用 Dart 或 Flutter 通用退出曾发生访问冲突，必须同时核对末行 `PASS` 和退出码 0。通用退出仍需另行验证。
