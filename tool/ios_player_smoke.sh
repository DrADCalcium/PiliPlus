#!/bin/bash
# Use the app's resolved player packages without unrelated device-only pods.
set -euo pipefail
root=$PWD
RUNNER_TEMP=${RUNNER_TEMP:-$(mktemp -d)}
mkdir -p "$RUNNER_TEMP"
host=$(mktemp -d "$RUNNER_TEMP/player.XXXXXX")
flutter create --no-pub --empty --platforms=ios --project-name player_smoke "$host"
cp tool/ios_player_smoke.dart "$host/lib/main.dart"
cp ios/Podfile "$host/ios/Podfile"
cp pubspec.lock "$host/"
python3 - "$host" <<'PY'
import json, pathlib, sys, urllib.parse
config = pathlib.Path(".dart_tool/package_config.json").resolve()
packages = {p["name"]: p["rootUri"] for p in json.loads(config.read_text())["packages"]}
deps = {"flutter": {"sdk": "flutter"}}
for name in ["media_kit", "media_kit_video", "media_kit_native_event_loop", "media_kit_libs_ios_video", "path_provider"]:
    uri = urllib.parse.urljoin(config.as_uri(), packages[name])
    deps[name] = {"path": urllib.parse.unquote(urllib.parse.urlparse(uri).path)}
spec = {"name": "player_smoke", "publish_to": "none", "environment": {"sdk": "^3.10.0"},
        "dependencies": deps, "dependency_overrides": {"media_kit": deps["media_kit"]}}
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
sampler_pid=
cleanup() {
  if [[ -n $sampler_pid ]]; then
    kill "$sampler_pid" 2>/dev/null || true
    wait "$sampler_pid" 2>/dev/null || true
  fi
  xcrun simctl shutdown "$device" 2>/dev/null || true
}
trap cleanup EXIT
xcrun simctl bootstatus "$device" -b
app=build/ios/iphonesimulator/Runner.app
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
xcrun simctl install "$device" "$app"
container=$(xcrun simctl get_app_container "$device" "$bundle" data)
mkdir -p "$container/Documents"
cp "$root/test/fixtures/ios/sdr.mp4" "$container/Documents/sdr.mp4"
rm -f "$container/Documents/playback.log"
rm -f "$container/Documents/measurement-window.txt"
launch_output=$(xcrun simctl launch --stdout="$RUNNER_TEMP/player.stdout" --stderr="$RUNNER_TEMP/player.stderr" "$device" "$bundle")
printf '%s\n' "$launch_output"
pid=${launch_output##*: }
if [[ ! $pid =~ ^[0-9]+$ ]]; then
  echo "Could not determine the Simulator app PID" >&2
  exit 1
fi
samples="$RUNNER_TEMP/player-resource-samples.csv"
python3 - "$pid" "$samples" <<'PY' &
import csv, subprocess, sys, time

pid, path = sys.argv[1], sys.argv[2]
with open(path, "w", newline="") as file:
    writer = csv.writer(file)
    writer.writerow(["wall_seconds", "interval_start_wall", "monotonic_seconds", "cpu_seconds", "cpu_percent_interval", "rss_kib"])
    previous_time = previous_cpu = previous_wall = None
    while True:
        result = subprocess.run(
            ["ps", "-p", pid, "-o", "time=,rss="],
            check=False, capture_output=True, text=True,
        )
        fields = result.stdout.split()
        if result.returncode or len(fields) < 2:
            break
        cpu_time = fields[0]
        day_prefix, _, clock = cpu_time.partition("-")
        days = int(day_prefix) if clock else 0
        if not clock:
            clock = day_prefix
        parts = clock.split(":")
        if len(parts) == 3:
            cpu_seconds = days * 86400 + int(parts[0]) * 3600 + int(parts[1]) * 60 + float(parts[2])
        else:
            cpu_seconds = days * 86400 + int(parts[0]) * 60 + float(parts[1])
        now = time.monotonic()
        wall_now = time.time()
        rate = ""
        interval_start_wall = ""
        if previous_time is not None and now > previous_time:
            rate = max(0.0, cpu_seconds - previous_cpu) / (now - previous_time) * 100
            interval_start_wall = f"{previous_wall:.3f}"
        writer.writerow([f"{wall_now:.3f}", interval_start_wall, f"{now:.3f}", f"{cpu_seconds:.2f}", f"{rate:.2f}" if rate != "" else "", fields[1]])
        file.flush()
        previous_time, previous_cpu, previous_wall = now, cpu_seconds, wall_now
        time.sleep(1)
PY
sampler_pid=$!
for ((i = 0; i < 50; i++)); do
  [[ -f $samples ]] && break
  sleep 0.1
done
log="$container/Documents/playback.log"
for ((i = 0; i < 120; i++)); do
  if [[ -f $log ]]; then
    if grep -qx PASS "$log"; then break; fi
    if grep -q '^FAIL' "$log"; then break; fi
  fi
  sleep 1
done
kill "$sampler_pid" 2>/dev/null || true
wait "$sampler_pid" 2>/dev/null || true
sampler_pid=
window="$container/Documents/measurement-window.txt"
python3 - "$samples" "$window" <<'PY'
import csv, statistics, sys

with open(sys.argv[1], newline="") as file:
    rows = list(csv.DictReader(file))
markers = {}
with open(sys.argv[2]) as file:
    for line in file:
        name, value = line.strip().split("=", 1)
        markers[name] = int(value) / 1000
window_rows = [
    row for row in rows
    if row["interval_start_wall"]
    and markers["start"] <= float(row["interval_start_wall"])
    and float(row["wall_seconds"]) <= markers["end"]
]
cpu = [float(row["cpu_percent_interval"]) for row in window_rows if row["cpu_percent_interval"]]
rss = [int(row["rss_kib"]) / 1024 for row in window_rows]
print(f"Resource samples: {len(rows)}; file: {sys.argv[1]}")
if cpu:
    print(f"Playback-window CPU: mean {statistics.mean(cpu):.1f}%, peak {max(cpu):.1f}% ({len(cpu)} intervals)")
if rss:
    print(f"Playback-window RSS: mean {statistics.mean(rss):.1f} MiB, peak {max(rss):.1f} MiB")
if len(cpu) < 10:
    raise SystemExit("Too few CPU samples in the playback measurement window")
PY
if grep -qx PASS "$log"; then cat "$log"; exit 0; fi
tail -n 100 "$log" "$RUNNER_TEMP/player.stdout" "$RUNNER_TEMP/player.stderr" || true
exit 1
