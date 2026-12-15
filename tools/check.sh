#!/usr/bin/env bash
# Workspace checks: format, analysis and the tests of every package.
# The same script runs locally and on CI.
set -euo pipefail
cd "$(dirname "$0")/.."

# Fixed time zone: the goldens show local times and must match between
# this PC and CI.
export TZ=UTC

tools/check_version.sh

flutter pub get --enforce-lockfile

# The hub Dockerfile copies the pubspecs one by one: every workspace member
# must be there, or the image's pub get fails.
for m in $(sed -n 's/^  - //p' pubspec.yaml); do
	grep -q "^COPY $m/pubspec.yaml $m/$" deploy/Dockerfile || {
		echo "deploy/Dockerfile: missing COPY $m/pubspec.yaml" >&2
		exit 1
	}
done
dart format --output=none --set-exit-if-changed packages apps tools
dart analyze --fatal-infos packages apps tools/e2e

# Flutter packages are tested with flutter test, the others with dart test.
for pubspec in packages/*/pubspec.yaml apps/*/pubspec.yaml tools/e2e/pubspec.yaml; do
	dir=$(dirname "$pubspec")
	[ -d "$dir/test" ] || continue
	echo "== $dir"
	if grep -q 'sdk: flutter' "$pubspec"; then
		(cd "$dir" && flutter test)
	else
		(cd "$dir" && dart test)
	fi
done

# The web UI also runs compiled to JavaScript, where bit shifts are 32-bit
# and products beyond 2^53 lose digits: these tests are repeated there.
if command -v node >/dev/null; then
	echo "== packages/ms_protocol (JavaScript)"
	(cd packages/ms_protocol && dart test -p node test/web_arith_test.dart)
fi
