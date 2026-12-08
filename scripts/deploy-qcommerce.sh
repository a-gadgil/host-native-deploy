#!/usr/bin/env bash
set -euo pipefail

SHA="${1:?Usage: $0 <git-sha>}"
BUILD_DIR="${HOME}/native-builds/dist"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

id -u svc-qc &>/dev/null || sudo useradd --system --no-create-home --shell /usr/sbin/nologin svc-qc

# Deploy Go binaries (Hops 1, 3, 5)
for SVC in qc-hop1-gateway qc-hop3-inventory qc-hop5-orders; do
    REL="/opt/${SVC}/releases/${SHA}"
    sudo mkdir -p "${REL}"
    sudo install -m 0755 -o svc-qc -g svc-qc "${BUILD_DIR}/${SVC}-${SHA}" "${REL}/${SVC}"
    sudo ln -sfn "${REL}" "/opt/${SVC}/current"
done

# Deploy Hop 2 (Python + offline wheelhouse)
REL2="/opt/qc-hop2-darkstore/releases/${SHA}"
sudo mkdir -p "${REL2}"
sudo tar -xzf "${BUILD_DIR}/qc-hop2-darkstore-${SHA}.tar.gz" -C "${REL2}"
sudo python3 -m venv "${REL2}/.venv"
sudo "${REL2}/.venv/bin/pip" install --quiet --no-index --find-links="${REL2}/wheels" -r "${REL2}/requirements.txt"
sudo chown -R svc-qc:svc-qc "${REL2}"
sudo ln -sfn "${REL2}" /opt/qc-hop2-darkstore/current

# Deploy Hop 4 (Python stdlib-only)
REL4="/opt/qc-hop4-payment/releases/${SHA}"
sudo mkdir -p "${REL4}"
sudo tar -xzf "${BUILD_DIR}/qc-hop4-payment-${SHA}.tar.gz" -C "${REL4}"
sudo chown -R svc-qc:svc-qc "${REL4}"
sudo ln -sfn "${REL4}" /opt/qc-hop4-payment/current

# Install shared environment config, systemd units, and Nginx vhost
sudo install -m 0640 -o root -g svc-qc "${REPO_DIR}/env/qcommerce.env" /etc/default/qcommerce

sudo cp "${REPO_DIR}"/systemd/qc-hop*.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now qc-hop5-orders qc-hop4-payment qc-hop3-inventory qc-hop2-darkstore qc-hop1-gateway
sudo systemctl restart qc-hop5-orders qc-hop4-payment qc-hop3-inventory qc-hop2-darkstore qc-hop1-gateway

sudo cp "${REPO_DIR}/nginx/pipeline.conf" /etc/nginx/sites-available/pipeline.conf
sudo ln -sfn /etc/nginx/sites-available/pipeline.conf /etc/nginx/sites-enabled/pipeline.conf
sudo nginx -t && sudo systemctl reload nginx

echo "Deployed qcommerce release ${SHA} across all 5 hops."
