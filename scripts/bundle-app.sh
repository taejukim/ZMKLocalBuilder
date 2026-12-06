#!/bin/bash
# Builds "build/ZMK Local Builder.app" from the Swift package.
#
#   scripts/bundle-app.sh [release|debug] [--universal]
#
# --universal builds for both Apple Silicon and Intel. VERSION overrides the
# app version (default 0.1.0).
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="release"
ARCH_ARGS=()
for arg in "$@"; do
	case "$arg" in
		release|debug) CONFIG="$arg" ;;
		--universal) ARCH_ARGS=(--arch arm64 --arch x86_64) ;;
		*) echo "unknown option $arg" >&2; exit 2 ;;
	esac
done
APP_NAME="ZMK Local Builder"
APP="build/$APP_NAME.app"
VERSION="${VERSION:-0.1.0}"

swift build -c "$CONFIG" ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --product ZMKLocal
swift build -c "$CONFIG" ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --product zmklocal-cli
BIN="$(swift build -c "$CONFIG" ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/ZMKLocal" "$APP/Contents/MacOS/ZMKLocal"
cp "$BIN/zmklocal-cli" "$APP/Contents/MacOS/zmklocal-cli"
cp Resources/zmk-toolchain.sh "$APP/Contents/Resources/zmk-toolchain.sh"
chmod +x "$APP/Contents/Resources/zmk-toolchain.sh"

if [ ! -f build/AppIcon.icns ]; then
	ICONSET="build/AppIcon.iconset"
	rm -rf "$ICONSET" && mkdir -p "$ICONSET"
	swift scripts/make-icon.swift build/icon-1024.png
	for s in 16 32 128 256 512; do
		sips -z $s $s build/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
		sips -z $((s * 2)) $((s * 2)) build/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
	done
	iconutil -c icns "$ICONSET" -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key><string>$APP_NAME</string>
	<key>CFBundleDisplayName</key><string>$APP_NAME</string>
	<key>CFBundleIdentifier</key><string>local.zmklocal.builder</string>
	<key>CFBundleExecutable</key><string>ZMKLocal</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>$VERSION</string>
	<key>CFBundleVersion</key><string>1</string>
	<key>CFBundleIconFile</key><string>AppIcon</string>
	<key>LSMinimumSystemVersion</key><string>15.0</string>
	<key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
	<key>NSHighResolutionCapable</key><true/>
	<key>CFBundleDocumentTypes</key>
	<array>
		<dict>
			<key>CFBundleTypeName</key><string>ZMK Keymap (JSON)</string>
			<key>CFBundleTypeRole</key><string>Viewer</string>
			<key>LSHandlerRank</key><string>Alternate</string>
			<key>LSItemContentTypes</key><array><string>public.json</string></array>
		</dict>
	</array>
</dict>
</plist>
EOF

# Ad-hoc signature so the bundle runs locally; nested executables first.
codesign --force --sign - "$APP/Contents/MacOS/zmklocal-cli"
codesign --force --sign - "$APP"
echo "Built $APP"
