#!/bin/bash
# Package the same artwork for local and public Mac builds before signing.
set -euo pipefail
app="${1:?Expected a staged app bundle}"
source_png="$(dirname "$0")/../iOS/App/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
iconset="$(dirname "$app")/SnapNote.iconset"
mkdir "$iconset"
trap 'rm -rf "$iconset"' EXIT
for size in 16 32 128 256 512; do
    name="$iconset/icon_${size}x${size}"
    sips -z "$size" "$size" "$source_png" --out "$name.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" "$source_png" --out "$name@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/SnapNote.icns"
