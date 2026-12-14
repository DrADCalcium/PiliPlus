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
