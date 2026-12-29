#!/bin/zsh
# Builds Worklight.app into ./dist. Usage: ./build-app.sh
set -e
cd "$(dirname "$0")"
# One app for both kinds of Mac: Apple silicon and Intel.
both=(--arch arm64 --arch x86_64)
swift build -c release $both --quiet
bin="$(swift build -c release $both --show-bin-path)"
app="dist/Worklight.app"
rm -rf "$app" && mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Worklight" "$app/Contents/MacOS/"
cp -R Sources/Worklight/Resources "$app/Contents/Resources/Resources"
cp Packaging/Info.plist "$app/Contents/"
icns=".build/AppIcon.icns"
if [ ! -f "$icns" ] || [ Packaging/icon.swift -nt "$icns" ]; then
  set_dir="$(mktemp -d)/AppIcon.iconset" && mkdir -p "$set_dir"
  swift Packaging/icon.swift Sources/Worklight/Resources/logo.svg "$set_dir"
  iconutil -c icns "$set_dir" -o "$icns"
fi
cp "$icns" "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
echo "Built $app"
