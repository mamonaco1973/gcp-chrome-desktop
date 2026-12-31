#!/bin/bash
set -euo pipefail

# ================================================================================
# Base Package Installation
# ================================================================================
# Installs the utilities the other provisioning scripts and the boot script
# rely on:
#   - jq         : parsing Secret Manager JSON at boot
#   - curl / git : downloads
#   - packagekit : referenced by the polkit rule in xrdp.sh
#   - unzip / less / nano / vim : basic utilities
#
# gcloud is already in Google's Ubuntu image, as a snap, so snap stays.
# ================================================================================

export DEBIAN_FRONTEND=noninteractive

# The VM's own first-boot work uses apt too; let it finish.
cloud-init status --wait || true

# security.ubuntu.com can be slow or unreachable from Google Cloud. The
# image's own regional mirror carries the same security updates.
SOURCES=/etc/apt/sources.list.d/ubuntu.sources
MIRROR=$(grep -m1 -o 'http://[a-z0-9-]*\.gce\.archive\.ubuntu\.com' \
  "$SOURCES" || true)
if [ -n "$MIRROR" ]; then
  sed -i "s|http://security.ubuntu.com|$MIRROR|" "$SOURCES"
fi

apt-get update -y
apt-get install -y less unzip jq curl git nano vim packagekit
