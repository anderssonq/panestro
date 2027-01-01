#!/bin/sh
# Makes the download of a release: build/Panestro-X.Y.Z.zip and its SHA-256.
# With a "Developer ID Application" certificate it signs for other Macs, and with PANESTRO_NOTARY_PROFILE (a profile of
# `xcrun notarytool store-credentials`) Apple checks it too. Without them it signs ad hoc, and macOS warns on
# the first start. It never uses the "Apple Development" certificate: that one has the name of its owner.
set -eu
cd "$(dirname "$0")/.."

identity=$(security find-identity -v -p codesigning | awk '/Developer ID Application/ { print $2; exit }')
if [ -z "$identity" ] && [ -n "${PANESTRO_NOTARY_PROFILE:-}" ]; then
	echo "PANESTRO_NOTARY_PROFILE needs a Developer ID Application certificate, and there is none." >&2
	exit 1
fi
rm -f build/Panestro-*.zip build/Panestro-*.zip.sha256 build/notarize.zip
PANESTRO_IDENTITY=${identity:--} scripts/build-app.sh
app=build/Panestro.app
if [ -n "$identity" ]; then
	codesign --force --options runtime --timestamp --sign "$identity" "$app"
	codesign --verify --strict "$app"
fi
if strings - "$app/Contents/MacOS/Panestro" | grep -qF -e /Users/ -e "$HOME" -e "$(pwd -P)"; then
	echo "The app has paths of this Mac inside. Not packed." >&2
	exit 1
fi

pack() { ditto -c -k --norsrc --keepParent "$app" "$1"; }
if [ -n "${PANESTRO_NOTARY_PROFILE:-}" ]; then
	pack build/notarize.zip
	xcrun notarytool submit build/notarize.zip --keychain-profile "$PANESTRO_NOTARY_PROFILE" --wait
	rm build/notarize.zip
	xcrun stapler staple "$app" # fails when Apple refused it
else
	echo "Not notarized: macOS will warn on the first start." >&2
fi

version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
# Only the exact commit of a tag, with no changes, is that version.
if [ "$(git describe --tags --exact-match 2>/dev/null)" != "v$version" ] || [ -n "$(git status --porcelain)" ]; then
	version=$version-dev
fi
zip=Panestro-$version.zip
pack "build/$zip"
(cd build && shasum -a 256 "$zip" | tee "$zip.sha256")
