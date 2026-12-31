#!/bin/bash
# ==============================================================================
# destroy.sh - tear the lab down, then ask Google what is left. Safe to rerun.
#
# The hosts stay in your Chrome Remote Desktop device list, shown as offline.
# Only you can delete them there.
# ==============================================================================

set -euo pipefail

cd "$(dirname "$0")"

if [ ! -f credentials.json ]; then
  echo "ERROR: credentials.json is missing: put a service account key here." >&2
  exit 1
fi
gcloud auth activate-service-account --key-file=credentials.json \
  >/dev/null 2>&1
CLOUDSDK_CORE_PROJECT=$(jq -r .project_id credentials.json)
export CLOUDSDK_CORE_PROJECT

# tf_destroy DIR WHAT
tf_destroy() {
  local state=$1/terraform.tfstate
  if [ -f "${state}" ] && [ "$(jq '.resources | length' "${state}")" != "0" ]
  then
    echo "NOTE: Destroying the $2."
    terraform -chdir="$1" init -input=false >/dev/null
    terraform -chdir="$1" destroy -auto-approve -input=false
  else
    echo "NOTE: No $2 in the Terraform state; skipping."
  fi
}

# ==============================================================================
# HOSTS, THEN THE IMAGE, THEN THE NETWORK
# ==============================================================================

tf_destroy 03-servers "hosts"

for image in $(gcloud compute images list --no-standard-images \
  --filter='family=crd-desktop-images' --format='value(name)')
do
  echo "NOTE: Deleting the image ${image}."
  gcloud compute images delete "${image}" --quiet
done

tf_destroy 01-network "network and secrets"

# ==============================================================================
# LEFTOVER CHECK
# ==============================================================================

echo "NOTE: Checking for leftovers."
found=$(./leftovers.sh)
if [ -n "${found}" ]; then
  echo "ERROR: Leftovers found:" >&2
  echo "${found}" >&2
  exit 1
fi
echo "NOTE: Nothing left in Google Cloud. Teardown complete."
echo "NOTE: If you registered the hosts, remove 'GCP - Xubuntu 26.04' and"
echo "      'GCP - Windows 2025' at https://remotedesktop.google.com/access"
