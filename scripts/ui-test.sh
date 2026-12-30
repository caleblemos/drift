#!/bin/bash
# Runs the UI tests on a fresh install in the simulator, against a throwaway driftd and real Claude.
# Screenshots land in .build/ui. Touches no real data.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/config.sh
DEVICE="${DEVICE:-Drift Island}"
# Its own simulator, so other work on this Mac isn't disturbed.
xcrun simctl list devices available | grep -q "$DEVICE (" || xcrun simctl create "$DEVICE" "iPhone 17 Pro" >/dev/null
export DRIFT_HOME="$(mktemp -d)" DRIFT_PORT=4892
swift build --package-path Kit --scratch-path .build/kit --product driftd 2>&1 | grep -E "error:" && exit 1
.build/kit/debug/driftd serve 2> "$DRIFT_HOME/log" &
trap 'kill %1 2>/dev/null; cat "$DRIFT_HOME/log"; rm -rf "$DRIFT_HOME"' EXIT
until grep -q Listening "$DRIFT_HOME/log"; do sleep 0.1; done
LINK="$(.build/kit/debug/driftd pair --link | sed -E 's/&host=[^&]*//g')&host=127.0.0.1"
DRIFT_LOCK=NO xcodegen generate -q
xcrun simctl bootstatus "$DEVICE" -b >/dev/null
xcrun simctl uninstall "$DEVICE" "$ID" 2>/dev/null || true
rm -rf .build/ui .build/ui.xcresult
TEST_RUNNER_DRIFT_LINK="$LINK" xcodebuild test -project Drift.xcodeproj -scheme Drift -destination "platform=iOS Simulator,name=$DEVICE" \
  -derivedDataPath .build/app -resultBundlePath .build/ui.xcresult 2>&1 \
  | grep -E "error:|Test Case.*(passed|failed)|TEST (SUCC|FAIL)" || true
xcrun xcresulttool export attachments --path .build/ui.xcresult --output-path .build/ui >/dev/null
# Named copies of the pictures the tests keep.
jq -r '.[].attachments[] | [.exportedFileName, (.suggestedHumanReadableName | split("_")[0])] | @tsv' .build/ui/manifest.json \
  | while IFS=$'\t' read -r file name; do [[ $file == *.png ]] && cp ".build/ui/$file" ".build/ui/$name.png"; done
DAY="$(date -v-4H +%F)"
cat "$DRIFT_HOME/days/$DAY.md"
