# PiliPlus iOS libmpv

This local override replaces the iOS member of `media_kit_libs_video`. Keep
the package name and `Frameworks/.symlinks/mpv/{ios,ios-simulator}` paths.
The pinned video and event loop pods use them to select their implementations
and link the same Mpv.framework. Do not add a second iOS libmpv package.

The Swift sources are the iOS and shared files from
[media_kit_hdr c85adf46](https://github.com/getmydia/media_kit_hdr/tree/c85adf46bf6e7934f369a88a043ef3d50f6e2809/packages/media_kit_hdr/darwin/media_kit_hdr/Sources/media_kit_hdr).
Local changes enforce iOS 16 at attach and reject partial configurations.
The plugin registers a surface factory. Only explicit attachment can start
the native output. Keep texture playback on the same libmpv instance family.

The podspec downloads [video-hdr v0.7.3-mydia.5](https://github.com/getmydia/libmpv-darwin-build/releases/tag/v0.7.3-mydia.5).
Update its version and SHA-256 together. The binaries retain their upstream
licenses. See LICENSE for the MIT source notices and the Apache 2.0 terms
for MoltenVK, shaderc, SPIRV-Tools and SPIRV-Cross.

## iOS 10-bit EDR 与原生依赖说明

`ios/prepare_frameworks.rb` 锁定的下载版本为 `v0.7.3-mydia.5`，SHA-256 为
`0ee882462929c88023a68a97896347fc37008a329e74a0c27b019baa5a9d4353`。
上游 `getmydia/libmpv-darwin-build` 的 `v0.7.3-mydia.5` 应用了
`patches/ffmpeg-fix-ios-hdr-texture.patch`：FFmpeg 自动选择硬件帧格式时会
强制输出 BGRA；同时该依赖中的 MoltenVK 1.4.2 的 EDR setter 仅在 macOS 上
实现，iOS 需要由应用层主动配置图层的扩展动态范围。

当前可交付方案：

1. 主线程按视频真实的 10-bit HDR colorspace 主动启用图层 EDR。
2. 打开媒体前，只为 iOS EDR 的 VideoToolbox 解码请求
   `hwdec-image-format=p010`（利用 mpv v0.42.0 的 `use_hw_frames` 与
   FFmpeg n8.0.3 `videotoolbox.c` 传入的 `hw_frames->sw_format`）；该请求
   仍须由运行期的实测 10-bit 输出证据确认，不能只看配置值。
3. 若 VideoToolbox 仍降级到不足 10-bit，执行受控的单次高精度软件解码重试
   （`hwdec=no`），重试后仍完整校验实测 10-bit、EDR、首帧与杜比视界证据。
4. 如需彻底移除上述 FFmpeg 补丁，须单独构建并锁定新的经过校验的 release
   tag 与 SHA-256，同时更新 `ios/prepare_frameworks.rb`。
