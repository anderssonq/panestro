#!/bin/sh
# Builds, packs and signs build/Panestro.app.
# macOS ties the Accessibility permission to the signature: with the same certificate it lasts between builds.
set -eu
cd "$(dirname "$0")/.."

identity=${PANESTRO_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')}
if [ -z "$identity" ]; then
	echo "No Apple Development certificate: signing ad hoc. macOS will ask for the permission after each build." >&2
	identity=-
fi

swift build -c release --product Panestro
app=build/Panestro.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Panestro" "$app/Contents/MacOS/"
cp panel.html icons/auto.tiff icons/paused.tiff "$app/Contents/Resources/"
cp icons/logo.icns "$app/Contents/Resources/"
cat >"$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key><string>com.andersoftware.panestro</string>
	<key>CFBundleName</key><string>Panestro</string>
	<key>CFBundleIconFile</key><string>logo</string>
	<key>CFBundleExecutable</key><string>Panestro</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>1.0.0</string>
	<key>CFBundleVersion</key><string>1</string>
	<key>LSMinimumSystemVersion</key><string>15.0</string>
	<key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "$app"
