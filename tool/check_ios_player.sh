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
      exports=$(xcrun nm -gU "$bin")
      for api in render_context_create create initialize set_option_string command \
        wait_event observe_property get_property_string get_property set_property_string \
        free free_node_contents wakeup terminate_destroy client_api_version set_wakeup_callback \
        request_log_messages render_context_set_update_callback render_context_render \
        render_context_update render_context_free; do
        grep -E " _mpv_${api}$" <<<"$exports" || { echo "Missing mpv_$api"; exit 1; }
      done
      ;;
    media_kit_video) xcrun nm -gU "$bin" | grep 'VideoOutput' > /dev/null ;;
    media_kit_native_event_loop) xcrun nm -gU "$bin" | grep ' _MediaKitEventLoopHandlerInitialize$' ;;
    media_kit_libs_ios_video) xcrun nm -gU "$bin" | grep 'MediaKitHdrPlugin' > /dev/null ;;
  esac
done
