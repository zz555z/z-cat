#!/bin/sh
# Builds the universal app and packs dist/ZCat-macOS.zip for a GitHub release, plus
# dist/latest-mac.json, which installed copies read to update themselves (mac/Updater.swift).
# The asset names stay fixed so github.com/.../releases/latest/download/<name> keeps working.
# Set KEYCAT_BUMP_BUILD=1 for local customized packages; release workflow supplies its own version.
# Usage: sh mac/package.sh
set -eu
cd "$(dirname "$0")/.."
if [ "${KEYCAT_BUMP_BUILD:-0}" = "1" ]; then
  sh mac/bump-build.sh
fi
sh mac/build.sh
rm -rf dist
mkdir -p dist
# ditto keeps the bundle's symlinks and permission bits intact; zip(1) would flatten them.
ditto -c -k --keepParent build/ZCat.app dist/ZCat-macOS.zip
# Hash from inside dist/ so `shasum -c ZCat-macOS.zip.sha256` works next to the download.
(cd dist && shasum -a 256 ZCat-macOS.zip | tee ZCat-macOS.zip.sha256)
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' mac/Info.plist)"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' mac/Info.plist)"
SHA="$(cut -d' ' -f1 dist/ZCat-macOS.zip.sha256)"
cat > dist/latest-mac.json <<EOF
{
  "version": "$VERSION",
  "build": $BUILD,
  "url": "https://github.com/zz555z/z-cat/releases/download/v$VERSION/ZCat-macOS.zip",
  "sha256": "$SHA"
}
EOF
cat dist/latest-mac.json
ls -lh dist
