#!/bin/bash
# ==============================================================================
# apply.sh - build the Chrome Remote Desktop lab, then validate it. Safe to
# rerun.
#
# Order: check_env.sh, the VPC and secrets, the Xubuntu image (Packer), the two
# hosts, validate.sh. Linking the hosts to your Google account needs you, so
# it is a separate step: run ./register-crd.sh afterwards.
# ==============================================================================

set -euo pipefail

cd "$(dirname "$0")"

# ==============================================================================
# STEP 0: ENVIRONMENT
# ==============================================================================

./check_env.sh
project_id=$(jq -r .project_id credentials.json)

# ==============================================================================
# STEP 1: NETWORK AND SECRETS
# ==============================================================================

echo "NOTE: Building the network and the secrets."
terraform -chdir=01-network init -input=false
terraform -chdir=01-network apply -auto-approve -input=false

# ==============================================================================
# STEP 2: XUBUNTU IMAGE
# ==============================================================================
# An image from an earlier run is reused. To build a new one, delete the old
# one first:  gcloud compute images delete NAME

image=$(gcloud compute images list --project "${project_id}" \
  --no-standard-images --filter='family=crd-desktop-images' \
  --format='value(name)')
if [ -n "${image}" ]; then
  echo "NOTE: Using the existing image ${image}."
else
  echo "NOTE: Building the Xubuntu image with Packer."
  export GOOGLE_APPLICATION_CREDENTIALS="${PWD}/credentials.json"
  (
    cd 02-packer
    packer init .
    packer build -var "project_id=${project_id}" .
  )
fi

# ==============================================================================
# STEP 3: HOSTS
# ==============================================================================

echo "NOTE: Building the Xubuntu and Windows hosts."
terraform -chdir=03-servers init -input=false
terraform -chdir=03-servers apply -auto-approve -input=false

# ==============================================================================
# STEP 4: VALIDATE
# ==============================================================================

./validate.sh
