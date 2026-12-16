#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 <version> <tarball_path> [sha256_path]" >&2
  exit 1
fi

VERSION="$1"
TARBALL_PATH="$2"
SHA256_PATH="${3:-${TARBALL_PATH}.sha256}"

APP_NAME="acoustics"
SERVICE_USER="acoustics"
SERVICE_GROUP="acoustics"
SERVICE_UNIT="${APP_NAME}.service"

OPT_DIR="/opt/${APP_NAME}"
RELEASES_DIR="${OPT_DIR}/releases"
RELEASE_DIR="${RELEASES_DIR}/${VERSION}"
CURRENT_LINK="${OPT_DIR}/current"
UNIT_DEST="/etc/systemd/system/${SERVICE_UNIT}"

if [[ ! -f "${TARBALL_PATH}" ]]; then
  echo "Release tarball not found: ${TARBALL_PATH}" >&2
  exit 1
fi

if [[ ! -f "${SHA256_PATH}" ]]; then
  echo "Checksum file not found: ${SHA256_PATH}" >&2
  exit 1
fi

# Verify checksum against the tarball directory so relative paths in .sha256 match
TARBALL_DIR="$(cd "$(dirname "${TARBALL_PATH}")" && pwd)"
TARBALL_NAME="$(basename "${TARBALL_PATH}")"
(
  cd "${TARBALL_DIR}"
  sha256sum -c "$(basename "${SHA256_PATH}")" --status
)

if [[ ! -d "${RELEASES_DIR}" ]]; then
  echo "Missing ${RELEASES_DIR}; run bootstrap-host.sh first." >&2
  exit 1
fi

TMP_EXTRACT_DIR="$(mktemp -d "/tmp/${APP_NAME}-${VERSION}.XXXXXX")"
cleanup() {
  rm -rf "${TMP_EXTRACT_DIR}"
}
trap cleanup EXIT

tar -xzf "${TARBALL_PATH}" -C "${TMP_EXTRACT_DIR}"

INNER_DIR="${TMP_EXTRACT_DIR}/acoustics-${VERSION}"
if [[ ! -d "${INNER_DIR}/app" ]]; then
  echo "Unexpected archive layout in ${TARBALL_PATH}" >&2
  exit 1
fi

rm -rf "${RELEASE_DIR}"
mkdir -p "${RELEASE_DIR}"
cp -a "${INNER_DIR}/app" "${RELEASE_DIR}/app"
if [[ -d "${INNER_DIR}/deploy-assets" ]]; then
  cp -a "${INNER_DIR}/deploy-assets" "${RELEASE_DIR}/deploy-assets"
fi

# Build isolated Python virtual environment inside this release
python3 -m venv "${RELEASE_DIR}/venv"
"${RELEASE_DIR}/venv/bin/pip" install --upgrade pip --quiet
"${RELEASE_DIR}/venv/bin/pip" install -r "${RELEASE_DIR}/app/requirements.txt" --quiet

chown -R "${SERVICE_USER}:${SERVICE_GROUP}" "${RELEASE_DIR}"

# Install systemd unit if provided in the release archive
if [[ -f "${RELEASE_DIR}/deploy-assets/${SERVICE_UNIT}" ]]; then
  install -m 0644 "${RELEASE_DIR}/deploy-assets/${SERVICE_UNIT}" "${UNIT_DEST}"
  systemctl daemon-reload
fi

# Atomic symlink swap to target release
ln -sfn "${RELEASE_DIR}" "${CURRENT_LINK}"
chown -h "${SERVICE_USER}:${SERVICE_GROUP}" "${CURRENT_LINK}"

systemctl enable "${SERVICE_UNIT}" >/dev/null 2>&1 || true
systemctl restart "${SERVICE_UNIT}"
systemctl is-active --quiet "${SERVICE_UNIT}"

echo "Deployed ${APP_NAME} version ${VERSION} -> ${CURRENT_LINK}"
systemctl status "${SERVICE_UNIT}" --no-pager --lines=5 || true
