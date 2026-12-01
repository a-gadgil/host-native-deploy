#!/usr/bin/env bash
set -euo pipefail

VERSION="${1:-v1.0.0}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

echo "==> [1/4] Building Go ingestion binary ($VERSION)..."
cd "$PROJECT_DIR/go-ingest"
CGO_ENABLED=0 go build -ldflags="-s -w" -o telemetry-go-ingest ./cmd/server

GO_REL="/opt/telemetry-stream-pipeline/go-ingest/releases/$VERSION"
PY_REL="/opt/telemetry-stream-pipeline/python-worker/releases/$VERSION"
NODE_REL="/opt/telemetry-stream-pipeline/node-api/releases/$VERSION"

sudo rm -rf "$GO_REL" "$PY_REL" "$NODE_REL"
sudo mkdir -p "$GO_REL" "$PY_REL" "$NODE_REL"

sudo install -m 0755 -o polyglot-go -g polyglot-go "$PROJECT_DIR/go-ingest/telemetry-go-ingest" "$GO_REL/telemetry-go-ingest"

echo "==> [2/4] Packaging immutable Python worker release & virtualenv ($VERSION)..."
sudo cp -r "$PROJECT_DIR/python-worker/worker" "$PY_REL/worker"
sudo cp "$PROJECT_DIR/python-worker/requirements.txt" "$PY_REL/requirements.txt"
sudo python3 -m venv "$PY_REL/.venv"
sudo "$PY_REL/.venv/bin/pip" install -r "$PY_REL/requirements.txt" -q
sudo chown -R polyglot-python:polyglot-python "$PY_REL"

echo "==> [3/4] Packaging immutable Node.js release & flipping atomic symlinks ($VERSION)..."
sudo cp -r "$PROJECT_DIR/node-api/src" "$NODE_REL/src"
sudo cp "$PROJECT_DIR/node-api/package.json" "$NODE_REL/package.json"
if [ -f "$PROJECT_DIR/node-api/package-lock.json" ]; then
  sudo cp "$PROJECT_DIR/node-api/package-lock.json" "$NODE_REL/package-lock.json"
fi
sudo npm --prefix "$NODE_REL" install --omit=dev --no-fund --no-audit --silent
sudo chown -R polyglot-node:polyglot-node "$NODE_REL"

for comp in go-ingest python-worker node-api; do
  rel="/opt/telemetry-stream-pipeline/${comp}/releases/$VERSION"
  cur="/opt/telemetry-stream-pipeline/${comp}/current"
  sudo ln -sfn "$rel" "${cur}_tmp"
  sudo mv -Tf "${cur}_tmp" "$cur"
done

echo "==> [4/4] Restarting systemd units & verifying health..."
sudo systemctl restart telemetry-go-ingest telemetry-python-worker telemetry-node-api
sleep 2

curl -fsS http://127.0.0.1/healthz && echo
curl -fsS http://127.0.0.1/api/v1/go/readyz && echo
curl -fsS http://127.0.0.1/api/v1/node/readyz && echo
echo "Deployed release $VERSION successfully."
