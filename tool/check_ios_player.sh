#!/bin/bash
# Validate the shipped app, including the two plugins that can build as stubs.
set -euo pipefail
app="${1:?Expected path to Runner.app}"
frameworks="$app/Frameworks"
test "$(plutil -extract MinimumOSVersion raw "$app/Info.plist")" = 15.0
test "$(find "$app" -type d -name Mpv.framework | wc -l)" -eq 1
grep -q 'MediaKitHdrPlugin registerWithRegistrar' ios/Runner/GeneratedPluginRegistrant.m

for name in Mpv MoltenVK Placebo media_kit_video media_kit_native_event_loop media_kit_libs_ios_video; do
  bin="$frameworks/$name.framework/$name"
  echo "Checking $name"
  xcrun lipo "$bin" -verify_arch arm64
  case "$name" in
    Mpv)
      xcrun otool -L "$bin" | grep -F 'MoltenVK.framework/MoltenVK'
      xcrun nm -gU "$bin" | grep ' _mpv_render_context_create$'
      ;;
    media_kit_video) xcrun nm -gU "$bin" | grep 'VideoOutput' > /dev/null ;;
    media_kit_native_event_loop) xcrun nm -gU "$bin" | grep ' _MediaKitEventLoopHandlerInitialize$' ;;
    media_kit_libs_ios_video) xcrun nm -gU "$bin" | grep 'MediaKitHdrPlugin' > /dev/null ;;
  esac
done
