#!/usr/bin/env bash
# Exports every preset in export_presets.cfg into build/ (task R.1).
# Needs the Godot 4.7.2 export templates installed (Editor > Manage Export
# Templates, or unzip the .tpz into the user data folder's
# export_templates/4.7.2.stable/). GODOT may point at the Godot binary.
#
#   tools/export_all.sh            # release builds of all three platforms
#   tools/export_all.sh Web        # one preset
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"

declare -A OUT=(
	[Windows]=build/windows/NetSecSim.exe
	[Linux]=build/linux/NetSecSim.x86_64
	[Web]=build/web/index.html
)
presets=("$@")
[ ${#presets[@]} -eq 0 ] && presets=(Windows Linux Web)

# A fresh checkout has no import cache yet; exports need it.
[ -d .godot/imported ] || "$GODOT" --headless --import >/dev/null 2>&1 || true

# Keep Godot from importing the builds' icons as project assets.
mkdir -p build && touch build/.gdignore

for preset in "${presets[@]}"; do
	out="${OUT[$preset]:-}"
	if [ -z "$out" ]; then
		echo "unknown preset: $preset (expected Windows, Linux or Web)" >&2
		exit 2
	fi
	mkdir -p "$(dirname "$out")"
	echo "exporting $preset -> $out"
	"$GODOT" --headless --export-release "$preset" "$out"
	[ -s "$out" ] || { echo "$preset: no output at $out" >&2; exit 1; }
done
