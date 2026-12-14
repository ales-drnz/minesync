#!/usr/bin/env bash
# Checks that the private update-signing key (base64 of the 32-byte ed25519
# seed, KEY) and the public one (base64, PUB) are a pair: signs a message
# with the first and verifies it with the second. Never prints the private
# key. Usage: KEY=... PUB=... tools/check_keys.sh
set -euo pipefail
: "${KEY:?KEY is missing}" "${PUB:?PUB is missing}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
umask 077
printf '%s' "$KEY" | base64 -d >"$tmp/seed" 2>/dev/null || { echo "private key: invalid base64" >&2; exit 1; }
printf '%s' "$PUB" | base64 -d >"$tmp/pub" 2>/dev/null || { echo "public key: invalid base64" >&2; exit 1; }
[ "$(wc -c <"$tmp/seed")" -eq 32 ] || { echo "private key: expected 32 bytes" >&2; exit 1; }
[ "$(wc -c <"$tmp/pub")" -eq 32 ] || { echo "public key: expected 32 bytes" >&2; exit 1; }
# ed25519 PKCS#8 and SubjectPublicKeyInfo around the 32 bytes
{ printf '302e020100300506032b657004220420' | xxd -r -p; cat "$tmp/seed"; } >"$tmp/key.der"
{ printf '302a300506032b6570032100' | xxd -r -p; cat "$tmp/pub"; } >"$tmp/pub.der"
openssl pkey -inform DER -in "$tmp/key.der" -out "$tmp/key.pem" 2>/dev/null
openssl pkey -pubin -inform DER -in "$tmp/pub.der" -out "$tmp/pub.pem" 2>/dev/null
printf 'minesync: key pair test\n' >"$tmp/msg"
openssl pkeyutl -sign -inkey "$tmp/key.pem" -rawin -in "$tmp/msg" -out "$tmp/sig"
if openssl pkeyutl -verify -pubin -inkey "$tmp/pub.pem" -rawin -in "$tmp/msg" -sigfile "$tmp/sig" >/dev/null 2>&1; then
	echo "signing keys: the private and the public key are a pair"
else
	echo "signing keys: the private key does NOT match the public one" >&2
	exit 1
fi
