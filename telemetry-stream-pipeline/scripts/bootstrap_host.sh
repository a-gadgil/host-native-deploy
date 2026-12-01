#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

for svc_user in polyglot-go polyglot-python polyglot-node; do
  if ! id -u "$svc_user" >/dev/null 2>&1; then
    sudo useradd --system --no-create-home --shell /usr/sbin/nologin "$svc_user"
  fi
done

sudo mkdir -p /opt/telemetry-stream-pipeline/go-ingest/releases \
              /opt/telemetry-stream-pipeline/python-worker/releases \
              /opt/telemetry-stream-pipeline/node-api/releases \
              /etc/telemetry-stream-pipeline

sudo chown -R polyglot-go:polyglot-go /opt/telemetry-stream-pipeline/go-ingest
sudo chown -R polyglot-python:polyglot-python /opt/telemetry-stream-pipeline/python-worker
sudo chown -R polyglot-node:polyglot-node /opt/telemetry-stream-pipeline/node-api
sudo chmod 0750 /etc/telemetry-stream-pipeline

declare -A ENV_OWNERS=(
  ["go-ingest"]="polyglot-go"
  ["python-worker"]="polyglot-python"
  ["node-api"]="polyglot-node"
)

for comp in "${!ENV_OWNERS[@]}"; do
  owner="${ENV_OWNERS[$comp]}"
  target="/etc/telemetry-stream-pipeline/${comp}.env"
  if [ ! -f "$target" ]; then
    sudo cp "$PROJECT_DIR/infra/env/${comp}.env.example" "$target"
  fi
  sudo chown "root:${owner}" "$target"
  sudo chmod 0640 "$target"
done

sudo cp "$PROJECT_DIR/infra/systemd/telemetry-go-ingest.service" /etc/systemd/system/
sudo cp "$PROJECT_DIR/infra/systemd/telemetry-python-worker.service" /etc/systemd/system/
sudo cp "$PROJECT_DIR/infra/systemd/telemetry-node-api.service" /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable telemetry-go-ingest telemetry-python-worker telemetry-node-api

sudo systemctl disable --now nginx 2>/dev/null || true
sudo cp "$PROJECT_DIR/infra/caddy/Caddyfile" /etc/caddy/Caddyfile
sudo caddy validate --config /etc/caddy/Caddyfile
sudo systemctl enable --now caddy
sudo systemctl reload caddy

echo "Bootstrap complete for telemetry-stream-pipeline."
