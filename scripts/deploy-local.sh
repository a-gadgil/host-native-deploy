#!/usr/bin/env bash
set -euo pipefail

SHA="${1:?Usage: $0 <git-sha>}"
BUILD_DIR="${HOME}/native-builds/dist"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

id -u svc-a &>/dev/null || sudo useradd --system --no-create-home --shell /usr/sbin/nologin svc-a
id -u svc-b &>/dev/null || sudo useradd --system --no-create-home --shell /usr/sbin/nologin svc-b

REL_A="/opt/service-a/releases/${SHA}"
sudo mkdir -p "${REL_A}"
sudo install -m 0755 -o svc-a -g svc-a "${BUILD_DIR}/service-a-${SHA}" "${REL_A}/service-a"
sudo ln -sfn "${REL_A}" /opt/service-a/current

REL_B="/opt/service-b/releases/${SHA}"
sudo mkdir -p "${REL_B}"
sudo tar -xzf "${BUILD_DIR}/service-b-${SHA}.tar.gz" -C "${REL_B}"
sudo python3 -m venv "${REL_B}/.venv"
sudo "${REL_B}/.venv/bin/pip" install --quiet --no-index --find-links="${REL_B}/wheels" -r "${REL_B}/requirements.txt"
sudo chown -R svc-b:svc-b "${REL_B}"
sudo ln -sfn "${REL_B}" /opt/service-b/current

sudo install -m 0640 -o root -g svc-a "${REPO_DIR}/env/service-a.env" /etc/default/service-a
sudo install -m 0640 -o root -g svc-b "${REPO_DIR}/env/service-b.env" /etc/default/service-b

sudo cp "${REPO_DIR}/systemd/service-a.service" /etc/systemd/system/
sudo cp "${REPO_DIR}/systemd/service-b.service" /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now service-a.service service-b.service
sudo systemctl restart service-a.service service-b.service

sudo cp "${REPO_DIR}/nginx/pipeline.conf" /etc/nginx/sites-available/pipeline.conf
sudo ln -sfn /etc/nginx/sites-available/pipeline.conf /etc/nginx/sites-enabled/pipeline.conf
sudo rm -f /etc/nginx/sites-enabled/default /etc/nginx/conf.d/pipeline.conf
sudo nginx -t
sudo systemctl reload nginx

echo "Deployed release ${SHA} successfully."
