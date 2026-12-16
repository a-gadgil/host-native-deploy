#!/usr/bin/env bash
set -euo pipefail

PROJECT_ID="${PROJECT_ID:-urban-host-lab}"
ZONE="${ZONE:-asia-south1-a}"
VM_NAME="${VM_NAME:-urban-spot-node-01}"
MACHINE_TYPE="${MACHINE_TYPE:-e2-micro}"
DRY_RUN="${DRY_RUN:-1}"

STARTUP_SCRIPT='#!/usr/bin/env bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq postgresql caddy jq
systemctl enable --now postgresql
'

CMD=(
  gcloud compute instances create "$VM_NAME"
  --project="$PROJECT_ID"
  --zone="$ZONE"
  --machine-type="$MACHINE_TYPE"
  --provisioning-model=SPOT
  --instance-termination-action=STOP
  --image-family=debian-12
  --image-project=debian-cloud
  --boot-disk-size=10GB
  --boot-disk-type=pd-standard
  --tags=http-server
  --metadata="startup-script=${STARTUP_SCRIPT}"
)

if [ "$DRY_RUN" = "1" ]; then
    echo "[DRY-RUN] Exact gcloud command to provision GCP Spot VM:"
    printf ' %q' "${CMD[@]}"
    echo -e "\n\nTo execute live: DRY_RUN=0 ./gcp/spot-vm.sh"
else
    "${CMD[@]}"
fi
