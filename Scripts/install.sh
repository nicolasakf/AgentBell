#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
stage=$(mktemp -d "$PWD/.build/install.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/AgentBell.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$stage/AgentBell.iconset"
cp .build/release/AgentBell "$app/Contents/MacOS/"
cp Scripts/Info.plist "$app/Contents/"
swift Scripts/Icon.swift "$stage/AgentBell.iconset"
iconutil -c icns -o "$app/Contents/Resources/AgentBell.icns" "$stage/AgentBell.iconset"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
dest="$HOME/Applications/AgentBell.app"
mkdir -p "$HOME/Applications"
backup=""
if [[ -e "$dest" ]]; then
    [[ "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" == local.nicolasakf.AgentBell ]] || {
        echo "An unrelated app is installed at $dest" >&2
        exit 1
    }
    if pgrep -f "^$dest/Contents/MacOS/AgentBell( |$)" >/dev/null; then
        echo "Quit the existing AgentBell from its menu before updating." >&2
        exit 1
    fi
    backup=$(mktemp -d "$PWD/.build/backup.XXXXXX")/AgentBell.app
    mv "$dest" "$backup"
fi
if ! mv "$app" "$dest"; then
    if [[ -n "$backup" ]]; then mv "$backup" "$dest"; fi
    exit 1
fi
echo "Installed $dest"
