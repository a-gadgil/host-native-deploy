#!/usr/bin/env bash
set -euo pipefail

VERSION="${1:-v1.0.0}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

if [ -f "$HOME/.cargo/env" ]; then
  # shellcheck disable=SC1091
  source "$HOME/.cargo/env"
fi

echo "==> [1/4] Building Rust release binary ($VERSION)..."
cd "$PROJECT_DIR/rust-api"
cargo build --release

echo "==> [2/4] Packaging immutable Python release & virtualenv ($VERSION)..."
PY_REL="/opt/polyglot-python-rust-pg/python-api/releases/$VERSION"
RUST_REL="/opt/polyglot-python-rust-pg/rust-api/releases/$VERSION"

sudo rm -rf "$PY_REL" "$RUST_REL"
sudo mkdir -p "$PY_REL" "$RUST_REL"
sudo cp -r "$PROJECT_DIR/python-api/app" "$PY_REL/app"
sudo cp "$PROJECT_DIR/python-api/requirements.txt" "$PY_REL/requirements.txt"
sudo python3 -m venv "$PY_REL/.venv"
sudo "$PY_REL/.venv/bin/pip" install --upgrade pip -q
sudo "$PY_REL/.venv/bin/pip" install -r "$PY_REL/requirements.txt" -q
sudo chown -R polyglot-python:polyglot-python "$PY_REL"

echo "==> [3/4] Installing Rust binary & flipping atomic symlinks..."
sudo install -m 0755 -o polyglot-rust -g polyglot-rust "$PROJECT_DIR/rust-api/target/release/polyglot-rust-pg-api" "$RUST_REL/polyglot-rust-pg-api"

sudo ln -sfn "$PY_REL" /opt/polyglot-python-rust-pg/python-api/current_tmp
sudo mv -Tf /opt/polyglot-python-rust-pg/python-api/current_tmp /opt/polyglot-python-rust-pg/python-api/current

sudo ln -sfn "$RUST_REL" /opt/polyglot-python-rust-pg/rust-api/current_tmp
sudo mv -Tf /opt/polyglot-python-rust-pg/rust-api/current_tmp /opt/polyglot-python-rust-pg/rust-api/current

echo "==> [4/4] Restarting systemd units & verifying health..."
sudo systemctl restart polyglot-pr-rust-api
sudo systemctl restart polyglot-pr-python-api
sleep 2

curl -fsS http://127.0.0.1/healthz && echo
curl -fsS http://127.0.0.1/api/v1/rust/readyz && echo
curl -fsS http://127.0.0.1/api/v1/python/readyz && echo
echo "Deployed release $VERSION successfully."
