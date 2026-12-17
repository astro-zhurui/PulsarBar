#!/usr/bin/env bash
set -euo pipefail

# Only artwork changes require librsvg. Normal builds use the checked-in ICNS.
cd "$(dirname "${BASH_SOURCE[0]}")/../Resources"
if ! command -v rsvg-convert >/dev/null; then
  echo "Regenerating the PulsarBar icon requires rsvg-convert (brew install librsvg)." >&2
  exit 1
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/PulsarBar-icon.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
iconset="$work/AppIcon.iconset"
mkdir "$iconset"

# Render once per design, then downsample for antialiased edges at small sizes.
rsvg-convert -w 1024 AppIcon.svg -o "$work/AppIcon-1024.png"
rsvg-convert -w 256 AppIcon-small.svg -o "$work/small.png"
for pt in 16 32 128 256 512; do
  source_png="$work/AppIcon-1024.png"
  if (( pt <= 32 )); then
    source_png="$work/small.png"
  fi
  name="$iconset/icon_${pt}x${pt}"
  sips -Z "$pt" "$source_png" --out "$name.png" >/dev/null
  sips -Z "$((pt * 2))" "$source_png" --out "$name@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$work/AppIcon.icns"
mv "$work/AppIcon-1024.png" "$work/AppIcon.icns" .
