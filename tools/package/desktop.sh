#!/usr/bin/env bash
# MineSync desktop package for one platform.
#
#   tools/package/desktop.sh <platform> <outdir>
#
# <platform>: linux-x64 linux-arm64 windows-x64 macos-arm64 macos-x64. Runs
# on the system and architecture of the platform (no cross-compilation; Git
# Bash on Windows). Builds the Flutter app (release, update public key from
# MINESYNC_UPDATE_PUBKEY), guard, CLI and launcher, and writes to <outdir>:
#   MineSync-<v>-<platform>.AppImage | -windows-x64-setup.exe | .dmg
#   MineSync-<v>-<platform>-cli.tar.gz | .zip     CLI + guard
#   update/<platform>/manifest.json + archive     update (NOT signed:
#                                                 tools/package/sign.sh signs it)
#
# Variables:
#   MINESYNC_UPDATE_PUBKEY    ed25519 public key (base64); without it the app
#                             does not self-update (warning only)
#   MINESYNC_PKG_CONTAINER    Linux: "auto" (default: ubuntu:20.04 with docker
#                             if the local glibc is newer than 2.31),
#                             "ubuntu:20.04" or "none" (build here)
#   MINESYNC_GLIBC_CHECK      Linux: "error" (default) or "warn" if a binary
#                             asks for a glibc newer than 2.31
#   MINESYNC_SKIP_FLUTTER_BUILD=1   reuse the existing Flutter build
#   MINESYNC_NO_DOWNLOAD=1    Linux: no appimagetool, stop at the AppDir
#   MINESYNC_APPIMAGETOOL     Linux: existing appimagetool (instead of
#                             downloading the pinned one)
set -euo pipefail
source "$(dirname "$0")/lib.sh"

[[ $# -eq 2 ]] || die "usage: $0 <platform> <outdir>"
PLATFORM=$1
case $PLATFORM in
linux-x64 | linux-arm64 | windows-x64 | macos-arm64 | macos-x64) ;;
*) die "unknown platform: $PLATFORM" ;;
esac
mkdir -p "$2"
OUT=$(cd "$2" && pwd)

# Linux in a container (glibc 2.31): this script is re-entered inside the
# image, with the same repository and output folder. By default ("auto") the
# container is used if the local glibc is newer than 2.31 and docker exists;
# "none" builds here.
if [[ $PLATFORM == linux-* && -z ${MINESYNC_IN_CONTAINER:-} ]]; then
	container=${MINESYNC_PKG_CONTAINER:-auto}
	if [[ $container == auto ]]; then
		host_glibc=$(getconf GNU_LIBC_VERSION 2>/dev/null | awk '{print $2}')
		container=none
		if [[ $(printf '%s\n%s\n' "${host_glibc:-0}" "$GLIBC_MAX" | sort -V | tail -1) != "$GLIBC_MAX" ]] &&
			command -v docker >/dev/null 2>&1; then
			container=ubuntu:20.04
		fi
	fi
	if [[ $container != none ]]; then
		MINESYNC_PKG_CONTAINER=$container exec "$PKG_DIR/linux/container.sh" "$PLATFORM" "$OUT"
	fi
fi

VERSION=$(read_version)
BASE_VERSION=$(base_version "$VERSION")
BUILD_NUMBER=$(build_number "$VERSION")

# --- preliminary checks --------------------------------------------------------

host_platform() {
	local os arch
	case $(uname -s) in
	Linux) os=linux ;;
	Darwin) os=macos ;;
	MINGW* | MSYS* | CYGWIN*) os=windows ;;
	*) die "unsupported system: $(uname -s)" ;;
	esac
	case $(uname -m) in
	x86_64 | amd64) arch=x64 ;;
	aarch64 | arm64) arch=arm64 ;;
	*) die "unsupported architecture: $(uname -m)" ;;
	esac
	printf '%s-%s' "$os" "$arch"
}
HOST=$(host_platform)
[[ $HOST == "$PLATFORM" ]] || die "$PLATFORM is built on $PLATFORM (here: $HOST)"

# The version constants in the code must match VERSION: the app shows it and
# sends it to the hub, the launcher uses the one of the folder.
for f in apps/desktop/lib/src/state/session_state.dart:appVersion apps/cli/lib/minesync_cli.dart:cliVersion; do
	file=${f%%:*} name=${f##*:}
	got=$(sed -n "s/^const String $name = '\(.*\)';/\1/p" "$REPO/$file")
	[[ $got == "$VERSION" ]] || die "$file: $name = '$got', VERSION = '$VERSION'"
done

if [[ -z ${MINESYNC_UPDATE_PUBKEY:-} ]]; then
	log "WARNING: MINESYNC_UPDATE_PUBKEY is empty, the app will not self-update"
fi

WORK=$REPO/build/package/$PLATFORM
rm -rf "$WORK"
mkdir -p "$WORK/bin" "$WORK/version"
EXE=""
[[ $PLATFORM == windows-* ]] && EXE=.exe

log "MineSync $VERSION for $PLATFORM -> $OUT"

# --- build ---------------------------------------------------------------------

(cd "$REPO" && flutter pub get --enforce-lockfile)

case $PLATFORM in
linux-*) FLUTTER_TARGET=linux ;;
windows-*) FLUTTER_TARGET=windows ;;
macos-*) FLUTTER_TARGET=macos ;;
esac
if [[ -z ${MINESYNC_SKIP_FLUTTER_BUILD:-} ]]; then
	# The CMake cache of a build made outside the container (other compiler,
	# other Flutter SDK) cannot be reused.
	[[ -n ${MINESYNC_IN_CONTAINER:-} ]] && rm -rf "$REPO/apps/desktop/build/linux"
	log "flutter build $FLUTTER_TARGET"
	(cd "$REPO/apps/desktop" && flutter build "$FLUTTER_TARGET" --release \
		--dart-define=MINESYNC_UPDATE_PUBKEY="${MINESYNC_UPDATE_PUBKEY:-}" \
		--build-name="$BASE_VERSION" --build-number="$BUILD_NUMBER")
fi

log "guard, CLI and launcher"
(
	cd "$REPO"
	dart compile exe apps/guard/bin/minesync_guard.dart -o "$WORK/bin/minesync-guard$EXE"
	dart compile exe apps/cli/bin/minesync_cli.dart -o "$WORK/bin/minesync$EXE"
	dart compile exe apps/launcher/bin/minesync_launcher.dart -o "$WORK/bin/minesync-launcher$EXE"
	# The release tool is compiled only once (pack here, sign later).
	dart compile exe apps/launcher/bin/minesync_release.dart -o "$WORK/bin/minesync_release$EXE"
)
export MINESYNC_RELEASE=$WORK/bin/minesync_release$EXE
"$WORK/bin/minesync-launcher$EXE" --selftest
"$WORK/bin/minesync$EXE" --version

# --- per-system steps ------------------------------------------------------------

# Packs $WORK/version as an update in $OUT/update/<platform>/ and copies the
# manifest into the folder (making it a complete version folder, the one the
# package installs). Pack always signs: a throwaway key is used and the
# signature is discarded; the real one is added by sign.sh over the same
# manifest bytes.
pack_payload() {
	local entry=$1 launcher=${2:-}
	local keydir=$WORK/throwaway-key dest=$OUT/update/$PLATFORM
	rm -rf "$dest" "$keydir"
	release_tool keygen --out "$keydir" >/dev/null
	local args=(pack --key "$keydir/signing.key" --version "$VERSION" --platform "$PLATFORM"
		--entry "$entry" --src "$WORK/version" --out "$OUT")
	[[ -n $launcher ]] && args+=(--launcher "$launcher")
	release_tool "${args[@]}"
	rm -rf "$keydir" "$dest/manifest.json.sig"
	cp "$dest/manifest.json" "$WORK/version/.manifest.json"
}

# Archive of the CLI alone (minesync + guard) for those who use it without the app.
cli_archive() {
	local name=MineSync-$VERSION-$PLATFORM-cli dir=$WORK/cli
	rm -rf "$dir"
	mkdir -p "$dir/$name"
	cp "$WORK/bin/minesync$EXE" "$WORK/bin/minesync-guard$EXE" "$REPO/LICENSE" "$dir/$name/"
	if [[ $PLATFORM == windows-* ]]; then
		rm -f "$OUT/$name.zip"
		powershell.exe -NoProfile -NonInteractive -Command \
			"Compress-Archive -Path '$(native_path "$dir/$name")' -DestinationPath '$(native_path "$OUT/$name.zip")'"
	else
		tar -C "$dir" -czf "$OUT/$name.tar.gz" "$name"
	fi
}

case $PLATFORM in
linux-*) source "$PKG_DIR/linux/appimage.sh" ;;
windows-*) source "$PKG_DIR/windows/installer.sh" ;;
macos-*) source "$PKG_DIR/macos/app.sh" ;;
esac

assemble_version # version folder in $WORK/version, then pack_payload
build_package    # user download in $OUT
cli_archive

log "done:"
(cd "$OUT" && find . -maxdepth 3 -type f ! -path './.*' | sort) >&2
