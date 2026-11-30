#!/bin/sh
# Builds a universal (Apple silicon + Intel) build/ZCat.app at the repo root. Usage: sh mac/build.sh
# macOS 13 is the floor: the x86_64 Swift compatibility libraries are not shipped for 12.
set -eu
cd "$(dirname "$0")/.."
APP=build/ZCat.app
rm -rf "$APP" build/arch
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/web" "$APP/Contents/Resources" build/arch
for arch in arm64 x86_64; do
    xcrun swiftc -O -swift-version 5 -target "$arch-apple-macosx13.0" \
        -framework Cocoa -framework WebKit -o "build/arch/ZCat-$arch" mac/*.swift
done
lipo -create build/arch/ZCat-arm64 build/arch/ZCat-x86_64 -output "$APP/Contents/MacOS/ZCat"
cp mac/Info.plist "$APP/Contents/Info.plist"
cp mac/icons/ZCat.icns "$APP/Contents/Resources/ZCat.icns"
cp mac/icons/ZCatMenu.png "$APP/Contents/Resources/ZCatMenu.png"
cp web/*.html web/*.js web/THREE_LICENSE "$APP/Contents/Resources/web/"
mkdir -p "$APP/Contents/Resources/web/species"
cp -R web/species/. "$APP/Contents/Resources/web/species/"
sh mac/sign.sh "$APP"
echo "built $APP"
