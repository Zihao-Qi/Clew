#!/bin/sh
# Draws Chrome's toolbar icon: the app's menu-bar daruma, laughing (face 5, user
# 2026-12-04), in the app icon's colours, so it reads on light and dark toolbars.
# Run again when App/Clew/DarumaImage.swift changes.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat "$here/../../App/Clew/DarumaImage.swift" "$here/toolbar-icon.swift" > "$work/render.swift"
swiftc -O "$work/render.swift" -o "$work/render" 2>/dev/null
for px in 16 32; do "$work/render" 5 "$px" "$here/../static/icons/toolbar-$px.png"; done
echo "Drew static/icons/toolbar-16.png and toolbar-32.png"
