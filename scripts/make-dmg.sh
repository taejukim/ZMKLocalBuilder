#!/bin/bash
# Builds a universal app and packages it as build/ZMKLocalBuilder-<version>.dmg
# with an Applications shortcut for drag-and-drop installation.
#
#   VERSION=0.1.0 scripts/make-dmg.sh
#
# The app is ad-hoc signed (no Developer ID), so macOS asks for confirmation
# the first time it is opened; see README.md.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.1.0}"
APP_NAME="ZMK Local Builder"
DMG="build/ZMKLocalBuilder-$VERSION.dmg"
STAGING="build/dmg-staging"

VERSION="$VERSION" scripts/bundle-app.sh release --universal

rm -rf "$STAGING" "$DMG"
mkdir -p "$STAGING"
cp -R "build/$APP_NAME.app" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

hdiutil create -quiet -volname "$APP_NAME $VERSION" -srcfolder "$STAGING" -fs HFS+ -format UDZO -ov "$DMG"
hdiutil verify -quiet "$DMG"
rm -rf "$STAGING"

shasum -a 256 "$DMG"
echo "Built $DMG"
