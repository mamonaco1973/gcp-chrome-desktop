#!/bin/bash
# ==============================================================================
# startup.sh - first boot of the Xubuntu host
#
# Creates crduser with the password from Secret Manager, then writes the ready
# marker that register-crd.sh waits for. The host is NOT registered with
# Google here: that needs a one-time code, which register-crd.sh sends later.
# ==============================================================================

set -euo pipefail

# Google Cloud runs this on every boot; the work is for the first one only.
READY=/var/lib/crd/ready
if [ -f "$READY" ]; then exit 0; fi

LOG=/root/startup.log
touch "$LOG"
chmod 600 "$LOG"
exec > >(tee -a "$LOG") 2>&1
trap 'echo "ERROR: line $LINENO failed: $BASH_COMMAND"' ERR
echo "NOTE: startup began $(date -Is)"

# ==============================================================================
# CREDENTIALS
# ==============================================================================
# Permission granted seconds ago can take a minute or two to reach the
# secret, so ask again rather than fail.

secret=""
for _ in $(seq 1 30); do
  secret=$(gcloud secrets versions access latest \
    --secret "${user_secret}") && break
  sleep 10
done
[ -n "$secret" ]

user_name=$(jq -r .username <<<"$secret")
user_password=$(jq -r .password <<<"$secret")

# ==============================================================================
# CRDUSER
# ==============================================================================
# /etc/skel, from the image, supplies the desktop icon, the screensaver
# default and ~/.chrome-remote-desktop-session (Xfce).

touch /etc/skel/.Xauthority
chmod 600 /etc/skel/.Xauthority

id "$user_name" >/dev/null 2>&1 || useradd -m -s /bin/bash "$user_name"
echo "$user_name:$user_password" | chpasswd
chmod 700 "/home/$user_name"
usermod -aG sudo "$user_name"

# start-host enables its service with "sudo -k -- systemctl ...", and
# register-crd.sh has no terminal to type a password at.
echo "$user_name ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/10-crd-user
chmod 440 /etc/sudoers.d/10-crd-user

# ==============================================================================
# READY
# ==============================================================================

mkdir -p "$(dirname "$READY")"
date -Is > "$READY"
echo "NOTE: startup complete $(date -Is)"
