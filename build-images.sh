#!/bin/bash

#
# Copyright (C) 2026 BLS-ISP
# SPDX-License-Identifier: GPL-3.0-or-later
#

# Terminate on error
set -e

# Prepare variables for later use
images=()
# The image will be pushed to GitHub container registry
repobase="${REPOBASE:-ghcr.io/bls-isp}"
repobase="${repobase,,}"
# Configure the image name
reponame="vaultwarden"
imagetag="${IMAGETAG:-latest}"

# Build hardened Vaultwarden server image (Alpine-based + latest OS security patches)
echo "Building ${repobase}/vaultwarden-server..."
buildah build \
    -f server/Containerfile \
    -t "${repobase}/vaultwarden-server" \
    server
images+=("${repobase}/vaultwarden-server")

# Build hardened Vaultwarden LDAP sync sidecar image (patched Ubuntu 24.04 runtime, without libssl-dev)
echo "Building ${repobase}/vaultwarden-ldap..."
buildah build \
    -f ldap/Containerfile \
    -t "${repobase}/vaultwarden-ldap" \
    ldap
images+=("${repobase}/vaultwarden-ldap")

# Reuse existing nodebuilder-vaultwarden container, to speed up builds
if ! buildah containers --format "{{.ContainerName}}" | grep -q nodebuilder-vaultwarden; then
    echo "Pulling NodeJS runtime..."
    buildah from --name nodebuilder-vaultwarden -v "${PWD}:/usr/src:Z" docker.io/library/node:22.24.0
fi

echo "Build static UI files with node..."
buildah run \
    --workingdir=/usr/src/ui \
    --env="NODE_OPTIONS=--openssl-legacy-provider" \
    nodebuilder-vaultwarden \
    sh -c "corepack enable && yarn install && yarn build"

# Stage imageroot cleanly: strip Python caches, enforce LF line endings, and set executable bits
tmp_imageroot="$(mktemp -d)"
cleanup() {
    rm -rf "${tmp_imageroot}"
    if [[ -n "${container:-}" ]]; then
        buildah rm "${container}" >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT

cp -a imageroot/. "${tmp_imageroot}/"
find "${tmp_imageroot}" -name "__pycache__" -type d -exec rm -rf {} +
find "${tmp_imageroot}" -name "*.pyc" -delete
find "${tmp_imageroot}" -type f -exec sed -i 's/\r$//' {} +
chmod +x \
    "${tmp_imageroot}"/actions/*/[0-9]* \
    "${tmp_imageroot}"/events/*/[0-9]* \
    "${tmp_imageroot}"/update-module.d/* \
    "${tmp_imageroot}"/bin/*

# Create a new empty container image
container=$(buildah from scratch)

# Add imageroot directory and UI bundle to the container image
buildah add "${container}" "${tmp_imageroot}" /imageroot
buildah add "${container}" ui/dist /ui
# Setup the entrypoint, ask to reserve one TCP port with the label and set a rootless container
buildah config --entrypoint=/ \
    --label="org.opencontainers.image.source=https://github.com/BLS-ISP/NS8-Vaultwarden" \
    --label="org.opencontainers.image.licenses=GPL-3.0-or-later" \
    --label="org.nethserver.authorizations=traefik@node:routeadm cluster:accountconsumer" \
    --label="org.nethserver.tcp-ports-demand=1" \
    --label="org.nethserver.rootfull=0" \
    --label="org.nethserver.min-core=3.0.0" \
    --label="org.nethserver.volumes=vaultwarden-data" \
    --label="org.nethserver.images=${repobase}/vaultwarden-server:${imagetag} ${repobase}/vaultwarden-ldap:${imagetag}" \
    "${container}"
# Commit the image
buildah commit "${container}" "${repobase}/${reponame}"
buildah rm "${container}"
container=""

# Append the module image URL last so runtime images are published first
images+=("${repobase}/${reponame}")

#
# Setup CI when pushing to Github.
# Warning! docker:// protocol expects lowercase letters (,,)
if [[ -n "${CI}" ]]; then
    # Set output value for Github Actions
    printf "images=%s\n" "${images[*],,}" >> "${GITHUB_OUTPUT}"
else
    # Just print info for manual push
    printf "Publish the images with:\n\n"
    for image in "${images[@],,}"; do printf "  buildah push %s docker://%s:%s\n" "${image}" "${image}" "${imagetag}" ; done
    printf "\n"
fi
