#!/usr/bin/env bash
# Stamps a version tag into project.godot as application/config/version, which
# the main menu shows in its corner. The release workflow runs it on its own
# checkout before exporting; the committed project.godot has no version, so a
# build made from a checkout says "Development build".
#
#   tools/set_version.sh v1.0.0-rc.2     # writes config/version="1.0.0-rc.2"
#
# PROJECT_FILE overrides project.godot.
set -euo pipefail
cd "$(dirname "$0")/.."
PROJECT_FILE="${PROJECT_FILE:-project.godot}"

version="${1:-}"
if ! [[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
	echo "usage: $0 vMAJOR.MINOR.PATCH[-PRERELEASE] (got '${version}')" >&2
	exit 2
fi
number="${version#v}"
line="config/version=\"$number\""

if grep -q '^config/version=' "$PROJECT_FILE"; then
	sed -i "s|^config/version=.*|$line|" "$PROJECT_FILE"
elif grep -q '^config/name=' "$PROJECT_FILE"; then
	sed -i "/^config\/name=/a $line" "$PROJECT_FILE"
else
	echo "$PROJECT_FILE has no config/name line under [application]" >&2
	exit 1
fi
echo "$PROJECT_FILE: $line"
