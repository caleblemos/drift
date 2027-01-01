# Your settings, read the way Xcode reads them. Sourced by the other scripts.
[ -f Local.xcconfig ] && LOCAL=Local.xcconfig || LOCAL=
setting() { cat Config.xcconfig $LOCAL | sed -nE "s/^$1 *= *([^ ]*).*/\1/p" | tail -1; }
ID="$(setting DRIFT_ID)"
TEAM="$(setting DEVELOPMENT_TEAM)"
SERVER="$(setting DRIFT_SERVER)"
SERVER_USER="$(setting DRIFT_SERVER_USER)"
SERVER_PORT="$(setting DRIFT_SERVER_PORT)"
