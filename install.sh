#!/bin/bash
set -euo pipefail

release_uri="$1"
checksum="$2"
node_version=v24.22.3
codex_version=0.175.0

install -d -m 0755 /opt/margin/releases /opt/margin/node /opt/margin-tools
if ! id margin &>/dev/null; then
  useradd --system --create-home --home-dir /var/lib/margin --shell /bin/bash margin
fi
install -d -o margin -g margin -m 0700 /var/lib/margin/study /var/lib/margin/codex

if [[ ! -e /var/swap-margin ]]; then
  fallocate -l 2G /var/swap-margin
  chmod 600 /var/swap-margin
  mkswap /var/swap-margin
  printf '/var/swap-margin none swap sw 0 0\n' >> /etc/fstab
fi
swapon --all

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
cd "$scratch"
if ! command -v xz >/dev/null; then dnf install -y xz; fi
node_artifact="node-$node_version-linux-arm64.tar.xz"
if [[ ! -x /opt/margin/node/bin/node ]]; then
  curl -fsSLO "https://nodejs.org/dist/$node_version/$node_artifact"
  curl -fsSLO "https://nodejs.org/dist/$node_version/SHASUMS256.txt"
  awk -v artifact="$node_artifact" '$2 == artifact' SHASUMS256.txt | sha256sum -c -
  tar -xJf "$node_artifact" --strip-components=1 -C /opt/margin/node
fi
export PATH="/opt/margin/node/bin:/opt/margin-tools/bin:$PATH"
if [[ ! -x /opt/margin-tools/bin/pnpm || ! -x /opt/margin-tools/bin/codex ]]; then
  npm install --global --prefix /opt/margin-tools pnpm@11.25.0 "@openai/codex@$codex_version"
fi

aws s3 cp "$release_uri" margin-source.tgz --only-show-errors
echo "$checksum  margin-source.tgz" | sha256sum -c -
release_dir="/opt/margin/releases/${checksum:0:16}"
install -d -m 0755 "$release_dir"
tar --no-xattrs --warning=no-unknown-keyword -xzf margin-source.tgz -C "$release_dir"
chown -R margin:margin "$release_dir"
cd "$release_dir"
runuser -u margin -- env PATH="$PATH" NEXT_TELEMETRY_DISABLED=1 NODE_OPTIONS=--max-old-space-size=1900 bash -c 'pnpm install --frozen-lockfile && node scripts/prepare.mjs && node node_modules/next/dist/bin/next build --webpack'
ln -sfn "$release_dir" /opt/margin/current

cat >/etc/systemd/system/margin.service <<'EOF'
[Unit]
Description=Margin whiteboard tutor
After=network-online.target
Wants=network-online.target
[Service]
User=margin
Group=margin
WorkingDirectory=/opt/margin/current
Environment=HOME=/var/lib/margin
Environment=CODEX_HOME=/var/lib/margin/codex
Environment=CODEX_BIN=/opt/margin-tools/bin/codex
Environment=PATH=/opt/margin/node/bin:/opt/margin-tools/bin:/usr/bin:/bin
Environment=MARGIN_DATA_DIR=/var/lib/margin/study
Environment=NEXT_TELEMETRY_DISABLED=1
ExecStart=/opt/margin/node/bin/node node_modules/next/dist/bin/next start -H 127.0.0.1 -p 4317
Restart=on-failure
NoNewPrivileges=true
PrivateTmp=true
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable margin.service
systemctl restart margin.service
for retry in {1..25}; do
  if curl -fsS http://127.0.0.1:4317/api/tutor/health; then exit 0; fi
  sleep 2
done
systemctl status margin --no-pager
exit 1
