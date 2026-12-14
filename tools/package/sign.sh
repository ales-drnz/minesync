#!/usr/bin/env bash
# Signs a release prepared by tools/package/desktop.sh.
#
#   MINESYNC_UPDATE_KEY=<base64 seed> tools/package/sign.sh <outdir>
#
# - signs every <outdir>/update/*/manifest.json (-> manifest.json.sig);
# - writes <outdir>/SHA256SUMS ("<hex>  <name>", only the user downloads:
#   AppImage, setup.exe, dmg, CLI archives, hub binaries minesync-hub-* if
#   present) and SHA256SUMS.sig.
#
# MINESYNC_UPDATE_KEY is the format of `minesync_release keygen` (32-byte
# ed25519 seed in base64). The key goes only into a 0600 temporary file,
# never into the logs, and is deleted on exit.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

[[ $# -eq 1 ]] || die "usage: $0 <outdir>"
[[ -d $1 ]] || die "folder does not exist: $1"
OUT=$(cd "$1" && pwd)
[[ -n ${MINESYNC_UPDATE_KEY:-} ]] || die "MINESYNC_UPDATE_KEY is not set"

[[ -n ${MINESYNC_RELEASE:-} ]] || pub_get

keydir=$(mktemp -d)
trap 'rm -rf "$keydir"' EXIT
(
	umask 077
	printf '%s\n' "$MINESYNC_UPDATE_KEY" >"$keydir/signing.key"
)

shopt -s nullglob
manifests=("$OUT"/update/*/manifest.json)
for m in "${manifests[@]}"; do
	log "signing ${m#"$OUT"/}"
	release_tool sign --key "$keydir/signing.key" "$m"
done

downloads=()
for f in "$OUT"/MineSync-*.AppImage "$OUT"/MineSync-*-setup.exe "$OUT"/MineSync-*.dmg \
	"$OUT"/MineSync-*-cli.tar.gz "$OUT"/MineSync-*-cli.zip "$OUT"/minesync-hub-*; do
	[[ -f $f ]] && downloads+=("$f")
done
[[ ${#manifests[@]} -gt 0 || ${#downloads[@]} -gt 0 ]] || die "nothing to sign in $OUT"

sums=$OUT/SHA256SUMS
: >"$sums.tmp"
for f in "${downloads[@]}"; do
	printf '%s  %s\n' "$(sha256_of "$f")" "$(basename "$f")" >>"$sums.tmp"
done
LC_ALL=C sort -k2 "$sums.tmp" >"$sums"
rm -f "$sums.tmp"
release_tool sign --key "$keydir/signing.key" "$sums"
log "SHA256SUMS: ${#downloads[@]} files"
cat "$sums" >&2
