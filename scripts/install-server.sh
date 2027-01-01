#!/bin/bash
# Installs the sorter on your server (Ubuntu 24.04 with Tailscale and Claude Code) and keeps it running. Run it again to update.
#   drift        sorts entries. It listens on a socket that only its own user can open.
#   drift-door   stunnel in front of it, on the server's Tailscale address. Only a phone with the key gets through.
#   scripts/install-server.sh --token FILE   also hands over the token that `claude setup-token` gave you
#   scripts/install-server.sh --remove       stops and removes both. Your entries stay on the server.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/config.sh
[ -n "$SERVER" ] || { echo "Set DRIFT_SERVER in Local.xcconfig first."; exit 1; }
if [ "${1:-}" = "--remove" ]; then
  ssh "$SERVER" 'sudo systemctl disable --now drift-door drift 2>/dev/null; sudo rm -f /etc/systemd/system/drift.service /etc/systemd/system/drift-door.service; sudo systemctl daemon-reload'
  echo "Removed. Entries are still in ~$SERVER_USER/data on $SERVER."
  exit 0
fi
if [ "${1:-}" = "--token" ]; then
  ssh "$SERVER" "sudo -u $SERVER_USER -H bash -c 'umask 077; printf \"CLAUDE_CODE_OAUTH_TOKEN=%s\n\" \"\$(tr -d \"[:space:]\")\" > ~/secrets'" < "$2"
fi

ssh "$SERVER" bash -s -- "$SERVER_USER" <<'REMOTE'
set -euo pipefail
command -v tailscale >/dev/null || { echo "Install Tailscale on the server first: https://tailscale.com/download"; exit 1; }
command -v claude >/dev/null || { echo "Install Claude Code on the server first: https://claude.com/claude-code"; exit 1; }
# Nothing else on the server is upgraded or restarted for this.
dpkg -s stunnel4 libsqlite3-dev >/dev/null 2>&1 || {
  sudo NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive apt-get install -yq --no-upgrade --no-install-recommends stunnel4 libsqlite3-dev binutils gcc libstdc++-13-dev
  sudo systemctl disable --now stunnel4 2>/dev/null || true
}
id "$1" >/dev/null 2>&1 || sudo useradd --system --create-home --home-dir "/srv/$1" --shell /usr/sbin/nologin "$1"
sudo chmod 750 "$(getent passwd "$1" | cut -d: -f6)"
sudo -u "$1" -H bash -euo pipefail <<'AS'
mkdir -p ~/src ~/bin ~/toolchain && mkdir -p -m 700 ~/data && cd ~/toolchain
V=swift-6.3.3-RELEASE
[ -x "$V/usr/bin/swift" ] && exit 0
echo "Fetching the Swift compiler, about 1 GB, once."
[ "$(uname -m)" = aarch64 ] && ARCH=-aarch64 || ARCH=
FILE="$V-ubuntu24.04$ARCH.tar.gz" FROM="https://download.swift.org/swift-6.3.3-release/ubuntu2404$ARCH/$V"
curl -fsSLO "$FROM/$FILE" -fsSLO "$FROM/$FILE.sig"
curl -fsSL https://swift.org/keys/all-keys.asc -o keys.asc
export GNUPGHOME="$PWD/gnupg"; mkdir -p -m 700 gnupg
gpg -q --import keys.asc 2>/dev/null || true
gpg --verify "$FILE.sig" "$FILE" 2>/dev/null || { echo "The compiler's signature doesn't match, so nothing was installed."; exit 1; }
mkdir -p "$V" && tar xzf "$FILE" -C "$V" --strip-components=1 && rm "$FILE"
AS
REMOTE

ROOT="$(ssh "$SERVER" getent passwd "$SERVER_USER" | cut -d: -f6)"
rsync -a --delete --exclude .build --exclude .swiftpm --rsync-path="sudo -u $SERVER_USER rsync" Kit/ "$SERVER:$ROOT/src/Kit/"

ssh "$SERVER" bash -s -- "$SERVER_USER" "$ROOT" "$SERVER_PORT" <<'REMOTE'
set -euo pipefail
ME="$1" ROOT="$2" PORT="$3" ADDRESS="$(tailscale ip -4 | head -1)"
as() { sudo -u "$ME" -H "$@"; }
# Kept small, so whatever else the server does carries on.
sudo systemd-run --quiet --pipe --wait --uid="$ME" --gid="$ME" -p WorkingDirectory="$ROOT" -p CPUQuota=400% -p MemoryMax=6G -p Nice=10 -E HOME="$ROOT" \
  "$ROOT/toolchain/swift-6.3.3-RELEASE/usr/bin/swift" build --package-path src/Kit --scratch-path build -c release --static-swift-stdlib --product driftd 2>&1 \
  | grep -E "error|Compiling|Build complete" | tail -3
as test -f "$ROOT/build/release/driftd"
as tee "$ROOT/settings" >/dev/null <<S
DRIFT_HOME=$ROOT/data
DRIFT_SOCKET=/run/drift/door
DRIFT_HOST=$ADDRESS
DRIFT_PORT=$PORT
LANG=en_US.UTF-8
S
as bash -c "umask 077; touch ~/secrets; set -a; . ~/settings; ~/build/release/driftd lock > ~/data/lock"
as tee "$ROOT/door.conf" >/dev/null <<S
foreground = yes
pid =
debug = warning
[drift]
accept = $ADDRESS:$PORT
connect = /run/drift/door
sslVersion = TLSv1.2
ciphers = PSK-AES128-GCM-SHA256
PSKsecrets = $ROOT/data/lock
S
sudo tee /etc/systemd/system/drift.service >/dev/null <<S
[Unit]
Description=Drift, sorts what the phone says
After=network-online.target
Wants=network-online.target
[Service]
User=$ME
Group=$ME
EnvironmentFile=$ROOT/settings
EnvironmentFile=-$ROOT/secrets
ExecStart=$ROOT/bin/driftd serve
Restart=always
RestartSec=5
RuntimeDirectory=drift
RuntimeDirectoryMode=0700
UMask=0077
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
ReadWritePaths=$ROOT
MemoryMax=1G
CPUQuota=200%
[Install]
WantedBy=multi-user.target
S
sudo tee /etc/systemd/system/drift-door.service >/dev/null <<S
[Unit]
Description=Drift's encrypted way in, over Tailscale
After=tailscaled.service drift.service
# Tailscale can take a while to hand out its address after a restart.
StartLimitIntervalSec=0
[Service]
User=$ME
Group=$ME
ExecStart=/usr/bin/stunnel4 $ROOT/door.conf
Restart=always
RestartSec=5
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
MemoryMax=128M
[Install]
WantedBy=multi-user.target
S
sudo systemctl daemon-reload
sudo systemctl enable -q drift drift-door
ready() { for _ in $(seq 20); do sudo test -S /run/drift/door && ss -Hltn "src $ADDRESS:$PORT" | grep -q . && systemctl is-active -q drift drift-door && return 0; sleep 0.5; done; return 1; }
as bash -c '[ ! -f ~/bin/driftd ] || cp -p ~/bin/driftd ~/bin/driftd.previous; install -m 755 ~/build/release/driftd ~/bin/driftd.new && mv ~/bin/driftd.new ~/bin/driftd'
sudo systemctl restart drift drift-door
if ready; then echo "Drift is running at $ADDRESS:$PORT."
elif as test -f "$ROOT/bin/driftd.previous"; then
  as cp -p "$ROOT/bin/driftd.previous" "$ROOT/bin/driftd"; sudo systemctl restart drift
  echo "The new version didn't answer, so the one before is back. See: journalctl -u drift -u drift-door"; exit 1
else echo "Drift didn't answer. See: journalctl -u drift -u drift-door"; exit 1; fi
as grep -q TOKEN "$ROOT/secrets" || echo "It can't sort yet. Run claude setup-token, save the token in a file, then: scripts/install-server.sh --token FILE"
REMOTE
