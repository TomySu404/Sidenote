#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-release}"
app="dist/Sidenote.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swift build -c "$mode" -j 4
bin="$(swift build -c "$mode" --show-bin-path)"
if [ ! -f .build/AppIcon.iconset/icon_128x128@2x.png ] || [ ! -f .build/AppIcon.icns ] || [ Scripts/icon.swift -nt .build/AppIcon.icns ]; then
  swift Scripts/icon.swift
  iconutil -c icns .build/AppIcon.iconset -o .build/AppIcon.icns
fi
cp .build/AppIcon.iconset/icon_128x128@2x.png "$app/Contents/Resources/SidenoteMark.png"
cp Resources/Info.plist "$app/Contents/"
ditto Resources/Tokenizer "$app/Contents/Resources/Tokenizer"
ditto Resources/Diagrams "$app/Contents/Resources/Diagrams"
cp Resources/Hills.png "Resources/Sample/山野观察笔记.pdf" .build/AppIcon.icns "$app/Contents/Resources/"
staged_executable="$(mktemp "$app/Contents/MacOS/.Sidenote.XXXXXX")"
trap 'rm -f "$staged_executable"' EXIT
cp "$bin/Sidenote" "$staged_executable"
chmod 755 "$staged_executable"
mv -f "$staged_executable" "$app/Contents/MacOS/Sidenote"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
printf 'Built %s/%s\n' "$PWD" "$app"
