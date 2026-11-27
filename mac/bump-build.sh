#!/bin/sh
# Increment CFBundleVersion for local macOS packages so each ZIP is distinguishable.
set -eu
cd "$(dirname "$0")/.."
PLIST=mac/Info.plist
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
case "$BUILD" in
  ''|*[!0-9]*) echo "Invalid CFBundleVersion: $BUILD" >&2; exit 1 ;;
esac
NEXT=$((BUILD + 1))
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $NEXT" "$PLIST"
echo "$NEXT"
