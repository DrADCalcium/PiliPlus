# Windows HDR 与杜比视界阶段任务

分支为 `feature/windows-hdr-dolby-vision`，首版基线为 `5501a60e1`。在 Windows x64 打开系统 HDR，进入「设置 → 音视频设置 → 视频动态范围」。设置从下次点播或切换画质生效。应用不修改系统 HDR。

| 设置 | 在线 DASH 点播 |
| --- | --- |
| 自动 | 保留手动画质和网络上限。选中独立 HDR 时自动使用 D3D11。指定杜比视界档位时按 Profile 验证映射或兼容层 |
| 优先 HDR | 在画质上限内优先独立 HDR。手动选择杜比视界时按 Profile 验证 |
| 优先杜比视界（实验性） | 在允许 126 档时先尝试 Profile 5 动态映射或 Profile 8 兼容层，失败后依次尝试独立 HDR、SDR |
| 强制 SDR | 仅选择可用普通轨道，跳过 DV 探测和原生 HDR 输出 |

## 分阶段验收

| 阶段 | 已接入或已实测 | 继续验收 |
| --- | --- | --- |
| P0 依赖与输出 | 固定现有定制核心及 DLL。在一台 Windows 设备的隐藏窗口中验证 D3D11、PQ、HLG 和 10 位交换链 | 经授权的 HDR10、P5、8.1、8.4 参考片与性能对照 |
| P1 解析与选流 | 从实际 DASH 轨道选流，补档去重，检查编码、URL 和可用档位。按需读取单条 DV 初始化段，验证兼容标识和色彩信令 | 真实接口、不同 CDN、缓存和多音轨切换 |
| P2 原生窗口 | Windows Runner 创建视频宿主，Flutter 同步物理像素矩形。仅目标区域清空，继续使用原播放器的字幕和弹幕组件 | 内嵌与全屏下的 DWM 实际合成、祖先裁剪、遮挡、焦点、输入法、跨屏与缩放 |
| P3 会话与回退 | 注册四种策略，播放信息区分输入和渲染目标。新请求使旧回调失效，拒绝输出或屏幕状态异常时尝试普通轨道 | 快速切集、暂停切换、跳转、字幕时钟、热插拔、睡眠恢复和网络故障注入 |
| P4 发布门槛 | Windows Debug 构建和独立 Flutter 入口验证，用户确认原生 HDR 正常 | 安装包、持续播放和更多设备的兼容性 |
| P5 常规 HDR | 自动模式启用原生 HDR，移除独立 HDR 实验标记，保留强制 SDR | 跨屏和恢复场景 |
| P6 诊断与回退 | 播放信息可复制脱敏报告。兼容层失败时先尝试独立 HDR，每条输出路径最多一次 | 登录态在线请求和 CDN 故障下的业务页面验证 |
| P7 DV 兼容层 | 读取 HEVC SPS VUI，验证滤镜后信号。已验证 8.4 的 HLG 转 PQ，用户确认画面正常 | 更多 8.4 片源及 8.1 真片、可见画面对照 |
| P8 Profile 5 映射 | 已接入在线与缓存路径。在本机打包的 libmpv 上验证 RPU 重塑、BT.2020/PQ 渲染目标和软硬解对照 | 可见画面、更多显卡和登录态在线点播。当前不输出系统原生 DV |

## 播放边界

- 在「播放信息」点按动态范围摘要可复制诊断。包含请求与实际档位、策略、初始轨道、探测结果、失败原因、输入和滤镜后色彩、硬解方式、DXGI 与渲染目标。仅记录相关参数，不包含媒体地址、令牌和设备序列号。渲染目标无法证明 DWM 最终呈现。
- 只探测候选轨道，优先使用播放地址。每轨最多尝试两个 HTTPS 地址，每次 2 秒、最多 256 KiB。处理 206 和忽略 Range 的 200 响应。同端口的同主机或指定 B 站 CDN 域名允许最多两次 HTTPS 跳转。仅读取同一个视频条目下的 DV 配置和颜色信息。
- Profile 5 需要在同一个配置记录中确认兼容 ID 0、RPU 和基础视频存在、无增强层。保留动态元数据交给 gpu-next。揭开视频区域前，检查解码和滤镜后矩阵均为 `dolbyvision`，并验证 `vo-passes.fresh` 中的 `reshaping`、BT.2020/PQ 渲染目标、帧信息与系统 HDR。播放中每 500 毫秒复核，跳转中或暂无帧时等待。检查失败则遮挡视频并触发一次回退。此机制为抽检，无法保证捕获每一帧的异常。升级 mpv 时须重新验证渲染记录的格式和名称。
- Profile 8 要求有基础层且无增强层。兼容 ID 1 需要 PQ，ID 4 需要 HLG。容器与码流信令冲突则拒绝。仅缺传递函数时，必须先在遮挡状态下验证解码结果。通过 [mpv format 滤镜](https://mpv.io/manual/master/#video-filters-format)关闭 DV 动态元数据。只有滤镜后传递函数匹配、色域和矩阵为 BT.2020 非恒定亮度、目标为 BT.2020/PQ、显示器已启用 HDR 且有帧信息时才显示兼容层。
- 在线 DV 无法使用时，如缺少独立 HDR 轨道，会通过原有接口请求一次 125 档，保留音轨和播放位置。没有安全轨道则停止。已标记为 126 的本地缓存直接读取本地配置，使用同样的映射或兼容层检查。离线文件缺少备用视频轨道，无法验证、强制 SDR 或显示器未启用 HDR 时提示原因并停止视频，不自动联网。
- 原生输出保持原始比例，暂不支持镜像、缩放、Anime4K 和截图。直播保持原路径。未支持 scRGB、HDR Vivid 动态元数据、双层和系统原生杜比视界输出。

## 两个分集的实测

[测试视频 BV1kX4y197P4](https://www.bilibili.com/video/BV1kX4y197P4/) 的两份 126 档缓存都没有 `colr`。按分集和内容检查，文件无需转码。以下为本地视频轨检查结果，未在仓库保存媒体文件。

| 分集 | 容器和色彩证据 | Windows 测试入口 |
| --- | --- | --- |
| P1，CID 1127214165 | `dvh1`、`dvcC`、Profile 5 Level 7、兼容 ID 0 | D3D11VA，确认 Dolby Vision 输入、GPU 颜色重塑和 BT.2020/PQ 目标，跳转后可切回 SDR |
| P2，CID 1026939788 | `hvc1`、`dvvC`、Profile 8 Level 6、兼容 ID 4，SPS VUI 为 9/18/9 | D3D11VA，滤镜前 PQ，滤镜后 HLG，渲染目标 PQ。可切回 SDR |

P1 的视频轨 SHA-256 为 `2ed99a49b1545e7a8f1c9d24939b452676e4c590a15a1ac239f9c325a9df6fd8`。本地 3996 × 2160 视频在隐藏窗口连续播放 189 秒。独立探针按约 250 毫秒间隔完成 663 次采样，均检测到重塑和 PQ 目标，观察到 67 组不同的 `max-pq-y` / `avg-pq-y`，mpv 报告 0 丢帧。Flutter 测试入口用 P1 的独立视频轨和音频轨构造 EDL，在起播及跳转到 35、92、160 秒后均通过重塑检查。

对照时将同一 DLL 的隐藏窗口固定为 640 × 360，在 35、92、160 秒分别暂停并用 `screenshot-to-file` 的 `window` 模式读取 RGB。D3D11VA 与软件解码的平均绝对差均为 0。仅在隐藏对照中禁用 DV 元数据后，重塑记录消失，三处平均绝对差依次为 15.433、3.977、29.377（8 位 RGB）。对照说明渲染结果受动态元数据影响，不代表与专业母版逐像素一致。仓库不保存截图。

P2 的 `video-params/gamma` 显示 PQ。使用 `video-out-params/gamma` 才能看到关闭 DV 元数据后的 HLG 基础层。原有逻辑既缺少 SPS 颜色信息，又校验了滤镜前的传递函数。修复后在隐藏测试窗口中用真实 4K 视频和独立音频构造 EDL，播放进度前进，测试入口返回 0。测试关闭声音，未验证听感、可见画面、登录态在线播放或系统原生杜比视界。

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
```

该测试入口关闭音频输出，跳过业务页面。测试结束等待 6 秒，让定制播放器完成延迟销毁，再沿用项目 Windows 的 `DeviceUtils.exitApp()`。直接调用 Dart 或 Flutter 通用退出曾发生访问冲突，必须同时核对末行 `PASS` 和退出码 0。通用退出仍需另行验证。
