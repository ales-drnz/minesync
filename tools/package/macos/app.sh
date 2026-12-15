# MineSync.app and dmg for macOS (included by desktop.sh: uses VERSION,
# BASE_VERSION, BUILD_NUMBER, PLATFORM, WORK, OUT, REPO, PKG_DIR and
# pack_payload).
#
#   MineSync.app/                         the launcher (id io.github.alesdrnz.minesync)
#     Contents/Info.plist                 LSUIElement: no Dock icon for the
#                                         launcher, the real app shows it
#     Contents/MacOS/MineSync             native stub (apps/launcher/macos/
#                                         MineSync.swift): the process
#                                         LaunchServices knows, it handles
#                                         the reopen event and runs:
#     Contents/MacOS/minesync-launcher    the launcher, AOT-compiled
#     Contents/Resources/MineSync.icns
#     Contents/Resources/bootstrap/       complete version folder:
#       MineSync.app/                     the Flutter app (runner id), with
#         Contents/MacOS/minesync_desktop minesync-guard and minesync next to it
#       .manifest.json
#
# The launcher copies bootstrap/ into ~/Library/Application Support/MineSync/
# versions/<v>/ and starts MineSync.app/Contents/MacOS/minesync_desktop from
# there.
#
# Ad-hoc signature (codesign -s -): no Apple certificate, but on Apple
# Silicon the kernel does not run unsigned arm64 code, and every change to
# the bundle (Info.plist, guard and CLI added, architectures removed)
# invalidates the one the linker applied. Signing goes from the inside out.

FLUTTER_APP=$REPO/apps/desktop/build/macos/Build/Products/Release/$APP_BINARY.app
case $PLATFORM in
macos-arm64) MAC_ARCH=arm64 ;;
macos-x64) MAC_ARCH=x86_64 ;;
esac
MAC_MIN=13.0
PLISTBUDDY=/usr/libexec/PlistBuddy

plist_set() { # file key type value
	"$PLISTBUDDY" -c "Set :$2 $4" "$1" 2>/dev/null || "$PLISTBUDDY" -c "Add :$2 $3 $4" "$1"
}

adhoc_sign() {
	codesign --force --sign - --timestamp=none "$@"
}

assemble_version() {
	[[ -d $FLUTTER_APP ]] || die "Flutter app missing: $FLUTTER_APP"
	local app=$WORK/version/MineSync.app
	# The Flutter release build is universal: only the platform's architecture
	# is kept (ditto --arch thins the Mach-O files, half the size).
	ditto --arch "$MAC_ARCH" "$FLUTTER_APP" "$app"
	local plist=$app/Contents/Info.plist
	plist_set "$plist" CFBundleName string MineSync
	plist_set "$plist" CFBundleDisplayName string MineSync
	plist_set "$plist" LSMinimumSystemVersion string "$MAC_MIN"
	cp "$WORK/bin/minesync-guard" "$WORK/bin/minesync" "$app/Contents/MacOS/"
	chmod 755 "$app/Contents/MacOS/minesync-guard" "$app/Contents/MacOS/minesync"
	adhoc_sign "$app/Contents/MacOS/minesync-guard" "$app/Contents/MacOS/minesync"
	adhoc_sign --deep --entitlements "$REPO/apps/desktop/macos/Runner/Release.entitlements" "$app"
	codesign --verify --deep --strict "$app"
	local a
	a=$(lipo -archs "$app/Contents/MacOS/$APP_BINARY")
	[[ $a == "$MAC_ARCH" ]] || die "app architectures: '$a' (expected $MAC_ARCH)"
	pack_payload "MineSync.app/Contents/MacOS/$APP_BINARY"
}

write_launcher_plist() {
	cat >"$1" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>MineSync</string>
	<key>CFBundleIconFile</key>
	<string>MineSync</string>
	<key>CFBundleIdentifier</key>
	<string>$APP_ID_MAC_LAUNCHER</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>MineSync</string>
	<key>CFBundleDisplayName</key>
	<string>MineSync</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>$BASE_VERSION</string>
	<key>CFBundleVersion</key>
	<string>$BUILD_NUMBER</string>
	<key>LSMinimumSystemVersion</key>
	<string>$MAC_MIN</string>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.games</string>
	<key>LSUIElement</key>
	<true/>
	<key>MineSyncAppIdentifier</key>
	<string>$APP_ID_MAC_APP</string>
	<key>NSHumanReadableCopyright</key>
	<string>BSD-3-Clause</string>
</dict>
</plist>
EOF
}

build_package() {
	local app=$WORK/MineSync.app
	rm -rf "$app"
	mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
	swiftc -O -parse-as-library -target "$MAC_ARCH-apple-macos$MAC_MIN" \
		-o "$app/Contents/MacOS/MineSync" "$REPO/apps/launcher/macos/MineSync.swift"
	cp "$WORK/bin/minesync-launcher" "$app/Contents/MacOS/minesync-launcher"
	chmod 755 "$app/Contents/MacOS/MineSync" "$app/Contents/MacOS/minesync-launcher"
	cp "$REPO/packages/ms_ui/assets/brand/MineSync.icns" "$app/Contents/Resources/MineSync.icns"
	ditto "$WORK/version" "$app/Contents/Resources/bootstrap"
	write_launcher_plist "$app/Contents/Info.plist"
	plutil -lint "$app/Contents/Info.plist" >/dev/null
	printf 'APPL????' >"$app/Contents/PkgInfo"
	# The inner app is already signed and sealed as a resource of the launcher.
	# The Dart launcher is not the main executable: codesign --deep does not
	# reach it, it is signed first.
	adhoc_sign "$app/Contents/MacOS/minesync-launcher"
	adhoc_sign --deep "$app"
	codesign --verify --deep --strict --verbose=2 "$app"

	local stage=$WORK/dmg dest i
	dest=$OUT/$(download_name "$VERSION" "$PLATFORM")
	rm -rf "$stage" "$dest"
	mkdir -p "$stage"
	ditto "$app" "$stage/MineSync.app"
	ln -s /Applications "$stage/Applications"
	# hdiutil on the runners sometimes answers "Resource busy": retry.
	for i in 1 2 3; do
		if hdiutil create -volname MineSync -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$dest"; then
			return 0
		fi
		log "hdiutil create failed (attempt $i)"
		sleep 5
	done
	die "dmg not created"
}
