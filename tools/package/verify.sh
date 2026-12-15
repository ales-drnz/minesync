#!/usr/bin/env bash
# Checks of one platform's package, without opening windows: signatures and
# checksums, package structure, version folder equal to the update manifest,
# launcher (--selftest), CLI (--version).
#
#   tools/package/verify.sh <platform> <outdir>
#
# MINESYNC_VERIFY_PUBKEY: public key (base64) to verify the signatures made
# by sign.sh; without it, everything except the signatures is checked.
#
# Linux: extracts the AppImage (--appimage-extract), checks glibc and tries
#   installing the starting version with the launcher, without DISPLAY or
#   WAYLAND_DISPLAY (the app cannot open windows and exits at once).
# Windows: silent per-user install into a temporary folder, checks launcher,
#   version, state.json and shortcut, then uninstalls.
# macOS: mounts the dmg read-only, checks ad-hoc signature, Info.plist,
#   architectures and bootstrap.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

[[ $# -eq 2 ]] || die "usage: $0 <platform> <outdir>"
PLATFORM=$1
OUT=$(cd "$2" && pwd)
VERSION=$(read_version)
NAME=$(download_name "$VERSION" "$PLATFORM")
[[ -f $OUT/$NAME ]] || die "missing $OUT/$NAME"
TMP=$(mktemp -d)
# on Windows the uninstaller may keep a file open for a little longer:
# cleanup must not make the verification fail
cleanup_tmp() { rm -rf "$TMP" 2>/dev/null || { sleep 2; rm -rf "$TMP" 2>/dev/null || true; }; }
trap cleanup_tmp EXIT

pub_get
verify_args=("$OUT" --version "$VERSION")
[[ -n ${MINESYNC_VERIFY_PUBKEY:-} ]] && verify_args+=(--pub "$MINESYNC_VERIFY_PUBKEY")
verify_release() { (cd "$REPO" && dart run tools/package/verify_release.dart "$@"); }

expect_selftest() {
	local out
	out=$("$@" --selftest)
	[[ $out == minesync-launcher\ build=*\ protocol=* ]] || die "--selftest: '$out'"
	log "launcher: $out"
}

expect_cli() {
	local out
	out=$("$1" --version)
	[[ $out == "minesync $VERSION" ]] || die "CLI --version: '$out'"
	log "CLI: $out"
}

check_cli_archive() {
	local a=$OUT/MineSync-$VERSION-$PLATFORM-cli list
	if [[ -f $a.tar.gz ]]; then
		list=$(tar -tzf "$a.tar.gz")
	elif [[ -f $a.zip ]]; then
		list=$(unzip -Z1 "$a.zip" 2>/dev/null || powershell.exe -NoProfile -Command \
			"Add-Type -A System.IO.Compression.FileSystem; [IO.Compression.ZipFile]::OpenRead('$(native_path "$a.zip")').Entries.FullName")
	else
		die "CLI archive missing"
	fi
	# Windows PowerShell's Compress-Archive writes paths with backslashes
	grep -Eq '(^|[/\\])minesync(\.exe)?[[:space:]]*$' <<<"$list" || die "CLI missing from the archive"
	grep -Eq '(^|[/\\])minesync-guard(\.exe)?[[:space:]]*$' <<<"$list" || die "guard missing from the archive"
	log "CLI archive: ok"
}

verify_linux() {
	local img=$OUT/$NAME root
	[[ -x $img ]] || die "$NAME is not executable"
	(cd "$TMP" && "$img" --appimage-extract >/dev/null)
	root=$TMP/squashfs-root
	[[ -x $root/AppRun && -f $root/$APP_ID_LINUX.desktop && -f $root/$APP_ID_LINUX.png ]] ||
		die "AppDir incomplete"
	grep -q "^StartupWMClass=$APP_ID_LINUX$" "$root/$APP_ID_LINUX.desktop" || die "StartupWMClass"
	expect_selftest "$root/AppRun"
	[[ -x $root/bootstrap/minesync-guard ]] || die "guard missing next to the app"
	expect_cli "$root/bootstrap/minesync"
	verify_release "${verify_args[@]}" --tree "$PLATFORM" "$root/bootstrap"
	check_glibc "$root"

	# Install the starting version, as on first start. No reachable display
	# (no DISPLAY or WAYLAND_DISPLAY, X11 backend, empty XDG_RUNTIME_DIR:
	# libwayland cannot even find wayland-0), so GTK opens no windows and the
	# app exits at once with an error: all that matters is that the launcher
	# copied bootstrap/ and wrote the state.
	local data=$TMP/data
	mkdir -p "$TMP/xdg-runtime"
	chmod 700 "$TMP/xdg-runtime"
	env -u DISPLAY -u WAYLAND_DISPLAY -u DBUS_SESSION_BUS_ADDRESS GDK_BACKEND=x11 XDG_RUNTIME_DIR="$TMP/xdg-runtime" \
		APPIMAGE="$img" APPDIR="$root" XDG_DATA_HOME="$data" MINESYNC_HEALTH_TIMEOUT_S=5 \
		timeout 60 "$root/AppRun" >"$TMP/launch.log" 2>&1 || true
	grep -q "installing the package version $VERSION" "$TMP/launch.log" ||
		die "the launcher did not install the starting version: $(cat "$TMP/launch.log")"
	grep -q "\"current\": \"$VERSION\"" "$data/MineSync/state.json" || die "state.json"
	verify_release "${verify_args[@]}" --tree "$PLATFORM" "$data/MineSync/versions/$VERSION"
	log "bootstrap installed in XDG_DATA_HOME/MineSync/versions/$VERSION"
}

verify_windows() {
	local setup=$OUT/$NAME dir=$TMP/MineSync i
	local lnk
	lnk="$(cygpath -u "$APPDATA")/Microsoft/Windows/Start Menu/Programs/MineSync.lnk"
	# Silent per-user install: no UAC prompt possible
	# (PrivilegesRequired=lowest), no window.
	MSYS2_ARG_CONV_EXCL='*' "$setup" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- \
		"/DIR=$(native_path "$dir")" "/LOG=$(native_path "$TMP/setup.log")" ||
		die "installation failed: $(cat "$TMP/setup.log" 2>/dev/null)"
	[[ -f $dir/MineSync.exe && -f $dir/MineSync.ico && -f $dir/unins000.exe ]] || die "installation incomplete"
	expect_selftest "$dir/MineSync.exe"
	verify_release "${verify_args[@]}" --pe-gui "$dir/MineSync.exe" --pe-gui "$dir/versions/$VERSION/minesync-launcher.exe" \
		--tree "$PLATFORM" "$dir/versions/$VERSION"
	[[ -f $dir/versions/$VERSION/minesync-guard.exe ]] || die "guard missing next to the app"
	expect_cli "$dir/versions/$VERSION/minesync.exe"
	tr -d '\r' <"$dir/state.json" | grep -q "\"current\": \"$VERSION\"" || die "state.json: $(cat "$dir/state.json")"
	[[ -f $lnk ]] || die "Start menu shortcut missing: $lnk"
	if grep -qi 'elevat\|administrator' "$TMP/setup.log"; then
		log "WARNING: the installer log mentions elevated privileges"
	fi
	log "installed in $dir, shortcut $lnk"

	MSYS2_ARG_CONV_EXCL='*' "$dir/unins000.exe" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART
	# The uninstaller copies itself to %TEMP% and exits at once: wait for it.
	for i in $(seq 1 60); do
		[[ ! -e $dir/MineSync.exe && ! -e $lnk ]] && break
		sleep 2
	done
	[[ ! -e $dir/MineSync.exe ]] || die "uninstall: MineSync.exe still present"
	[[ ! -e $dir/versions ]] || die "uninstall: versions still present"
	[[ ! -e $lnk ]] || die "uninstall: shortcut still present"
	log "uninstalled"
}

verify_macos() {
	# mnt stays global: the cleanup on exit uses it after the function ends
	local dmg=$OUT/$NAME arch
	MNT=$TMP/mnt
	local mnt=$MNT
	case $PLATFORM in macos-arm64) arch=arm64 ;; macos-x64) arch=x86_64 ;; esac
	mkdir -p "$mnt"
	hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$mnt" "$dmg" >/dev/null
	cleanup_tmp() {
		hdiutil detach "$MNT" -force >/dev/null 2>&1 || true
		rm -rf "$TMP"
	}
	local app=$mnt/MineSync.app
	[[ -L $mnt/Applications && $(readlink "$mnt/Applications") == /Applications ]] || die "link to Applications missing"
	codesign --verify --deep --strict --verbose=2 "$app"
	local plist=$app/Contents/Info.plist pb=/usr/libexec/PlistBuddy
	[[ $("$pb" -c 'Print :CFBundleIdentifier' "$plist") == "$APP_ID_MAC_LAUNCHER" ]] || die "CFBundleIdentifier"
	[[ $("$pb" -c 'Print :CFBundleExecutable' "$plist") == MineSync ]] || die "CFBundleExecutable"
	[[ $("$pb" -c 'Print :LSMinimumSystemVersion' "$plist") == 13.0 ]] || die "LSMinimumSystemVersion"
	# the stub answers --selftest through the launcher it runs
	expect_selftest "$app/Contents/MacOS/MineSync"
	expect_selftest "$app/Contents/MacOS/minesync-launcher"
	[[ $("$pb" -c 'Print :MineSyncAppIdentifier' "$plist") == "$APP_ID_MAC_APP" ]] || die "MineSyncAppIdentifier"
	local boot=$app/Contents/Resources/bootstrap inner
	inner=$boot/MineSync.app
	verify_release "${verify_args[@]}" --tree "$PLATFORM" "$boot"
	[[ $("$pb" -c 'Print :CFBundleIdentifier' "$inner/Contents/Info.plist") == "$APP_ID_MAC_APP" ]] || die "id of the inner app"
	[[ $("$pb" -c 'Print :LSMinimumSystemVersion' "$inner/Contents/Info.plist") == 13.0 ]] || die "inner LSMinimumSystemVersion"
	codesign --verify --deep --strict "$inner"
	local f
	for f in "$app/Contents/MacOS/MineSync" "$app/Contents/MacOS/minesync-launcher" \
		"$inner/Contents/MacOS/$APP_BINARY" \
		"$inner/Contents/MacOS/minesync-guard" "$inner/Contents/MacOS/minesync"; do
		[[ $(lipo -archs "$f") == "$arch" ]] || die "$f: architectures $(lipo -archs "$f")"
	done
	expect_cli "$inner/Contents/MacOS/minesync"
	log "dmg: ok"
}

case $PLATFORM in
linux-*) verify_linux ;;
windows-*) verify_windows ;;
macos-*) verify_macos ;;
*) die "unknown platform: $PLATFORM" ;;
esac
check_cli_archive
# Signatures, checksums and update archive (also without --tree).
verify_release "${verify_args[@]}"
log "$PLATFORM: package verified"
