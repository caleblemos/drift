#!/bin/bash
# Installs the Mac side of Drift and keeps it running while you're logged in. Run it again to update.
#   driftd             talks to the phone and sorts entries
#   drift-screentime   copies app sessions out of Apple's Screen Time files every five minutes, once you allow it
#   scripts/install-mac.sh --remove   stops and removes both. Your entries stay in ~/Library/Application Support/Drift.
set -euo pipefail
cd "$(dirname "$0")/.."
PREFIX=io.github.caleblemos
HOME_DIR="$HOME/Library/Application Support/Drift"
AGENTS="$HOME/Library/LaunchAgents"
for name in driftd drift-screentime; do launchctl bootout "gui/$UID/$PREFIX.$name" 2>/dev/null || true; done
if [ "${1:-}" = "--remove" ]; then
  rm -f "$AGENTS/$PREFIX.driftd.plist" "$AGENTS/$PREFIX.drift-screentime.plist" "$HOME_DIR/bin/driftd" "$HOME_DIR/bin/drift-screentime" "$HOME/.local/bin/driftd"
  echo "Removed. Entries are still in $HOME_DIR."
  exit 0
fi
command -v claude >/dev/null || echo "Drift sorts with Claude Code. Install it and sign in: https://claude.com/claude-code"
swift build --package-path Kit --scratch-path .build/kit -c release --product driftd 2>&1 | grep -E "error|Build" | tail -3
swift build --package-path Kit --scratch-path .build/kit -c release --product drift-screentime 2>&1 | grep -E "error|Build" | tail -3
mkdir -p "$HOME_DIR/bin" "$HOME/.local/bin" "$AGENTS"
chmod 700 "$HOME_DIR"
for name in driftd drift-screentime; do install -m 755 ".build/kit/release/$name" "$HOME_DIR/bin/$name"; done
ln -sf "$HOME_DIR/bin/driftd" "$HOME/.local/bin/driftd"
# macOS ties Full Disk Access to the signature. With a developer certificate it survives updates; without one, allow it again after each.
IDENTITY="$(security find-identity -v -p codesigning | sed -nE 's/.*\) ([0-9A-F]{40}) "Apple Development.*/\1/p' | head -1)"
codesign --force --timestamp=none --options runtime --identifier "$PREFIX.drift-screentime" --sign "${IDENTITY:--}" "$HOME_DIR/bin/drift-screentime" 2>/dev/null \
  || echo "Couldn't sign drift-screentime, so macOS may ask for access again after each update."
# name, arguments, when to run, log
agent() {
  cat > "$AGENTS/$PREFIX.$1.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$PREFIX.$1</string>
<key>ProgramArguments</key><array><string>$HOME_DIR/bin/$1</string>$2</array>
<key>RunAtLoad</key><true/>
$3
<key>StandardErrorPath</key><string>$HOME_DIR/$1.log</string>
</dict></plist>
P
  : > "$HOME_DIR/$1.log"
  # launchd can still be letting go of the old copy.
  for _ in 1 2 3 4 5; do launchctl bootstrap "gui/$UID" "$AGENTS/$PREFIX.$1.plist" 2>/dev/null && break; sleep 1; done
}
agent driftd "<string>serve</string>" "<key>KeepAlive</key><true/><key>ThrottleInterval</key><integer>10</integer>"
agent drift-screentime "" "<key>StartInterval</key><integer>300</integer><key>ProcessType</key><string>Background</string>"
for _ in $(seq 20); do grep -q Listening "$HOME_DIR/driftd.log" && { echo "driftd is running."; "$HOME_DIR/bin/driftd" screentime --quiet; exit 0; }; sleep 0.5; done
echo "driftd didn't start. See $HOME_DIR/driftd.log"; exit 1
