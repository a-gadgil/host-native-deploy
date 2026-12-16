#!/usr/bin/env bash
set -euo pipefail

TARBALL="${1:?Usage: $0 <path-to-tarball.tar.gz>}"
VM_NAME="${VM_NAME:-urban-spot-node-01}"
ZONE="${ZONE:-asia-south1-a}"
DRY_RUN="${DRY_RUN:-1}"
TAR_NAME="$(basename "$TARBALL")"

run_or_echo() {
    if [ "$DRY_RUN" = "1" ]; then
        echo "[DRY-RUN] $*"
    else
        eval "$@"
    fi
}

# 1. Stage deploy scripts, SQL schema, and release tarball to /tmp on the Spot VM
run_or_echo "gcloud compute scp --zone=$ZONE --recurse scripts sql \"$TARBALL\" ${VM_NAME}:/tmp/"

# 2. Execute identical Track A host provisioning and atomic release switch remotely
run_or_echo "gcloud compute ssh --zone=$ZONE $VM_NAME --command='chmod +x /tmp/scripts/*.sh && /tmp/scripts/provision-host.sh && /tmp/scripts/deploy-release.sh /tmp/${TAR_NAME}'"
