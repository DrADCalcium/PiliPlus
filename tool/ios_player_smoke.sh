#!/bin/bash
# Use the app's resolved player packages without unrelated device-only pods.
set -euo pipefail
root=$PWD
host=$(mktemp -d "$RUNNER_TEMP/player.XXXXXX")
flutter create --no-pub --empty --platforms=ios --project-name player_smoke "$host"
python3 tool/prepare_ios_player_smoke.py "$host"
cd "$host"
flutter pub get --offline
flutter build ios --debug --simulator --no-pub --dart-define="PILI_IOS_PLAYER=${PLAYER_STAGE:-native}"
device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print(next(d["udid"] for runtime in sorted(devices, reverse=True)
           if ".iOS-" in runtime for d in devices[runtime]
           if d["name"].startswith("iPhone") and d["state"] == "Shutdown"))
')
xcrun simctl boot "$device"
trap 'xcrun simctl shutdown "$device" || true' EXIT
xcrun simctl bootstatus "$device" -b
app=build/ios/iphonesimulator/Runner.app
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
xcrun simctl install "$device" "$app"
container=$(xcrun simctl get_app_container "$device" "$bundle" data)
mkdir -p "$container/Documents"
cp "$root/test/fixtures/ios/"*.mp4 "$container/Documents/"
xcrun simctl launch --stdout="$RUNNER_TEMP/player.stdout" --stderr="$RUNNER_TEMP/player.stderr" "$device" "$bundle"
log="$container/Documents/playback.log"
for ((i = 0; i < 240; i++)); do
  if [[ -f $log ]]; then
    if grep -qx PASS "$log"; then cat "$log"; exit 0; fi
    if grep -q '^FAIL' "$log"; then break; fi
  fi
  sleep 1
done
tail -n 100 "$log" "$RUNNER_TEMP/player.stdout" "$RUNNER_TEMP/player.stderr" || true
exit 1
