#!/bin/sh
# Builds Panestro, puts it in /Applications and opens it. Run it again after a `git pull` to update.
# The app in use is not touched until the new one is ready beside it.
set -eu
cd "$(dirname "$0")/.."

folder=${PANESTRO_FOLDER:-/Applications}
target=$folder/Panestro.app
new=$folder/.Panestro.new.app
old=$folder/.Panestro.old.app
if ! xcrun --find swift >/dev/null 2>&1; then
	echo "Swift is missing. Run: xcode-select --install" >&2
	exit 1
fi
if [ ! -w "$folder" ] || { [ -e "$target" ] && [ ! -O "$target" ]; }; then
	echo "You cannot change $target. Use an administrator account, or remove the copy of the other user." >&2
	exit 1
fi
if [ -e "$old" ]; then
	echo "$old is the app of an installation that stopped halfway. Move it to $target or delete it." >&2
	exit 1
fi

clean() {
	rm -rf "$new"
	if [ -e "$old" ]; then
		if [ -e "$target" ]; then rm -rf "$old"; else mv "$old" "$target"; fi
	fi
}
trap clean EXIT
trap 'exit 1' HUP INT TERM

# macOS ties the Accessibility permission to this.
requirement() { codesign -d -r- "$1" 2>/dev/null || true; }

scripts/build-app.sh
rm -rf "$new"
ditto build/Panestro.app "$new"
before=
if [ -e "$target" ]; then before=$(requirement "$target"); fi

# It lets go of the mouse and the windows before it ends. Two copies would fight for the same windows.
pkill -TERM -x -U "$(id -u)" Panestro || true
tries=0
while pgrep -x -U "$(id -u)" Panestro >/dev/null; do
	tries=$((tries + 1))
	if [ $tries -gt 50 ]; then
		echo "Panestro is still open. Quit it and run this again." >&2
		exit 1
	fi
	sleep 0.1
done

if [ -e "$target" ]; then mv "$target" "$old"; fi
mv "$new" "$target"
# The switch of the old signature stays on, but it does not work for the new one.
if [ -n "$before" ] && [ "$before" != "$(requirement "$target")" ]; then
	tccutil reset Accessibility com.andersoftware.panestro >/dev/null || true
fi
open "$target"
echo "Installed in $target."
echo "If macOS asks: System Settings > Privacy & Security > Accessibility > turn on Panestro."
