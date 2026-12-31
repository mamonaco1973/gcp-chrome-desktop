#!/bin/bash
# ==============================================================================
# register-crd.sh - link the lab's hosts to your Google account
#
# Chrome Remote Desktop registers a host with a one-time code from
# https://remotedesktop.google.com/headless. The code:
#   - works for ONE host, so each host needs its own
#   - expires within minutes, so it can't be supplied before the build
#   - needs you to sign in to Google, so it can't be scripted
#
# For each host this script waits for its first boot to finish, asks you to
# paste a code, and runs the host's registration command over SSH in an IAP
# tunnel. The host reads the PIN itself, from Secret Manager.
#
# Usage:
#   ./register-crd.sh            both hosts (Xubuntu, then Windows)
#   ./register-crd.sh linux      just the Xubuntu host
#   ./register-crd.sh windows    just the Windows host
#
# Running it again registers the host again; the old entry stays in your
# device list as offline until you delete it.
# ==============================================================================

set -euo pipefail

cd "$(dirname "$0")"
. ./hosts.sh

HEADLESS_URL="https://remotedesktop.google.com/headless"
REDIRECT_URL="https://remotedesktop.google.com/_/oauthredirect"

# Names shown in your Chrome Remote Desktop device list.
LINUX_CRD_NAME="GCP - Xubuntu 26.04"
WINDOWS_CRD_NAME="GCP - Windows 2025"

# ==============================================================================
# REGISTRATION COMMANDS
# ==============================================================================
# __CODE__ is filled in before sending. It is checked against a short list of
# allowed characters first, so it can't break out of the quotes.

# start-host refuses to set a host up for root, so it runs as crduser. It then
# enables the chrome-remote-desktop@crduser service through sudo.
LINUX_REGISTER=$(cat <<EOF
set -e
pin=\$(gcloud secrets versions access latest --secret pin_crd | jq -r .pin)
runuser -l ${CRD_USER} -c "DISPLAY= \\
  /opt/google/chrome-remote-desktop/start-host --code='__CODE__' \\
  --redirect-url='${REDIRECT_URL}' --name='${LINUX_CRD_NAME}' --pin='\$pin'"
systemctl is-active chrome-remote-desktop@${CRD_USER}
EOF
)

# The host program has moved between the two Program Files folders across
# releases, so look in both.
WINDOWS_REGISTER=$(cat <<EOF
\$pin = (gcloud secrets versions access latest --secret pin_crd |
  ConvertFrom-Json).pin
if (-not \$pin) { Write-Output 'Could not read the PIN'; exit 1 }
\$exe = Get-ChildItem -Recurse -Filter remoting_start_host.exe \`
  -Path "\$env:ProgramFiles\\Google\\Chrome Remote Desktop",
        "\${env:ProgramFiles(x86)}\\Google\\Chrome Remote Desktop" \`
  -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not \$exe) { Write-Output 'remoting_start_host.exe not found'; exit 1 }
& \$exe.FullName --code="__CODE__" --redirect-url="${REDIRECT_URL}" \`
  --name="${WINDOWS_CRD_NAME}" --pin="\$pin"
if (\$LASTEXITCODE -ne 0) { exit 1 }
Get-Service chromoting | Format-Table -AutoSize Name, Status
EOF
)

# ==============================================================================
# HELPERS
# ==============================================================================

registered=0

# extract_code LINE: accept a bare code, or any command the page shows
# (Debian, Windows or Mac), and print just the code.
extract_code() {
  local line=$1
  if [[ "${line}" =~ --code=[\"\']?([^\"\'[:space:]]+) ]]; then
    line=${BASH_REMATCH[1]}
  fi
  line=${line//[[:space:]]/}
  if [[ "${line}" =~ ^[A-Za-z0-9/_.-]{10,}$ ]]; then
    printf '%s' "${line}"
  fi
}

# register TARGET LABEL on_linux|on_windows CHECK SCRIPT CRD-NAME
register() {
  local target=$1 label=$2 run=$3 check=$4 script=$5 crd_name=$6
  local line code

  echo
  echo "============================================================"
  echo "${label}"
  echo "============================================================"
  wait_ready "${label}" "${run}" "${check}"

  while true; do
    echo
    echo "In your browser, open: ${HEADLESS_URL}"
    echo "Sign in, click Begin > Next > Authorize, and copy the command shown"
    echo "(any OS tab) or just the code. It expires in a few minutes."
    read -r -p "Paste for ${label} (Enter to skip): " line || line=""
    if [ -z "${line}" ]; then
      echo "NOTE: Skipped. Run ./register-crd.sh ${target} later."
      return 0
    fi

    code=$(extract_code "${line}")
    if [ -z "${code}" ]; then
      echo "ERROR: That is not a code or a start-host command. Try again."
      continue
    fi

    echo "NOTE: Registering ${label}."
    if "${run}" "${script//__CODE__/${code}}"; then
      echo "NOTE: Registered. It appears as '${crd_name}' at"
      echo "      https://remotedesktop.google.com/access"
      registered=$((registered + 1))
      return 0
    fi
    echo "ERROR: Registration failed (output above). An expired or used code"
    echo "       is the usual cause: get a fresh one and paste it."
  done
}

# ==============================================================================
# MAIN
# ==============================================================================

target=${1:-all}
case "${target}" in
  linux|windows|all) ;;
  *) echo "Usage: $0 [linux|windows|all]" >&2; exit 1 ;;
esac

if [ "${target}" != "windows" ]; then
  register linux "Xubuntu desktop" on_linux "${LINUX_READY}" \
    "${LINUX_REGISTER}" "${LINUX_CRD_NAME}"
fi
if [ "${target}" != "linux" ]; then
  register windows "Windows Server 2025" on_windows "${WINDOWS_READY}" \
    "${WINDOWS_REGISTER}" "${WINDOWS_CRD_NAME}"
fi

if [ "${registered}" -gt 0 ]; then
  echo
  echo "NOTE: Connect at https://remotedesktop.google.com/access with the PIN"
  echo "      from ./validate.sh."
fi
