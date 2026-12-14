#!/usr/bin/env bash
# Verifies a signed release folder (the output of tools/package/sign.sh)
# with the public key alone: SHA256SUMS matches the files, and SHA256SUMS.sig
# and every update/<platform>/manifest.json.sig are valid ed25519
# signatures. Needs OpenSSL >= 3.0; no SDK.
#
#   tools/verify_release.sh <folder> <base64 public key> [platform...]
#
# With platforms (linux-x64, windows-x64, …) it also checks that each one
# has its signed manifest.
set -euo pipefail

dir=${1:?usage: tools/verify_release.sh <folder> <base64 public key> [platform...]}
pub=${2:?the public key is missing}
shift 2
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# raw 32-byte key -> SubjectPublicKeyInfo DER (fixed ed25519 prefix)
printf '%s' "$pub" | base64 -d > "$tmp/raw" 2>/dev/null || { echo "public key is not base64" >&2; exit 1; }
[ "$(wc -c < "$tmp/raw")" -eq 32 ] || { echo "public key: expected 32 bytes" >&2; exit 1; }
{ printf '\x30\x2a\x30\x05\x06\x03\x2b\x65\x70\x03\x21\x00'; cat "$tmp/raw"; } > "$tmp/pub.der"
openssl pkey -pubin -inform DER -in "$tmp/pub.der" -out "$tmp/pub.pem"

verify() {
	local file=$1
	[ -f "$file.sig" ] || { echo "missing $file.sig" >&2; return 1; }
	tr -d '[:space:]' < "$file.sig" | base64 -d > "$tmp/sig"
	openssl pkeyutl -verify -pubin -inkey "$tmp/pub.pem" -rawin -in "$file" -sigfile "$tmp/sig" >/dev/null ||
		{ echo "invalid signature: $file" >&2; return 1; }
	echo "valid signature: $file"
}

[ -f "$dir/SHA256SUMS" ] || { echo "missing $dir/SHA256SUMS" >&2; exit 1; }
(cd "$dir" && sha256sum --strict -c SHA256SUMS)
verify "$dir/SHA256SUMS"

found=0
for m in "$dir"/update/*/manifest.json; do
	[ -f "$m" ] || continue
	verify "$m"
	found=$((found + 1))
done
for p in "$@"; do
	[ -f "$dir/update/$p/manifest.json" ] || { echo "missing update/$p/manifest.json" >&2; exit 1; }
done
echo "$found signed manifests, SHA256SUMS valid"
