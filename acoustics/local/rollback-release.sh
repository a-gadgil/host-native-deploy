#!/usr/bin/env bash
set -euo pipefail

APP_NAME="acoustics"
SERVICE_USER="acoustics"
SERVICE_GROUP="acoustics"
SERVICE_UNIT="${APP_NAME}.service"

OPT_DIR="/opt/${APP_NAME}"
RELEASES_DIR="${OPT_DIR}/releases"
CURRENT_LINK="${OPT_DIR}/current"

if [[ ! -d "${RELEASES_DIR}" ]]; then
  echo "Releases directory not found: ${RELEASES_DIR}" >&2
  exit 1
fi

CURRENT_TARGET=""
if [[ -L "${CURRENT_LINK}" ]]; then
  CURRENT_TARGET="$(readlink -f "${CURRENT_LINK}")"
fi

TARGET_VERSION="${1:-}"
TARGET_DIR=""

if [[ -n "${TARGET_VERSION}" ]]; then
  TARGET_DIR="${RELEASES_DIR}/${TARGET_VERSION}"
  if [[ ! -d "${TARGET_DIR}" ]]; then
    echo "Target release version not found: ${TARGET_DIR}" >&2
    exit 1
  fi
else
  # Pick the latest release directory that is not the active release
  while IFS= read -r candidate; do
    resolved_candidate="$(readlink -f "${candidate}")"
    if [[ "${resolved_candidate}" != "${CURRENT_TARGET}" ]]; then
      TARGET_DIR="${resolved_candidate}"
      TARGET_VERSION="$(basename "${TARGET_DIR}")"
      break
    fi
  done < <(ls -1dt "${RELEASES_DIR}"/* 2>/dev/null || true)
fi

if [[ -z "${TARGET_DIR}" || ! -d "${TARGET_DIR}" ]]; then
  echo "No valid previous release found to roll back to." >&2
  exit 1
fi

ln -sfn "${TARGET_DIR}" "${CURRENT_LINK}"
chown -h "${SERVICE_USER}:${SERVICE_GROUP}" "${CURRENT_LINK}"

systemctl restart "${SERVICE_UNIT}"
systemctl is-active --quiet "${SERVICE_UNIT}"

echo "Rolled back ${APP_NAME} to version ${TARGET_VERSION} (${CURRENT_LINK} -> ${TARGET_DIR})"
systemctl status "${SERVICE_UNIT}" --no-pager --lines=5 || true
