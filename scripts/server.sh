#!/bin/bash
# Runs driftd on your server: scripts/server.sh report, report week, pair.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/config.sh
[ -n "$SERVER" ] || { echo "Set DRIFT_SERVER in Local.xcconfig first."; exit 1; }
# Quoted once more for the shell at the other end.
ssh "$SERVER" "sudo -u $SERVER_USER -H bash -c 'set -a; . ~/settings; exec ~/bin/driftd \"\$@\"' driftd $(printf '%q ' "$@")"
