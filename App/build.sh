#!/bin/sh
# Builds Twinky.app in this folder, and Twinky.zip next to the folder, to send to friends.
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
# macOS remembers the signature of an app that was set to open at login, and refuses a newer build that
# doesn't match. By default this kind of signature changes with every build, so tie it to the app's id.
id=$(plutil -extract CFBundleIdentifier raw Info.plist)
codesign --force --sign - -r="designated => identifier \"$id\"" Twinky.app
# ditto keeps the signature valid, unlike some other ways of zipping.
rm -f ../Twinky.zip
ditto -c -k --norsrc --keepParent Twinky.app ../Twinky.zip
