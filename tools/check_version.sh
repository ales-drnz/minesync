#!/usr/bin/env bash
# Checks that there is a single version: VERSION at the repository root, the
# one constant of the Dart code (minesyncVersion in ms_protocol) and the
# version of every workspace pubspec. A version typed by hand anywhere else in
# the code is an error, even if it is the right one. Runs in tools/check.sh
# and in the release CI; needs no SDK.
#
#   tools/check_version.sh [--tag <vX.Y.Z>]
set -euo pipefail
cd "$(dirname "$0")/.."

version=$(tr -d '[:space:]' < VERSION)
if ! [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
	echo "VERSION is not a semver: '$version'" >&2
	exit 1
fi
errors=0
bad() {
	echo "version differs from VERSION ($version): $*" >&2
	errors=$((errors + 1))
}

if [ "${1:-}" = --tag ]; then
	tag=${2:?--tag needs a value}
	[ "$tag" = "v$version" ] || bad "tag $tag (expected v$version)"
fi

# The constant that all the code uses
const=packages/ms_protocol/lib/src/version.dart
found=$(sed -nE "s/^const String minesyncVersion = '([^']*)';/\1/p" "$const")
[ "$found" = "$version" ] || bad "$const: ${found:-constant not found}"

# What the packages of the workspace ask of each other: another minor version
# here and `pub get` finds no solution
while IFS= read -r line; do
	bad "constraint of a workspace package: $line"
done < <(grep -rnE --include=pubspec.yaml '^  (ms_[a-z0-9_]+|minesync[a-z_]*): \^' apps packages tools |
	grep -vF "^${version%.*}." || true)

# Versions typed by hand: the current one in quotes, a user agent
# (minesync/<v>, minesync-cli/<v>, minesync-desktop/<v>) or anything called
# "version" set to a literal. Test doubles (lib/testing) are excluded.
semver='[0-9]+\.[0-9]+\.[0-9]+'
while IFS= read -r line; do
	bad "typed by hand, use minesyncVersion: $line"
done < <(grep -rnE --include='*.dart' --exclude-dir=testing \
	"['\"]${version//./\\.}['\"]|minesync(-[a-z]+)*/$semver|[vV]ersion['\"]? *[:=] *['\"]$semver" \
	packages/*/lib apps/*/lib apps/*/bin 2>/dev/null | grep -v "^$const:" || true)

# pubspecs of the workspace members
for p in packages/*/pubspec.yaml apps/*/pubspec.yaml; do
	v=$(sed -nE 's/^version: *([^ ]+).*/\1/p' "$p" | head -1)
	# Flutter accepts 0.1.0+3: the part before the + is what counts
	[ "${v%%+*}" = "$version" ] || bad "$p: version ${v:-missing}"
done

if [ $errors -gt 0 ]; then
	echo "$errors differences: align them with VERSION" >&2
	exit 1
fi
echo "version $version consistent"
