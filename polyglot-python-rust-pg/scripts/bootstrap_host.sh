#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

for svc_user in polyglot-python polyglot-rust; do
  if ! id -u "$svc_user" >/dev/null 2>&1; then
    sudo useradd --system --no-create-home --shell /usr/sbin/nologin "$svc_user"
  fi
done

sudo mkdir -p /opt/polyglot-python-rust-pg/python-api/releases \
              /opt/polyglot-python-rust-pg/rust-api/releases \
              /etc/polyglot-python-rust-pg

sudo chown -R polyglot-python:polyglot-python /opt/polyglot-python-rust-pg/python-api
sudo chown -R polyglot-rust:polyglot-rust /opt/polyglot-python-rust-pg/rust-api
sudo chmod 0750 /etc/polyglot-python-rust-pg

if [ ! -f /etc/polyglot-python-rust-pg/python-api.env ]; then
  sudo cp "$PROJECT_DIR/infra/env/python-api.env.example" /etc/polyglot-python-rust-pg/python-api.env
fi
sudo chown root:polyglot-python /etc/polyglot-python-rust-pg/python-api.env
sudo chmod 0640 /etc/polyglot-python-rust-pg/python-api.env

if [ ! -f /etc/polyglot-python-rust-pg/rust-api.env ]; then
  sudo cp "$PROJECT_DIR/infra/env/rust-api.env.example" /etc/polyglot-python-rust-pg/rust-api.env
fi
sudo chown root:polyglot-rust /etc/polyglot-python-rust-pg/rust-api.env
sudo chmod 0640 /etc/polyglot-python-rust-pg/rust-api.env

sudo cp "$PROJECT_DIR/infra/systemd/polyglot-pr-rust-api.service" /etc/systemd/system/
sudo cp "$PROJECT_DIR/infra/systemd/polyglot-pr-python-api.service" /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable polyglot-pr-rust-api polyglot-pr-python-api

sudo rm -f /etc/nginx/sites-enabled/*
sudo cp "$PROJECT_DIR/infra/nginx/polyglot-python-rust-pg.conf" /etc/nginx/sites-available/polyglot-python-rust-pg.conf
sudo ln -sfn /etc/nginx/sites-available/polyglot-python-rust-pg.conf /etc/nginx/sites-enabled/polyglot-python-rust-pg.conf
sudo nginx -t
sudo systemctl enable --now nginx
sudo systemctl reload nginx

echo "Bootstrap complete for polyglot-python-rust-pg."
