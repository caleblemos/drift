#!/bin/bash
# Records the island through a day into docs/drift.gif. Needs ffmpeg.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/config.sh
DEVICE="${DEVICE:-Drift Island}"
scripts/sim.sh now >/dev/null
xcrun simctl terminate "$DEVICE" "$ID" 2>/dev/null || true
xcrun simctl io "$DEVICE" recordVideo --codec h264 --force .build/film.mov 2>/dev/null &
sleep 1.5
SIMCTL_CHILD_DRIFT_DEMO=1 SIMCTL_CHILD_DRIFT_SCREEN=film xcrun simctl launch "$DEVICE" "$ID" >/dev/null
sleep 20
kill -INT %1; wait %1 || true
ffmpeg -y -loglevel error -sseof -18.8 -t 17.6 -i .build/film.mov \
  -vf "fps=10,scale=300:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=200:stats_mode=full[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" docs/drift.gif
ls -lh docs/drift.gif
