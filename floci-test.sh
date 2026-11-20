#!/usr/bin/env bash
# Test the Terraform config against a local floci-az emulator.
# Does not touch real Azure, your az CLI config or your macOS keychain.
#   ./floci-test.sh plan | apply | destroy
#
# How it works: Terraform runs in a hashicorp/terraform container that shares
# floci-az's network namespace (so localhost:4577 is the emulator) and trusts
# floci's self-signed certificate only inside that container. State lives in a
# separate "floci" workspace, isolated from real deployments.
set -euo pipefail
cd "$(dirname "$0")"

ACTION="${1:-plan}"
TF_IMAGE="hashicorp/terraform:1.15.8"
CONTAINER="floci-az"

docker inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null | grep -q true \
  || { echo "ERROR: floci-az is not running. Start it with: floci az start" >&2; exit 1; }

[ -f terraform.tfvars ] || command cp terraform.tfvars.example terraform.tfvars

mkdir -p .floci
openssl s_client -connect localhost:4577 -servername localhost -showcerts </dev/null 2>/dev/null \
  | awk '/BEGIN CERT/,/END CERT/' > .floci/floci-ca.pem
[ -s .floci/floci-ca.pem ] || { echo "ERROR: could not read the floci certificate" >&2; exit 1; }

tf() {
  docker run --rm -i \
    --network "container:$CONTAINER" \
    -v "$PWD:/work" -w /work \
    -v "$HOME/.ssh/id_ed25519.pub:/root/.ssh/id_ed25519.pub:ro" \
    -e SSL_CERT_FILE=/work/.floci/floci-ca.pem \
    -e TF_DATA_DIR=/work/.floci/tfdata \
    -e TF_IN_AUTOMATION=1 \
    -e ARM_METADATA_HOSTNAME=localhost:4577 \
    -e ARM_TENANT_ID=00000000-0000-0000-0000-000000000002 \
    -e ARM_SUBSCRIPTION_ID=00000000-0000-0000-0000-000000000001 \
    -e ARM_CLIENT_ID=00000000-0000-0000-0000-000000000003 \
    -e ARM_CLIENT_SECRET=fake-secret \
    -e ARM_RESOURCE_PROVIDER_REGISTRATIONS=none \
    "$TF_IMAGE" "$@"
}

tf init -input=false >/dev/null
tf workspace select -or-create floci >/dev/null

case "$ACTION" in
  plan)    tf plan -input=false -var fetch_vless_link=false ;;
  apply)   tf apply -auto-approve -input=false -var fetch_vless_link=false && tf output ;;
  destroy) tf destroy -auto-approve -input=false -var fetch_vless_link=false ;;
  *) echo "usage: $0 [plan|apply|destroy]" >&2; exit 1 ;;
esac
