#!/bin/bash
# Sends made-up spoken entries to a throwaway driftd and prints what Claude sorted them into. Touches no real data.
set -euo pipefail
cd "$(dirname "$0")/../Kit"
export DRIFT_LIVE_HOME="$(mktemp -d)" DRIFT_PORT="${DRIFT_PORT:-4891}"
swift build --build-tests --scratch-path ../.build/kit 2>&1 | grep -E "error:|warning: unre" || true
DRIFT_HOME="$DRIFT_LIVE_HOME" ../.build/kit/debug/driftd serve 2> "$DRIFT_LIVE_HOME/log" &
trap 'kill %1 2>/dev/null; cat "$DRIFT_LIVE_HOME/log"; rm -rf "$DRIFT_LIVE_HOME"' EXIT
until grep -q Listening "$DRIFT_LIVE_HOME/log"; do sleep 0.1; done
swift test --skip-build --scratch-path ../.build/kit --filter Live 2>&1 | grep -vE "^(Test Suite|\s+Executed|↳|◇)"
DRIFT_HOME="$DRIFT_LIVE_HOME" ../.build/kit/debug/driftd report "$(date -v-1d +%F)"
