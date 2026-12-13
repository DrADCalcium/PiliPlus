# Windows HDR 与杜比视界阶段任务

基线为 `5501a60e1`，分支为 `feature/windows-hdr-dolby-vision`。首版面向 Windows x64 的 DASH 点播。进入「设置 → 音视频设置 → 视频动态范围」，选择「优先 HDR」或「优先杜比视界兼容层」，开启 Windows HDR 后重新打开视频。原生输出仅在这两种实验模式启用。可切回「自动」使用原有纹理，或选择「强制 SDR」优先使用独立普通轨道。应用不切换系统 HDR。

## 分阶段验收

| 阶段 | 已接入或已实测 | 继续验收 |
| --- | --- | --- |
| P0 依赖与输出 | 固定现有定制核心及 DLL。在一台 Windows 设备的隐藏窗口中验证 D3D11、PQ、HLG 和 10 位交换链 | 经授权的 HDR10、P5、8.1、8.4 参考片与性能对照 |
| P1 解析与选流 | 从实际 DASH 轨道选流，补档去重，检查编码、URL 和可用档位。按需读取单条 DV 初始化段，验证兼容标识和色彩信令 | 真实接口、不同 CDN、缓存和多音轨切换 |
| P2 原生窗口 | Windows Runner 创建视频宿主，Flutter 同步物理像素矩形。仅目标区域清空，继续使用原播放器的字幕和弹幕组件 | 内嵌与全屏下的 DWM 实际合成、祖先裁剪、遮挡、焦点、输入法、跨屏与缩放 |
| P3 会话与回退 | 注册四种策略，播放信息区分输入和渲染目标。新请求使旧回调失效，拒绝输出或屏幕状态异常时尝试普通轨道 | 快速切集、暂停切换、跳转、字幕时钟、热插拔、睡眠恢复和网络故障注入 |
| P4 发布门槛 | Windows Debug 构建和独立 Flutter 入口验证。开发版保留原纹理 | 可见画面验收、安装包、持续播放、资源释放和许可核对通过后再讨论默认开启 |

## 播放边界

- 「自动」保留普通纹理，也允许该纹理播放独立 HDR 源。播放器的档位只说明来源，不能证明最终呈现。实验路径要求 DXGI 报告 PQ/BT.2020，mpv 实际输入为 PQ 或 HLG，目标为 PQ/BT.2020，且取得视频帧信息。当前没有 DWM 首帧呈现回执。
- 未启用系统原生 DV 和 P5 动态映射。P5、未知兼容层或信令冲突时，按画质上限尝试独立 HDR、普通轨道。无安全候选时停止。Windows 上已标记为 DV 的离线文件暂不播放视频。旧缓存未增加文件探测，直播保持原路径。
- 仅在允许的 DV 候选上读取最多 256 KiB 的 HTTPS 初始化段，超时 2 秒。P8 要求单层、基础层存在、BT.2020 与兼容标识和传递函数一致。8.1 要求 PQ，8.4 要求 HLG。使用 [mpv format 滤镜](https://mpv.io/manual/master/#video-filters-format)关闭动态元数据，避免将兼容层误报为原生 DV。暂不支持 scRGB、HDR Vivid 动态元数据、双层和 RPU 重塑。
- 实验模式暂用自动画面比例，限制缩放、镜像、Anime4K 和截图。播放信息中的动态范围摘要可单独复制，不包含媒体地址、令牌或设备序列号。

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

该测试入口关闭音频，跳过业务页面。测试结束等待 6 秒，让定制播放器完成延迟销毁，再沿用项目 Windows 的 `DeviceUtils.exitApp()`。直接调用 Dart 或 Flutter 通用退出曾发生访问冲突，必须同时核对末行 `PASS` 和退出码 0。没有验证通用退出、真实 B 站双轨、可见屏幕观感或原生 DV。
