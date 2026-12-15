#!/usr/bin/env bash
# Makes the README's mission 1 GIF (task R.5): records the clip scripted in
# tools/capture/readme_gif.gd with Godot's Movie Maker mode, then turns the
# frames into docs/media/m1_cabling_ping.gif.
#
#   tools/capture/make_readme_gif.sh [output.gif]
#
# Needs ffmpeg and gifsicle. With no display it runs Godot under xvfb-run.
# GODOT may point at the Godot binary. Recording in software rendering takes a
# couple of minutes.
set -euo pipefail
cd "$(dirname "$0")/../.."
GODOT="${GODOT:-godot}"
OUT="${1:-docs/media/m1_cabling_ping.gif}"
for tool in ffmpeg gifsicle; do
	command -v "$tool" >/dev/null || { echo "needs $tool" >&2; exit 2; }
done

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/frames" "$work/data" "$(dirname "$OUT")"

run=("$GODOT" --path . --resolution 1280x720 --fixed-fps 20
	--write-movie "$work/frames/frame.png" -s tools/capture/readme_gif.gd)
if [ -z "${DISPLAY:-}" ]; then
	run=(xvfb-run -a -s "-screen 0 1280x720x24" "${run[@]}")
fi
# A scratch user folder, so the recording neither reads nor changes real progress.
XDG_DATA_HOME="$work/data" "${run[@]}" >"$work/godot.log" 2>&1 || true
if ! grep -q "readme_gif: done" "$work/godot.log"; then
	cat "$work/godot.log" >&2
	echo "recording failed" >&2
	exit 1
fi

# 10 fps at 720 px wide, then lossy LZW: the moving 3D shots are most of the size.
ffmpeg -loglevel error -y -framerate 20 -i "$work/frames/frame%08d.png" \
	-vf "fps=10,scale=720:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" \
	"$work/clip.gif"
gifsicle -O3 --lossy=60 "$work/clip.gif" -o "$OUT"
echo "wrote $OUT ($(du -h "$OUT" | cut -f1))"
