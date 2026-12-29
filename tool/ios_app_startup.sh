#!/bin/bash
# Run after the iOS build and patch scripts on a fresh macOS CI host.
set -euo pipefail

flutter build ios --debug --simulator --config-only --no-pub \
  --target=lib/main.dart --dart-define-from-file=pili_release.json

device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print(next(d["udid"] for runtime in sorted(devices, reverse=True)
           if ".iOS-" in runtime for d in devices[runtime]
           if d["name"].startswith("iPhone") and d["state"] == "Shutdown"))
')

# Xcode shuts down devices it boots before we can inspect the app's logs.
# Own this simulator's lifetime until both XCTest and the log check finish.
xcrun simctl bootstatus "$device" -b
trap 'xcrun simctl shutdown "$device" || true' EXIT
bundle=com.example.piliplus
if xcrun simctl get_app_container "$device" "$bundle" data >/dev/null 2>&1; then
  echo "Expected a fresh simulator without a previous PiliPlus installation." >&2
  exit 1
fi

# Disable parallel clones so both processes and the log share one container.
results=$(mktemp -d "${RUNNER_TEMP:-$TMPDIR}/startup.XXXXXX")/Runner.xcresult
xcodebuild test -workspace ios/Runner.xcworkspace -scheme Runner \
  -configuration Debug -destination "platform=iOS Simulator,id=$device" \
  -parallel-testing-enabled NO -only-testing:RunnerUITests/StartupTests \
  -resultBundlePath "$results"

# A green build with zero tests must not pass this check.
xcrun xcresulttool get test-results summary --path "$results" | python3 -c '
import json, sys
summary = json.load(sys.stdin)
if summary["passedTests"] != 1 or summary["failedTests"] != 0:
    sys.exit("Expected the Runner cold-launch test to pass")
'
container=$(xcrun simctl get_app_container "$device" "$bundle" data)
test -f "$container/Documents/.pili_logs.json" || {
  echo "The default startup path did not initialize the app log." >&2
  exit 1
}
echo "Runner reached home on both launches with logging enabled."
