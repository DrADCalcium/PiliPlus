#!/bin/bash
# The release IPA is built and uploaded before this separate debug entry point.
set -euo pipefail
device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print(next(d["udid"] for runtime in sorted(devices, reverse=True)
           if ".iOS-" in runtime for d in devices[runtime]
           if d["name"].startswith("iPhone") and d["state"] == "Shutdown"))
')
xcrun simctl boot "$device"
trap 'xcrun simctl shutdown "$device" || true' EXIT
flutter build ios --debug --simulator --no-pub --target=tool/ios_player_smoke.dart
xcrun simctl bootstatus "$device" -b
app=build/ios/iphonesimulator/Runner.app
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
xcrun simctl install "$device" "$app"
container=$(xcrun simctl get_app_container "$device" "$bundle" data)
cp test/fixtures/ios/sdr.mp4 "$container/Documents/sdr.mp4"
xcrun simctl launch --stdout="$RUNNER_TEMP/player.stdout" --stderr="$RUNNER_TEMP/player.stderr" "$device" "$bundle"
log="$container/Documents/playback.log"
for ((i = 0; i < 120; i++)); do
  if [[ -f $log ]]; then
    if grep -qx PASS "$log"; then cat "$log"; exit 0; fi
    if grep -q '^FAIL' "$log"; then break; fi
  fi
  sleep 1
done
tail -100 "$log" "$RUNNER_TEMP/player.stdout" "$RUNNER_TEMP/player.stderr" || true
exit 1
