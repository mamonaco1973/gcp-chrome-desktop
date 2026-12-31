#!/bin/bash
# ==============================================================================
# hosts.sh - how validate.sh and register-crd.sh reach the two hosts
#
# Sourced, not run. Every command goes over SSH inside an IAP tunnel, so it
# needs a Google sign-in and no port is open to the internet.
# ==============================================================================

if [ ! -f credentials.json ]; then
  echo "ERROR: credentials.json is missing: put a service account key here." >&2
  exit 1
fi
CLOUDSDK_CORE_PROJECT=$(jq -r .project_id credentials.json)
export CLOUDSDK_CORE_PROJECT

ZONE="us-central1-a"
LINUX_VM="crd-xubuntu"
WINDOWS_VM="crd-windows"
CRD_USER="crduser"

LINUX_READY='test -f /var/lib/crd/ready && echo READY'
WINDOWS_READY='if (Test-Path C:\ProgramData\crd\ready.txt) { "READY" }'

# ssh_to VM COMMAND
ssh_to() {
  gcloud compute ssh "$1" --zone "${ZONE}" --tunnel-through-iap --quiet \
    --strict-host-key-checking=no --verbosity=error --command "$2" \
    -- -o LogLevel=ERROR -o ConnectTimeout=20
}

# on_linux SCRIPT: run it as root. The VM reads it whole before starting, so no
# command in it can swallow the lines that follow.
on_linux() {
  ssh_to "${LINUX_VM}" \
    'sudo bash -c '\''s=$(cat); exec bash -c "$s" </dev/null'\' <<<"$1"
}

# on_windows SCRIPT: run it as an administrator. Encoding it is PowerShell's
# own answer to quoting: nothing on the way can misread it.
on_windows() {
  local encoded
  encoded=$(printf '$ProgressPreference = "SilentlyContinue"\n%s' "$1" \
    | iconv -t UTF-16LE | base64 -w 0)
  ssh_to "${WINDOWS_VM}" "powershell -NoProfile -NonInteractive \
-OutputFormat Text -EncodedCommand ${encoded}" </dev/null
}

# wait_ready LABEL on_linux|on_windows CHECK: wait for the first boot to end.
wait_ready() {
  local label=$1 run=$2 check=$3 out
  echo "NOTE: Waiting for ${label} to finish its first boot."
  for _ in $(seq 1 90); do
    out=$("${run}" "${check}" 2>/dev/null || true)
    if [[ "${out}" == *READY* ]]; then return 0; fi
    sleep 10
  done
  echo "ERROR: ${label} did not finish its first boot in time." >&2
  return 1
}
