#!/bin/sh
# Builds Twinky.app in this folder, and Twinky.zip to send to friends.
# It runs on Apple silicon and Intel, on the macOS version set in Info.plist or later.
set -e
cd "$(dirname "$0")"
macos=$(plutil -extract LSMinimumSystemVersion raw Info.plist)
mkdir -p Twinky.app/Contents/MacOS
mkdir -p Twinky.app/Contents/Resources
cp Info.plist Twinky.app/Contents/
cp AppIcon.icns Twinky.app/Contents/Resources/
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
for chip in arm64 x86_64; do
  swiftc -O -target "$chip-apple-macos$macos" main.swift -o "$temp/$chip"
done
lipo -create "$temp/arm64" "$temp/x86_64" -output Twinky.app/Contents/MacOS/Twinky
codesign --force --sign - Twinky.app
# ditto keeps the signature valid, unlike some other ways of zipping.
rm -f Twinky.zip
ditto -c -k --norsrc --keepParent Twinky.app Twinky.zip
