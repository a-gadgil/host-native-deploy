#!/usr/bin/env bash
set -euo pipefail

APP_NAME="acoustics"
SERVICE_USER="acoustics"
SERVICE_GROUP="acoustics"

OPT_DIR="/opt/${APP_NAME}"
RELEASES_DIR="${OPT_DIR}/releases"
ETC_DIR="/etc/${APP_NAME}"
VAR_LIB_DIR="/var/lib/${APP_NAME}"
DB_DIR="${VAR_LIB_DIR}/db"
MEDIA_DIR="${VAR_LIB_DIR}/media"
LOG_DIR="/var/log/${APP_NAME}"

DEFAULT_ENV_SRC="${1:-}"

if ! getent group "${SERVICE_GROUP}" >/dev/null 2>&1; then
  groupadd --system "${SERVICE_GROUP}"
fi

if ! id -u "${SERVICE_USER}" >/dev/null 2>&1; then
  useradd --system \
    --gid "${SERVICE_GROUP}" \
    --home-dir "${OPT_DIR}" \
    --shell /usr/sbin/nologin \
    "${SERVICE_USER}"
fi

mkdir -p "${RELEASES_DIR}" "${ETC_DIR}" "${DB_DIR}" "${MEDIA_DIR}" "${LOG_DIR}"

chown -R "${SERVICE_USER}:${SERVICE_GROUP}" "${OPT_DIR}" "${VAR_LIB_DIR}" "${LOG_DIR}"
chown "root:${SERVICE_GROUP}" "${ETC_DIR}"
chmod 0750 "${ETC_DIR}"

if [[ ! -f "${ETC_DIR}/acoustics.env" ]]; then
  if [[ -n "${DEFAULT_ENV_SRC}" && -f "${DEFAULT_ENV_SRC}" ]]; then
    cp "${DEFAULT_ENV_SRC}" "${ETC_DIR}/acoustics.env"
  else
    cat <<'EOF' > "${ETC_DIR}/acoustics.env"
ACOUSTICS_DATA_DIR=/var/lib/acoustics
ACOUSTICS_DB_PATH=/var/lib/acoustics/db/acoustics.db
ACOUSTICS_MEDIA_DIR=/var/lib/acoustics/media
UVICORN_HOST=127.0.0.1
UVICORN_PORT=8000
EOF
  fi
  chown "root:${SERVICE_GROUP}" "${ETC_DIR}/acoustics.env"
  chmod 0640 "${ETC_DIR}/acoustics.env"
fi

echo "Bootstrapped host directories and service account for ${APP_NAME}."
