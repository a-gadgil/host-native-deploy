#!/usr/bin/env bash
set -euo pipefail

# 1. Create unprivileged no-login service user
if ! id -u urban >/dev/null 2>&1; then
    sudo useradd --system --no-create-home --shell /usr/sbin/nologin urban
fi

# 2. Create release & config directories
sudo mkdir -p /opt/urban-api/releases /etc/urban-api /var/log/caddy
sudo chown -R urban:urban /opt/urban-api
sudo chmod 750 /opt/urban-api /etc/urban-api

# 3. Write environment config (only if missing)
if [ ! -f /etc/urban-api/urban-api.env ]; then
    sudo tee /etc/urban-api/urban-api.env >/dev/null <<'EOF'
DATABASE_URL=postgres://urban:urban@127.0.0.1:5432/urbandb?sslmode=disable
LISTEN_ADDR=127.0.0.1:8080
EOF
    sudo chown root:urban /etc/urban-api/urban-api.env
    sudo chmod 640 /etc/urban-api/urban-api.env
fi

# 4. Provision PostgreSQL user, database, and seed schema
sudo -u postgres psql -tc "SELECT 1 FROM pg_roles WHERE rolname = 'urban'" | grep -q 1 || \
    sudo -u postgres psql -c "CREATE ROLE urban WITH LOGIN PASSWORD 'urban';"

sudo -u postgres psql -tc "SELECT 1 FROM pg_database WHERE datname = 'urbandb'" | grep -q 1 || \
    sudo -u postgres psql -c "CREATE DATABASE urbandb OWNER urban;"

PGPASSWORD=urban psql -h 127.0.0.1 -U urban -d urbandb -f "$(dirname "$0")/../sql/001_init.sql"
