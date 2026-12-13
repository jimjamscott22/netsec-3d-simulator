#!/usr/bin/env bash
# Packs the exports in build/ into release archives in dist/ (task R.3).
# Run tools/export_all.sh first. The release workflow runs both on a version tag.
#
#   tools/package_release.sh v1.0.0
#
# Writes, for version v1.0.0:
#   dist/NetSecSim-v1.0.0-windows.zip     NetSecSim.exe
#   dist/NetSecSim-v1.0.0-linux.tar.gz    NetSecSim.x86_64 (tar keeps it executable)
#   dist/NetSecSim-v1.0.0-web.zip         index.html and the files it loads
#   dist/SHA256SUMS.txt                   a checksum line per archive
# BUILD_DIR and DIST_DIR override build/ and dist/. The output path must be new.
set -euo pipefail
cd "$(dirname "$0")/.."
BUILD_DIR="${BUILD_DIR:-build}"
DIST_DIR="${DIST_DIR:-dist}"

version="${1:-}"
if ! [[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
	echo "usage: $0 vMAJOR.MINOR.PATCH[-PRERELEASE] (got '${version}')" >&2
	exit 2
fi

need() {
	[ -s "$BUILD_DIR/$1" ] || { echo "missing $BUILD_DIR/$1: run tools/export_all.sh first" >&2; exit 1; }
}
need windows/NetSecSim.exe
need linux/NetSecSim.x86_64
need web/index.html

# Creating the output directory exclusively protects existing files and
# prevents concurrent runs from writing into the same directory.
mkdir -p -- "$(dirname -- "$DIST_DIR")"
if ! mkdir -- "$DIST_DIR"; then
	echo "Cannot create output directory. Choose a new path with DIST_DIR." >&2
	exit 1
fi
dist="$(cd -- "$DIST_DIR" && pwd)"
base="NetSecSim-$version"

(cd "$BUILD_DIR/windows" && zip -q -X "$dist/$base-windows.zip" NetSecSim.exe)
chmod +x "$BUILD_DIR/linux/NetSecSim.x86_64"
tar -C "$BUILD_DIR/linux" -czf "$dist/$base-linux.tar.gz" NetSecSim.x86_64
# Everything the web export wrote, minus the .gdignore that export_all.sh adds.
(cd "$BUILD_DIR/web" && zip -q -X -r "$dist/$base-web.zip" . -x .gdignore)

(cd "$dist" && sha256sum "$base-windows.zip" "$base-linux.tar.gz" "$base-web.zip" > SHA256SUMS.txt)
ls -l "$dist"
