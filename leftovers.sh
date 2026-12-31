#!/bin/bash
# ==============================================================================
# leftovers.sh - list what Google Cloud still holds under this lab's names
#
# check_env.sh runs it before a build and destroy.sh after a teardown. It asks
# Google, not Terraform, so it also catches what a lost state file would hide.
# Prints nothing when nothing is left. A failed call stops the script: "could
# not look" must not read as "nothing there".
# ==============================================================================

set -euo pipefail

cd "$(dirname "$0")"
CLOUDSDK_CORE_PROJECT=$(jq -r .project_id credentials.json)
export CLOUDSDK_CORE_PROJECT

# look LABEL FILTER GCLOUD-ARGS...: print any match under LABEL. Exact names,
# so another lab's resources are never reported.
look() {
  local label=$1 filter=$2 items
  shift 2
  items=$(gcloud "${@:1:2}" list "${@:3}" --filter="${filter}" \
    --format='value(name)' --verbosity=error)
  [ -z "${items}" ] || echo "  ${label}: $(tr '\n' ' ' <<<"${items}")"
}

look "VM" 'name=(crd-xubuntu crd-windows crd-packer)' compute instances
look "Disk" 'name=(crd-xubuntu crd-windows crd-packer)' compute disks
look "Image" 'family=crd-desktop-images' compute images --no-standard-images
look "Service account" 'email~^crd-host@' iam service-accounts
look "Secret" 'name~/crduser_credentials_crd$' secrets
look "Secret" 'name~/pin_crd$' secrets
look "Firewall rule" 'name=crd-allow-iap' compute firewall-rules
look "VPC" 'name=crd-vpc' compute networks
