#!/bin/sh
# Draws icons/logo.icns from icons/logo.svg, with the margin that macOS leaves around an icon.
# Needs rsvg-convert (brew install librsvg).
set -eu
cd "$(dirname "$0")/.."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
set="$work/logo.iconset"
mkdir "$set"
{
	echo '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024"><svg x="100" y="100" width="824" height="824" viewBox="0 0 100 100">'
	sed 's/^<svg[^>]*>//; s/<\/svg>$//' icons/logo.svg
	echo '</svg></svg>'
} >"$work/icon.svg"
for size in 16 32 128 256 512; do
	rsvg-convert -w $size -h $size "$work/icon.svg" -o "$set/icon_${size}x$size.png"
	rsvg-convert -w $((size * 2)) -h $((size * 2)) "$work/icon.svg" -o "$set/icon_${size}x$size@2x.png"
done
iconutil -c icns "$set" -o icons/logo.icns
