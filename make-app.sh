#!/bin/bash
# Turns the Swift package into a real, double-clickable Ledge.app.
#
#   ./make-app.sh             builds build/Ledge.app
#   ./make-app.sh --install   also copies it to ~/Applications and opens it
#   ICON=Graphite ./make-app.sh --install   use a different icon from Icons/ (Notch, Graphite, Ink)
#
# A .app is just a folder with a set layout:
#   Ledge.app/Contents/Info.plist      <- name, ID, settings
#   Ledge.app/Contents/MacOS/Ledge    <- the program itself
set -euo pipefail
cd "$(dirname "$0")"

echo "Building (release)..."
swift build -c release
BIN="$(swift build -c release --show-bin-path)/Ledge"

APP="build/Ledge.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Ledge"
cp Info.plist "$APP/Contents/Info.plist"
ICON="${ICON:-Notch}"
cp "Icons/$ICON.icns" "$APP/Contents/Resources/AppIcon.icns"

# "-" means an ad-hoc signature: no Apple developer account needed.
# macOS still wants every app signed, and uses it to remember permissions.
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
    pkill -x Ledge || true   # close any island that's already running
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/Ledge.app"
    cp -R "$APP" "$HOME/Applications/"
    touch "$HOME/Applications/Ledge.app"   # nudge Finder to show the new icon
    open "$HOME/Applications/Ledge.app"
    echo "Installed and opened ~/Applications/Ledge.app"
fi
