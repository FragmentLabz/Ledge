#!/bin/bash
# Turns the Swift package into a real, double-clickable Island.app.
#
#   ./make-app.sh             builds build/Island.app
#   ./make-app.sh --install   also copies it to ~/Applications and opens it
#   ICON=Graphite ./make-app.sh --install   use a different icon from Icons/ (Notch, Graphite, Ink)
#
# A .app is just a folder with a set layout:
#   Island.app/Contents/Info.plist      <- name, ID, settings
#   Island.app/Contents/MacOS/Island    <- the program itself
set -euo pipefail
cd "$(dirname "$0")"

echo "Building (release)..."
swift build -c release
BIN="$(swift build -c release --show-bin-path)/Island"

APP="build/Island.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Island"
cp Info.plist "$APP/Contents/Info.plist"
ICON="${ICON:-Notch}"
cp "Icons/$ICON.icns" "$APP/Contents/Resources/AppIcon.icns"

# "-" means an ad-hoc signature: no Apple developer account needed.
# macOS still wants every app signed, and uses it to remember permissions.
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
    pkill -x Island || true   # close any island that's already running
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/Island.app"
    cp -R "$APP" "$HOME/Applications/"
    touch "$HOME/Applications/Island.app"   # nudge Finder to show the new icon
    open "$HOME/Applications/Island.app"
    echo "Installed and opened ~/Applications/Island.app"
fi
