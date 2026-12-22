#!/usr/bin/env bash
# Prints the CHANGELOG.md section for a version tag: the lines under its
# "## [1.0.0-rc.2] - <date>" heading, up to the next "## [" heading or the
# link definitions at the bottom. The release workflow uses it as the release
# notes and refuses a tag that has no section, so every release is written down
# before it ships.
#
#   tools/changelog_notes.sh v1.0.0-rc.2
#
# CHANGELOG overrides CHANGELOG.md.
set -euo pipefail
cd "$(dirname "$0")/.."
CHANGELOG="${CHANGELOG:-CHANGELOG.md}"

version="${1:-}"
if ! [[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
	echo "usage: $0 vMAJOR.MINOR.PATCH[-PRERELEASE] (got '${version}')" >&2
	exit 2
fi
number="${version#v}"

notes="$(awk -v heading="## [$number]" '
	index($0, "## [") == 1 { if (found) exit; found = (index($0, heading) == 1) ; next }
	# The link definitions at the bottom ("[1.0.0]: https://...") end the last section.
	/^\[[^]]+\]: / { if (found) exit }
	found { print }
' "$CHANGELOG")"
# Drop the blank lines before the section; $(...) already drops those after it.
notes="$(printf '%s\n' "$notes" | sed -e '/./,$!d')"
if [ -z "$notes" ]; then
	echo "$CHANGELOG has no section for $number. Rename \"## [Unreleased]\" to \"## [$number] - $(date -u +%F)\" add a new empty Unreleased section above it, and add a [$number] link at the bottom." >&2
	exit 1
fi
printf '%s\n' "$notes"
