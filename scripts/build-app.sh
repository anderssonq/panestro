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

# The version is the last git tag (vX.Y.Z), and the build number counts the commits. Without git or tags: 0.0.0.
GIT_CEILING_DIRECTORIES=$(dirname "$(pwd -P)") # a copy without .git must not read the tags of a repo around it
export GIT_CEILING_DIRECTORIES
tag=$(git describe --tags --abbrev=0 --match 'v[0-9]*' --exclude '*-*' 2>/dev/null || echo v0.0.0)
version=${tag#v}
build=$(git rev-list --count HEAD 2>/dev/null || echo 0)

swift build -c release --product Panestro
app=build/Panestro.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Panestro" "$app/Contents/MacOS/"
strip -S "$app/Contents/MacOS/Panestro" # the debug data has the paths of the Mac that builds it
cp Resources/panel.html icons/auto.tiff icons/paused.tiff "$app/Contents/Resources/"
cp icons/logo.icns "$app/Contents/Resources/"
cat >"$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key><string>com.andersoftware.panestro</string>
	<key>CFBundleName</key><string>Panestro</string>
	<key>CFBundleIconFile</key><string>logo</string>
	<key>CFBundleExecutable</key><string>Panestro</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>$version</string>
	<key>CFBundleVersion</key><string>$build</string>
	<key>LSMinimumSystemVersion</key><string>15.0</string>
	<key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "$app $version ($build)"
