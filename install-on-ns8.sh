#!/bin/bash

#
# Direct Build & Install Script for NethServer 8 (NS8)
# Run this script as root directly on your NethServer 8 leader/worker node.
# Usage:
#   bash install-on-ns8.sh [NODE_ID] [VERSION_TAG]
#

set -e

NODE_ID="${1:-1}"
export REPOBASE="${REPOBASE:-ghcr.io/bls-isp}"
export IMAGETAG="${2:-1.0.0}"
IMAGE_URL="${REPOBASE}/vaultwarden:${IMAGETAG}"

echo "============================================================"
echo " Building NethServer 8 Vaultwarden Module (${IMAGE_URL})"
echo "============================================================"

for cmd in buildah podman add-module; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "ERROR: '$cmd' not found. Please run this script as root on your NethServer 8 node." >&2
        exit 1
    fi
done

# Remove previous local module images if present so add-module picks up the fresh build
for img in vaultwarden vaultwarden-server vaultwarden-ldap; do
    podman rmi -f "${REPOBASE}/${img}:${IMAGETAG}" "${REPOBASE}/${img}:latest" 2>/dev/null || true
done

# Build the module and runtime images locally and tag with SemVer
bash ./build-images.sh
for img in vaultwarden vaultwarden-server vaultwarden-ldap; do
    podman tag "${REPOBASE}/${img}:latest" "${REPOBASE}/${img}:${IMAGETAG}"
done

echo "============================================================"
echo " Installing Vaultwarden Module (${IMAGE_URL}) on Node ${NODE_ID}..."
echo "============================================================"

add-module "${IMAGE_URL}" "${NODE_ID}"

echo "============================================================"
echo " Installation complete!"
echo " Open your NethServer 8 Cluster Admin UI -> Settings -> Vaultwarden"
echo " to configure your hostname, Let's Encrypt, Admin Panel, LDAP, and Push."
echo "============================================================"
