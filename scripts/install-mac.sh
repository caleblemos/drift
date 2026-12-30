#!/bin/bash
# Installs driftd, the Mac side of Drift, and keeps it running while you're logged in. Run it again to update.
#   scripts/install-mac.sh --remove   stops and removes the service. Your entries stay in ~/Library/Application Support/Drift.
set -euo pipefail
cd "$(dirname "$0")/.."
LABEL=io.github.caleblemos.driftd
HOME_DIR="$HOME/Library/Application Support/Drift"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
launchctl bootout "gui/$UID/$LABEL" 2>/dev/null || true
if [ "${1:-}" = "--remove" ]; then
  rm -f "$PLIST" "$HOME_DIR/bin/driftd" "$HOME/.local/bin/driftd"
  echo "Removed. Entries are still in $HOME_DIR."
  exit 0
fi
command -v claude >/dev/null || echo "Drift sorts with Claude Code. Install it and sign in: https://claude.com/claude-code"
swift build --package-path Kit --scratch-path .build/kit -c release --product driftd 2>&1 | grep -E "error|Compiling|Build" | tail -3
mkdir -p "$HOME_DIR/bin" "$HOME/.local/bin"
chmod 700 "$HOME_DIR"
install -m 755 .build/kit/release/driftd "$HOME_DIR/bin/driftd"
ln -sf "$HOME_DIR/bin/driftd" "$HOME/.local/bin/driftd"
cat > "$PLIST" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$LABEL</string>
<key>ProgramArguments</key><array><string>$HOME_DIR/bin/driftd</string><string>serve</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><true/>
<key>ThrottleInterval</key><integer>10</integer>
<key>StandardErrorPath</key><string>$HOME_DIR/driftd.log</string>
</dict></plist>
P
: > "$HOME_DIR/driftd.log"
# launchd can still be letting go of the old copy.
for _ in 1 2 3 4 5; do launchctl bootstrap "gui/$UID" "$PLIST" 2>/dev/null && break; sleep 1; done
for _ in $(seq 20); do grep -q Listening "$HOME_DIR/driftd.log" && { echo "driftd is running."; exit 0; }; sleep 0.5; done
echo "driftd didn't start. See $HOME_DIR/driftd.log"; exit 1
