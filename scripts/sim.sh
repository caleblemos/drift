#!/bin/bash
# Builds Drift for the simulator and saves screenshots of made-up data to .build/shots.
#   scripts/sim.sh [screen ...]     screens: now locked listen focus result sorting day yesterday stats reveal0-4 live setup1; stats:focus scrolls to a card
# The simulator can't lock apps, so this builds without the lock's extensions.
# Env: MOOD=dawn|day|dusk|night, SKY=clear|partly|overcast|rain|snow|storm, SUN=0..1, TIDE=0..1, TILT=radians, THINGS=0-6, LOOK=light|dark, DEVICE (name or UDID), SKIP_BUILD=1
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/config.sh
DEVICE="${DEVICE:-Drift Island}"
# Its own simulator, so other work on this Mac isn't disturbed.
xcrun simctl list devices available | grep -q "$DEVICE (" || xcrun simctl create "$DEVICE" "iPhone 17 Pro" >/dev/null
if [ -z "${SKIP_BUILD:-}" ]; then
  DRIFT_LOCK=NO xcodegen generate -q
  xcodebuild -project Drift.xcodeproj -scheme Drift -configuration Debug -destination "platform=iOS Simulator,name=$DEVICE" \
    -derivedDataPath .build/app build -quiet 2>&1 | grep -E "error:|warning:.*App/Sources" && [ "${PIPESTATUS[0]}" -ne 0 ] && exit 1
fi
xcrun simctl bootstatus "$DEVICE" -b >/dev/null
xcrun simctl status_bar "$DEVICE" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$DEVICE" .build/app/Build/Products/Debug-iphonesimulator/Drift.app
xcrun simctl ui "$DEVICE" appearance "${LOOK:-light}"
mkdir -p .build/shots
for shot in "${@:-now}"; do
  xcrun simctl terminate "$DEVICE" "$ID" 2>/dev/null || true
  SIMCTL_CHILD_DRIFT_DEMO=1 SIMCTL_CHILD_DRIFT_SCREEN="${shot%%:*}" SIMCTL_CHILD_DRIFT_SCROLL="$([[ $shot == *:* ]] && echo "${shot##*:}")" \
    SIMCTL_CHILD_DRIFT_MOOD="${MOOD:-day}" SIMCTL_CHILD_DRIFT_SKY="${SKY:-}" SIMCTL_CHILD_DRIFT_SUN="${SUN:-}" SIMCTL_CHILD_DRIFT_TIDE="${TIDE:-}" SIMCTL_CHILD_DRIFT_TILT="${TILT:-}" SIMCTL_CHILD_DRIFT_THINGS="${THINGS:-}" xcrun simctl launch "$DEVICE" "$ID" >/dev/null
  sleep "${WAIT:-3}"
  xcrun simctl io "$DEVICE" screenshot ".build/shots/${shot/:/-}-${MOOD:-day}${SKY:+-$SKY}.png" >/dev/null 2>&1
  echo ".build/shots/${shot/:/-}-${MOOD:-day}${SKY:+-$SKY}.png"
done
