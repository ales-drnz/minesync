# Common functions of the packaging scripts (to be included with `source`,
# not executed). Bash 3.2+ (macOS) and Git Bash on Windows.

# Repository root (tools/package/..).
PKG_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(cd "$PKG_DIR/../.." && pwd)

log() { printf '== %s\n' "$*" >&2; }
die() {
	printf 'error: %s\n' "$*" >&2
	exit 1
}

# The single product version (VERSION file at the root).
read_version() {
	local v
	v=$(tr -d ' \r\n' <"$REPO/VERSION")
	[[ $v =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || die "VERSION is not semver: '$v'"
	printf '%s' "$v"
}

# Numeric part (without pre-release): what Windows version resources and
# macOS CFBundleShortVersionString accept.
base_version() { printf '%s' "${1%%-*}"; }

# Integer, increasing build number: major*10000 + minor*100 + patch
# (0.1.0 -> 100). Stays below 65535 while major < 6, the Windows limit.
build_number() {
	local b major minor patch
	b=$(base_version "$1")
	IFS=. read -r major minor patch <<<"$b"
	printf '%d' $((major * 10000 + minor * 100 + patch))
}

# Hex SHA-256 of a file (sha256sum on Linux and Git Bash, shasum on macOS).
sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | cut -d' ' -f1
	else
		shasum -a 256 "$1" | cut -d' ' -f1
	fi
}

# Downloads $1 to $2 and checks that its SHA-256 is $3 (downloaded to a
# temporary file: a partial or tampered file never ends up in place).
fetch_verified() {
	local url=$1 dest=$2 want=$3 got
	if [[ -f $dest ]] && [[ $(sha256_of "$dest") == "$want" ]]; then return 0; fi
	mkdir -p "$(dirname "$dest")"
	log "downloading $url"
	curl -fsSL --retry 3 -o "$dest.part" "$url" || die "download failed: $url"
	got=$(sha256_of "$dest.part")
	if [[ $got != "$want" ]]; then
		rm -f "$dest.part"
		die "wrong checksum for $url: $got (expected $want)"
	fi
	mv "$dest.part" "$dest"
}

# Native path (C:\...) for Windows programs launched from Git Bash.
native_path() {
	if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi
}

# Runs the launcher's release tool (keygen, pack, sign, gui-subsystem).
# MINESYNC_RELEASE can point to an already compiled binary.
release_tool() {
	if [[ -n ${MINESYNC_RELEASE:-} ]]; then
		"$MINESYNC_RELEASE" "$@"
	else
		(cd "$REPO" && dart run apps/launcher/bin/minesync_release.dart "$@")
	fi
}

# pub get of the workspace (also needed after a container build, which leaves
# paths in .dart_tool that are only valid inside the container).
pub_get() {
	if command -v flutter >/dev/null 2>&1; then
		(cd "$REPO" && flutter pub get --enforce-lockfile >/dev/null)
	else
		(cd "$REPO" && dart pub get --enforce-lockfile >/dev/null)
	fi
}

# File names users download, for a version and platform.
download_name() {
	local v=$1 platform=$2
	case $platform in
	linux-*) printf 'MineSync-%s-%s.AppImage' "$v" "$platform" ;;
	windows-*) printf 'MineSync-%s-%s-setup.exe' "$v" "$platform" ;;
	macos-*) printf 'MineSync-%s-%s.dmg' "$v" "$platform" ;;
	*) die "unknown platform: $platform" ;;
	esac
}

# Newest accepted glibc (declared minimum: 2.31, Ubuntu 20.04 / Debian 11).
GLIBC_MAX=2.31

# Uses objdump to check that no ELF file in $1 asks for GLIBC_x.y symbols
# newer than GLIBC_MAX. Prints the maximum found.
check_glibc() {
	local dir=$1 worst=0.0 f v bad=0
	command -v objdump >/dev/null || die "objdump (binutils) is needed to check glibc"
	while IFS= read -r -d '' f; do
		head -c 4 "$f" 2>/dev/null | grep -q $'\x7fELF' || continue
		v=$(objdump -T "$f" 2>/dev/null | grep -o 'GLIBC_[0-9][0-9.]*' | sed 's/GLIBC_//' | sort -V | tail -1 || true)
		[[ -z $v ]] && continue
		if [[ $(printf '%s\n%s\n' "$v" "$GLIBC_MAX" | sort -V | tail -1) != "$GLIBC_MAX" ]]; then
			log "glibc $v required by ${f#"$dir"/}"
			bad=1
		fi
		[[ $(printf '%s\n%s\n' "$v" "$worst" | sort -V | tail -1) == "$v" ]] && worst=$v
	done < <(find "$dir" -type f -print0)
	log "highest glibc required: $worst (limit $GLIBC_MAX)"
	if [[ $bad == 1 ]]; then
		if [[ ${MINESYNC_GLIBC_CHECK:-error} == warn ]]; then
			log "WARNING: build not suitable for glibc $GLIBC_MAX (build with MINESYNC_PKG_CONTAINER=ubuntu:20.04)"
		else
			die "build not suitable for glibc $GLIBC_MAX: build with MINESYNC_PKG_CONTAINER=ubuntu:20.04"
		fi
	fi
}

# App identity (from the runner projects of apps/desktop).
APP_ID_LINUX=io.github.alesdrnz.minesync_desktop
APP_BINARY=minesync_desktop
# The macOS launcher (MineSync.app) has its own id: the Flutter app inside
# keeps the runner's, and two bundles with the same id confuse LaunchServices
# and notifications.
APP_ID_MAC_APP=io.github.alesdrnz.minesyncDesktop
APP_ID_MAC_LAUNCHER=io.github.alesdrnz.minesync
# AUMID of Windows toasts: local_notifier uses the app name.
APP_AUMID=MineSync
