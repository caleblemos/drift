#!/bin/bash
# Builds Drift for the paired iPhone, installs it and pairs it with your server. Unlock the phone first.
set -euo pipefail
cd "$(dirname "$0")/.."
DEVICE="${1:-$(xcrun devicectl list devices 2>/dev/null | awk '/available \(paired\)|connected/ && /iPhone/ {for (i=1;i<=NF;i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F-]+$/) {print $i; exit}}')}"
source scripts/config.sh
[ -n "$TEAM" ] || { echo "Set your signing team first: cp Local.example.xcconfig Local.xcconfig, then fill it in."; exit 1; }
[ -n "$DEVICE" ] || { echo "No paired iPhone in reach. Unlock it and put it on the same Wi-Fi."; exit 1; }
# iOS only allows the app lock with profiles that Xcode makes once it is signed in to a paid team.
if [ -z "${DRIFT_LOCK:-}" ]; then
  if defaults read com.apple.dt.Xcode DVTDeveloperAccountManagerAppleIDLists 2>/dev/null | grep -Eq '(username|identifier) = ' \
    || grep -lqa "$ID.monitor" ~/Library/Developer/Xcode/UserData/Provisioning\ Profiles/*.mobileprovision 2>/dev/null; then
    export DRIFT_LOCK=YES
  else
    export DRIFT_LOCK=NO
    echo "Xcode isn't signed in, so this build has NO app lock. Xcode > Settings > Accounts > + (a paid Apple Developer team), then run this again."
  fi
fi
xcodegen generate -q
rm -rf .build/phone/Build/Products/Release-iphoneos/Drift.app
xcodebuild -project Drift.xcodeproj -scheme Drift -configuration Release -destination 'generic/platform=iOS' -derivedDataPath .build/phone \
  -allowProvisioningUpdates CURRENT_PROJECT_VERSION="$(date +%Y%m%d.%H%M)" build -quiet 2>&1 | grep -E "error:|provision" || true
APP=.build/phone/Build/Products/Release-iphoneos/Drift.app
codesign --verify --strict "$APP" || { echo "Build or signing failed."; exit 1; }
if [ "$DRIFT_LOCK" = YES ]; then
  codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q family-controls || { echo "The build is missing the app lock permission."; exit 1; }
fi
xcrun devicectl device install app --device "$DEVICE" "$APP" | grep -E "installed|bundleID|ERROR" || true
if LINK="$([ -n "$SERVER" ] && scripts/server.sh pair)"; then
  xcrun devicectl device process launch --terminate-existing --device "$DEVICE" --payload-url "$LINK" "$ID" >/dev/null \
    && echo "Installed, opened and paired with $SERVER." || echo "Installed, but it couldn't be opened to pair. Unlock the phone and run this again."
else
  echo "Installed. Run scripts/install-server.sh, then this again to pair."
fi
