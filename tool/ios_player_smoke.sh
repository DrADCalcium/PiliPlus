#!/bin/bash
# Use the app's resolved player packages without unrelated device-only pods.
set -euo pipefail
root=$PWD
host=$(mktemp -d "$RUNNER_TEMP/player.XXXXXX")
flutter create --no-pub --empty --platforms=ios --project-name player_smoke "$host"
sed 's|package:PiliPlus/plugin/pl_player/|package:player_smoke/|g' tool/ios_player_smoke.dart > "$host/lib/main.dart"
cp ios/Podfile "$host/ios/Podfile"
cp pubspec.lock "$host/"
mkdir -p "$host/assets/images"
cp -R assets/images/paycoins "$host/assets/images/"
python3 - "$host" <<'PY'
import json, pathlib, sys, urllib.parse
config = pathlib.Path(".dart_tool/package_config.json").resolve()
packages = {p["name"]: p["rootUri"] for p in json.loads(config.read_text())["packages"]}
out = pathlib.Path(sys.argv[1]) / "lib" / "ios_native"
out.mkdir()
for name in ("mpv_player.dart", "player_wire.dart", "sdr_output.dart", "viewport.dart"):
    original = (pathlib.Path("lib/plugin/pl_player/ios_native") / name).read_text()
    (out / name).write_text(original.replace("package:PiliPlus/plugin/pl_player/", "package:player_smoke/"))
deps = {"flutter": {"sdk": "flutter"}}
for name in ["media_kit", "media_kit_video", "media_kit_native_event_loop", "media_kit_libs_ios_video"]:
    uri = urllib.parse.urljoin(config.as_uri(), packages[name])
    deps[name] = {"path": urllib.parse.unquote(urllib.parse.urlparse(uri).path)}
spec = {"name": "player_smoke", "publish_to": "none", "environment": {"sdk": "^3.10.0"},
        "flutter": {"uses-material-design": True, "assets": ["assets/images/paycoins/"]}, "dependencies": deps, "dependency_overrides": {"media_kit": deps["media_kit"]}}
(pathlib.Path(sys.argv[1]) / "pubspec.yaml").write_text(json.dumps(spec))
PY
cd "$host"
flutter pub get --offline
flutter build ios --debug --simulator --no-pub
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
