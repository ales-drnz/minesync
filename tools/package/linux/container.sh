#!/usr/bin/env bash
# Runs tools/package/desktop.sh inside an Ubuntu 20.04 container (glibc
# 2.31), with the repository and the output folder mounted at the same paths
# and the invoking user (created files stay theirs).
#
#   tools/package/linux/container.sh <linux-x64|linux-arm64> <outdir>
#
# Called by desktop.sh when MINESYNC_PKG_CONTAINER is set (the value is the
# base image; the Dockerfile next to it uses ubuntu:20.04).
# FLUTTER_VERSION: Flutter tag; by default the one in .github/workflows/ci.yml.
set -euo pipefail
source "$(dirname "$0")/../lib.sh"

[[ $# -eq 2 ]] || die "usage: $0 <platform> <outdir>"
platform=$1
mkdir -p "$2"
out=$(cd "$2" && pwd)
command -v docker >/dev/null || die "docker is needed"

base=${MINESYNC_PKG_CONTAINER:-ubuntu:20.04}
[[ $base == ubuntu:20.04 ]] || die "the Dockerfile is for ubuntu:20.04, not $base"
flutter_version=${FLUTTER_VERSION:-$(sed -n 's/^ *FLUTTER_VERSION: *"\(.*\)"/\1/p' "$REPO/.github/workflows/ci.yml" | head -1)}
[[ -n $flutter_version ]] || die "FLUTTER_VERSION unknown"
image=minesync-pkg-linux:$flutter_version

log "image $image (from $base)"
docker build --build-arg FLUTTER_VERSION="$flutter_version" -t "$image" "$PKG_DIR/linux"

# The download cache (appimagetool, runtime) stays in the repository, under
# build/, so it is reused from one build to the next.
docker run --rm \
	--user "$(id -u):$(id -g)" \
	-e HOME=/tmp/home \
	-e MINESYNC_IN_CONTAINER=1 \
	-e MINESYNC_UPDATE_PUBKEY \
	-e MINESYNC_GLIBC_CHECK \
	-e MINESYNC_SKIP_FLUTTER_BUILD \
	-e MINESYNC_NO_DOWNLOAD \
	-v "$REPO:$REPO" \
	-v "$out:$out" \
	-w "$REPO" \
	"$image" \
	bash -c 'mkdir -p "$HOME" && exec tools/package/desktop.sh "$1" "$2"' _ "$platform" "$out"
