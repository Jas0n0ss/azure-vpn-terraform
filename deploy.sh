#!/usr/bin/env bash
# One-click deploy / destroy of the Azure Xray VPN.
#   ./deploy.sh           deploy (terraform init + apply)
#   ./deploy.sh plan      preview only
#   ./deploy.sh destroy   remove all resources
set -euo pipefail
cd "$(dirname "$0")"

ACTION="${1:-up}"

for bin in terraform az ssh; do
  command -v "$bin" >/dev/null 2>&1 || { echo "ERROR: '$bin' is not installed" >&2; exit 1; }
done

if [ ! -f terraform.tfvars ]; then
  command cp terraform.tfvars.example terraform.tfvars
  echo ">>> Created terraform.tfvars from terraform.tfvars.example"
fi

az account show >/dev/null 2>&1 || az login
export ARM_SUBSCRIPTION_ID="${ARM_SUBSCRIPTION_ID:-$(az account show --query id -o tsv)}"
echo ">>> Azure subscription: $(az account show --query name -o tsv) ($ARM_SUBSCRIPTION_ID)"

terraform init -input=false >/dev/null

case "$ACTION" in
  up|apply)
    terraform apply -auto-approve -input=false
    echo
    echo "================ Deployment complete ================"
    terraform output
    echo
    for f in output/*.txt; do
      [ -f "$f" ] || continue
      echo "--- $(basename "$f" .txt) ---"
      cat "$f"
      echo
    done
    ;;
  plan)
    terraform plan -input=false
    ;;
  destroy|down)
    terraform destroy -auto-approve -input=false
    rm -rf output
    ;;
  *)
    echo "usage: $0 [up|plan|destroy]" >&2
    exit 1
    ;;
esac
