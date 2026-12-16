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
if [[ $# -lt 2 ]]; then
    echo "Usage: $0 <release_id> <path_to_tarball>"
    exit 1
fi

RELEASE_ID="$1"
TARBALL="$2"
BASE_DIR="/opt/ride-hailing"
RELEASE_DIR="${BASE_DIR}/releases/${RELEASE_ID}"

echo "[1/5] Extracting ${TARBALL} into ${RELEASE_DIR}..."
sudo mkdir -p "${RELEASE_DIR}"
sudo tar -xzf "${TARBALL}" -C "${RELEASE_DIR}"

echo "[2/5] Building isolated virtualenv inside release directory..."
sudo python3 -m venv "${RELEASE_DIR}/venv"
sudo "${RELEASE_DIR}/venv/bin/pip" install --quiet --upgrade pip
sudo "${RELEASE_DIR}/venv/bin/pip" install --quiet -r "${RELEASE_DIR}/requirements.txt"

echo "[3/5] Setting immutable ownership (root:ride-app, 0750)..."
sudo chown -R root:ride-app "${RELEASE_DIR}"
sudo chmod -R u=rwX,g=rX,o= "${RELEASE_DIR}"

echo "[4/5] Performing atomic symlink switch -> ${RELEASE_DIR}..."
sudo ln -sfn "${RELEASE_DIR}" "${BASE_DIR}/current"

echo "[5/5] Restarting systemd services..."
sudo systemctl restart fare-engine.service trip-api.service dispatch-worker.service
echo "Deployment of ${RELEASE_ID} complete."
