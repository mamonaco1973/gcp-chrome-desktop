#!/bin/bash
# ==============================================================================
# validate.sh - prove both hosts are ready to register, then print the sign-in
#
# Everything up to the one-time Google codes is checked here. The codes need
# you: see register-crd.sh.
# ==============================================================================

set -euo pipefail

cd "$(dirname "$0")"
. ./hosts.sh

IAP_RANGE="35.235.240.0/20"

# ==============================================================================
# HELPERS
# ==============================================================================

total=0
failed=0

# result NAME DETAIL yes|no
result() {
  local status=PASS
  total=$((total + 1))
  if [ "$3" != "yes" ]; then
    status=FAIL
    failed=$((failed + 1))
  fi
  printf "%-3s %-18s %-52s %s\n" "${total}" "$1" "${2:0:52}" "${status}"
}

# same A B: "yes" if equal and not empty, so a missing answer never passes.
same() { if [ -n "$1" ] && [ "$1" = "$2" ]; then echo yes; else echo no; fi; }

# has A TEXT: "yes" if A contains TEXT.
has() { if [[ "$1" == *"$2"* ]]; then echo yes; else echo no; fi; }

# port_open IP PORT: "yes" if a connection from this computer succeeds.
port_open() {
  if timeout 5 bash -c "</dev/tcp/$1/$2" 2>/dev/null; then echo yes
  else echo no; fi
}

# ==============================================================================
# WAIT, THEN GATHER
# ==============================================================================
# One visit to each host collects every answer as key=value lines. Windows
# installs its software and restarts first, so it takes the longest.

wait_ready "Xubuntu" on_linux "${LINUX_READY}" || true
wait_ready "Windows" on_windows "${WINDOWS_READY}" || true

linux=$(on_linux '
. /etc/os-release
echo "os=$VERSION_ID"
[ -f /var/lib/crd/ready ] && echo "ready=yes"
echo "crd=$(dpkg-query -W -f="\${Version}" chrome-remote-desktop)"
[ -x /opt/google/chrome-remote-desktop/start-host ] && echo "start=yes"
echo "session=$(cat /home/crduser/.chrome-remote-desktop-session)"
echo "sudo=$(runuser -u crduser -- sudo -kn whoami)"
echo "chrome=$(google-chrome --version | grep -o "[0-9][0-9.]*")"
echo "xrdp=$(systemctl is-active xrdp)"
echo "pin=$(gcloud secrets versions access latest --secret pin_crd \
  | jq -r ".pin | length")"
' 2>/dev/null | tr -d '\r' || true)

windows=$(on_windows '
$ErrorActionPreference = "SilentlyContinue"
"os=" + (Get-CimInstance Win32_OperatingSystem).Caption
if (Test-Path C:\ProgramData\crd\ready.txt) { "ready=yes" }
$exe = Get-ChildItem -Recurse -Filter remoting_start_host.exe -Path `
  "$env:ProgramFiles\Google\Chrome Remote Desktop",
  "${env:ProgramFiles(x86)}\Google\Chrome Remote Desktop" |
  Select-Object -First 1
"crd=" + $exe.VersionInfo.ProductVersion
"service=" + (Get-Service chromoting).Name
"chrome=" + (Get-Item `
  "$env:ProgramFiles\Google\Chrome\Application\chrome.exe").VersionInfo.ProductVersion
"admin=" + [bool](Get-LocalGroupMember Administrators |
  Where-Object Name -like "*\crduser")
$rdp = "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp"
"curtain=" + (Get-ItemProperty `
  HKLM:\SOFTWARE\Policies\Google\Chrome).RemoteAccessHostRequireCurtain
"nla=" + (Get-ItemProperty $rdp).UserAuthentication
"cad=" + (Get-ItemProperty `
  HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System).DisableCAD
"pin=" + (gcloud secrets versions access latest --secret pin_crd |
  ConvertFrom-Json).pin.Length
' 2>/dev/null | tr -d '\r' || true)

lin() { sed -n "s/^$1=//p" <<<"${linux}" | head -n 1; }
win() { sed -n "s/^$1=//p" <<<"${windows}" | head -n 1; }

echo
printf "%-3s %-18s %-52s %s\n" "#" "Check" "Result" "Status"
printf "%-3s %-18s %-52s %s\n" "--" "------------------" \
  "----------------------------------------------------" "------"

# ==============================================================================
# NETWORK
# ==============================================================================

ranges=$(gcloud compute firewall-rules list --format=json \
  --filter='direction=INGRESS AND network~/crd-vpc$' \
  | jq -r '[.[].sourceRanges[]?] | unique | join(",")')
result "Firewall" "inbound only from ${ranges} (Google IAP)" \
  "$(same "${ranges}" "${IAP_RANGE}")"

for vm in "${LINUX_VM}" "${WINDOWS_VM}"; do
  ip=$(gcloud compute instances describe "${vm}" --zone "${ZONE}" \
    --format='value(networkInterfaces[0].accessConfigs[0].natIP)')
  ports="$(port_open "${ip}" 22) $(port_open "${ip}" 3389)"
  ok=no
  [ -n "${ip}" ] && [ "${ports}" = "no no" ] && ok=yes
  result "Closed ports" "${vm}: 22 and 3389 shut to the internet" "${ok}"
done

# ==============================================================================
# XUBUNTU
# ==============================================================================

result "Xubuntu boot" "Ubuntu $(lin os), crduser created" \
  "$(same "$(lin ready) $(lin os)" "yes 26.04")"
result "Xubuntu CRD host" "version $(lin crd), start-host present" \
  "$([ -n "$(lin crd)" ] && same "$(lin start)" yes || echo no)"
result "Xubuntu session" "Chrome Remote Desktop starts Xfce" \
  "$(has "$(lin session)" xfce4-session)"
result "Xubuntu sudo" "crduser can enable the CRD service" \
  "$(same "$(lin sudo)" root)"
result "Xubuntu Chrome" "version $(lin chrome)" \
  "$(has "$(lin chrome)" .)"
result "Xubuntu XRDP" "service $(lin xrdp)" "$(same "$(lin xrdp)" active)"
result "Xubuntu PIN" "read from Secret Manager, $(lin pin) digits" \
  "$(same "$(lin pin)" 6)"

# ==============================================================================
# WINDOWS
# ==============================================================================

result "Windows boot" "$(win os)" \
  "$([ "$(win ready)" = yes ] && has "$(win os)" "Server 2025" || echo no)"
result "Windows CRD host" "version $(win crd), service installed" \
  "$([ -n "$(win crd)" ] && same "$(win service)" chromoting || echo no)"
result "Windows curtain" "curtain mode on, RDP without NLA" \
  "$(same "$(win curtain) $(win nla)" "1 0")"
result "Windows sign-in" "crduser is an admin, no Ctrl+Alt+Del prompt" \
  "$(same "$(win admin) $(win cad)" "True 1")"
result "Windows Chrome" "version $(win chrome)" \
  "$(has "$(win chrome)" .)"
result "Windows PIN" "read from Secret Manager, $(win pin) digits" \
  "$(same "$(win pin)" 6)"

# ==============================================================================
# SUMMARY
# ==============================================================================

secret() { gcloud secrets versions access latest --secret "$1" | jq -r ".$2"; }

echo
if [ "${failed}" -gt 0 ]; then
  echo "ERROR: ${failed} of ${total} checks failed."
  exit 1
fi
echo "NOTE: Chrome Remote Desktop: https://remotedesktop.google.com/access"
echo "NOTE: PIN (both hosts):      $(secret pin_crd pin)"
echo "NOTE: Sign-in (both hosts):  ${CRD_USER} / $(secret \
  crduser_credentials_crd password)"
echo
echo "NOTE: All ${total} checks passed."
echo "NOTE: Next, link the hosts to your Google account: ./register-crd.sh"
