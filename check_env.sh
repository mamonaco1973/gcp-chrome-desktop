#!/bin/bash
# ==============================================================================
# check_env.sh - stop early if the build could not finish
# ==============================================================================

set -euo pipefail

cd "$(dirname "$0")"

# ==============================================================================
# REQUIRED COMMANDS
# ==============================================================================

echo "NOTE: Checking that required commands are in your PATH."
all_found=true
for cmd in gcloud terraform packer jq; do
  if command -v "${cmd}" >/dev/null 2>&1; then
    echo "NOTE: Found ${cmd}"
  else
    echo "ERROR: ${cmd} is not in the PATH." >&2
    all_found=false
  fi
done
if [ "${all_found}" = false ]; then
  echo "ERROR: One or more required commands are missing." >&2
  exit 1
fi

# ==============================================================================
# GOOGLE CLOUD LOGIN
# ==============================================================================

if [ ! -f credentials.json ]; then
  echo "ERROR: credentials.json is missing: put a service account key here." >&2
  exit 1
fi

# Quiet, because gcloud prints the account's email address and this output
# ends up in recordings.
if ! gcloud auth activate-service-account --key-file=credentials.json \
  >/dev/null 2>&1
then
  echo "ERROR: Google Cloud rejected the key in credentials.json." >&2
  exit 1
fi
CLOUDSDK_CORE_PROJECT=$(jq -r .project_id credentials.json)
export CLOUDSDK_CORE_PROJECT
echo "NOTE: Signed in to Google Cloud project ${CLOUDSDK_CORE_PROJECT}."

./api_setup.sh

# ==============================================================================
# NAME CLASHES
# ==============================================================================
# Only while the states are empty: a rerun of this lab is fine. These names
# are fixed, so a leftover from an earlier build (or another copy of the lab)
# would make the apply fail half way.

for state in 01-network/terraform.tfstate 03-servers/terraform.tfstate; do
  if [ -f "${state}" ] && [ "$(jq '.resources | length' "${state}")" != "0" ]
  then
    echo "NOTE: Environment is ready (lab already deployed; apply updates it)."
    exit 0
  fi
done

foreign=$(./leftovers.sh)
if [ -n "${foreign}" ]; then
  echo "ERROR: These exist but are not in this lab's Terraform state:" >&2
  echo "${foreign}" >&2
  echo "       Remove them, or restore the state files, then rerun." >&2
  exit 1
fi
echo "NOTE: Environment is ready."
