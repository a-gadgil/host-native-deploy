#!/usr/bin/env bash
set -euo pipefail

TARBALL="${1:?Usage: $0 <path-to-tarball.tar.gz>}"
PKG_BASENAME="$(basename "$TARBALL" .tar.gz)"
RELEASE_DIR="/opt/urban-api/releases/${PKG_BASENAME}"

# 1. Extract release into immutable versioned directory
sudo mkdir -p "$RELEASE_DIR"
sudo tar -xzf "$TARBALL" -C "$RELEASE_DIR" --strip-components=1
sudo chown -R urban:urban "$RELEASE_DIR"
sudo chmod 755 "$RELEASE_DIR/urban-api"

# 2. Atomic symlink switch
sudo ln -sfn "$RELEASE_DIR" /opt/urban-api/current
sudo chown -h urban:urban /opt/urban-api/current

# 3. Install systemd unit & Caddy config
sudo cp "$RELEASE_DIR/urban-api.service" /etc/systemd/system/urban-api.service
sudo cp "$RELEASE_DIR/Caddyfile" /etc/caddy/Caddyfile

# 4. Reload systemd, restart API, and reload Caddy cleanly
sudo systemctl daemon-reload
sudo systemctl enable --now urban-api.service
sudo systemctl restart urban-api.service
sudo systemctl enable --now caddy.service
sudo systemctl reload caddy.service
