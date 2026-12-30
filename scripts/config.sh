# The app's ID and signing team, read the way Xcode reads them. Sourced by the other scripts.
[ -f Local.xcconfig ] && LOCAL=Local.xcconfig || LOCAL=
setting() { cat Config.xcconfig $LOCAL | sed -nE "s/^$1 *= *([^ ]*).*/\1/p" | tail -1; }
ID="$(setting DRIFT_ID)"
TEAM="$(setting DEVELOPMENT_TEAM)"
