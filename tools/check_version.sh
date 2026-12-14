#!/usr/bin/env bash
# Checks that there is a single version: VERSION at the repository root and
# the copies the Dart code must hold as constants (version of the hub, the
# CLI, the desktop app and the web UI, client user agents) plus the version
# of every workspace pubspec. Runs in tools/check.sh and in the release CI;
# needs no SDK.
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

# Constants: file, expression with one group that captures the version
consts=(
	"apps/hub/lib/src/config.dart|const String hubVersion = '([^']*)'"
	"apps/cli/lib/minesync_cli.dart|const String cliVersion = '([^']*)'"
	"apps/desktop/lib/src/state/session_state.dart|const String appVersion = '([^']*)'"
	"apps/hub_web/lib/src/shell/header.dart|const webVersion = '([^']*)'"
	"packages/ms_session/lib/src/session.dart|this.clientVersion = '([^']*)'"
)
for c in "${consts[@]}"; do
	f=${c%%|*}
	re=${c#*|}
	[ -f "$f" ] || { bad "$f does not exist"; continue; }
	found=$(sed -nE "s/.*$re.*/\1/p" "$f" | head -1)
	if [ -z "$found" ]; then
		bad "$f: constant not found ($re)"
	elif [ "$found" != "$version" ]; then
		bad "$f: $found"
	fi
done

# User agents and versions written as literals in the client code
# (minesync/<v>, minesync-cli/<v>, version: '<v>'), tests excluded
while IFS= read -r line; do
	v=$(sed -nE "s/.*(minesync(-cli)?\/|version: ')([0-9]+\.[0-9]+\.[0-9]+[0-9A-Za-z.-]*).*/\3/p" <<<"$line")
	[ -n "$v" ] && [ "$v" != "$version" ] && bad "$line"
done < <(grep -rnE "(minesync(-cli)?/|version: ')[0-9]+\.[0-9]+\.[0-9]+" \
	--include='*.dart' packages/*/lib apps/*/lib apps/*/bin 2>/dev/null || true)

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
