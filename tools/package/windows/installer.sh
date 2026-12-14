# Per-user Windows installer (included by desktop.sh: uses VERSION,
# BASE_VERSION, PLATFORM, WORK, OUT, REPO, PKG_DIR and pack_payload).
#
# Installs into %LOCALAPPDATA%\MineSync without administrator rights:
#   MineSync.exe                    launcher (GUI subsystem, no console)
#   MineSync.ico                    shortcut icon (the launcher has none)
#   state.json                      current = installed version
#   versions\<v>\                   complete version folder:
#     minesync_desktop.exe, *.dll, data\   Flutter bundle
#     minesync-guard.exe, minesync.exe     next to the app executable
#     minesync-launcher.exe                launcher of the version (the launcher
#                                          updates itself from here, after --selftest)
#     .manifest.json
# and the "MineSync" Start menu shortcut with AUMID "MineSync" (the one of
# local_notifier toasts, see apps/desktop/lib/src/platform/desktop_notifications.dart).

FLUTTER_BUNDLE=$REPO/apps/desktop/build/windows/x64/runner/Release
# Inno Setup version if the runner lacks it (windows-latest has 6.7.1).
INNO_VERSION=6.7.1

assemble_version() {
	[[ -f $FLUTTER_BUNDLE/$APP_BINARY.exe ]] || die "Flutter bundle missing: $FLUTTER_BUNDLE"
	cp -r "$FLUTTER_BUNDLE/." "$WORK/version/"
	cp "$WORK/bin/minesync-guard.exe" "$WORK/bin/minesync.exe" "$WORK/version/"
	# Launcher without a console window, before copying it anywhere.
	release_tool gui-subsystem "$WORK/bin/minesync-launcher.exe"
	cp "$WORK/bin/minesync-launcher.exe" "$WORK/version/minesync-launcher.exe"
	pack_payload "$APP_BINARY.exe" minesync-launcher.exe
}

find_iscc() {
	local c
	for c in "${ISCC:-}" "/c/Program Files (x86)/Inno Setup 6/ISCC.exe" "/c/Program Files/Inno Setup 6/ISCC.exe"; do
		[[ -n $c && -f $c ]] && {
			printf '%s' "$c"
			return 0
		}
	done
	command -v iscc 2>/dev/null || command -v ISCC 2>/dev/null || return 1
}

build_package() {
	local iscc
	if ! iscc=$(find_iscc); then
		log "Inno Setup missing: installing $INNO_VERSION with choco"
		choco install innosetup --version "$INNO_VERSION" -y --no-progress >&2
		iscc=$(find_iscc) || die "ISCC.exe not found"
	fi
	local stage=$WORK/installer
	rm -rf "$stage"
	mkdir -p "$stage"
	cp "$WORK/bin/minesync-launcher.exe" "$stage/MineSync.exe"
	cp "$REPO/apps/desktop/windows/runner/resources/app_icon.ico" "$stage/MineSync.ico"
	local name
	name=$(download_name "$VERSION" "$PLATFORM")
	rm -f "$OUT/$name"
	# MSYS2_ARG_CONV_EXCL: Git Bash must not turn /DName=... into paths.
	MSYS2_ARG_CONV_EXCL='*' "$iscc" /Q \
		"/DAppVersion=$VERSION" \
		"/DAppBaseVersion=$BASE_VERSION" \
		"/DStageDir=$(native_path "$stage")" \
		"/DVersionDir=$(native_path "$WORK/version")" \
		"/DLicenseFile=$(native_path "$REPO/LICENSE")" \
		"/DOutputDir=$(native_path "$OUT")" \
		"/DOutputBaseName=${name%.exe}" \
		"/DAppAumid=$APP_AUMID" \
		"$(native_path "$PKG_DIR/windows/minesync.iss")"
	[[ -f $OUT/$name ]] || die "installer not created: $OUT/$name"
}
