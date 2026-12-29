#!/bin/bash
# Validate the shipped arm64 plugin and reject accidentally reintroduced engines.
set -euo pipefail
app="${1:?Expected path to Runner.app}"
frameworks="$app/Frameworks"
test "$(plutil -extract MinimumOSVersion raw "$app/Info.plist")" = 15.0
grep -q 'PiliPlusAVPlayerPlugin registerWithRegistrar' ios/Runner/GeneratedPluginRegistrant.m
bin="$frameworks/piliplus_avplayer.framework/piliplus_avplayer"
xcrun lipo "$bin" -verify_arch arm64
xcrun nm -gU "$bin" | grep 'PiliPlusAVPlayerPlugin' > /dev/null
xcrun otool -L "$bin" | grep -F 'AVFoundation.framework/AVFoundation'
for name in Mpv MoltenVK Placebo media_kit_libs_ios_video; do
  if [[ -n "$(find "$app" -iname "$name.framework" -print -quit)" ]]; then
    echo "Unexpected iOS framework: $name" >&2
    exit 1
  fi
done
