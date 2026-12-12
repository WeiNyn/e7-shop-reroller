#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="release"
UNIVERSAL=false
for arg in "$@"; do
    case "$arg" in
        --debug)
            CONFIG="debug"
            ;;
        --universal)
            UNIVERSAL=true
            ;;
        *)
            echo "Unknown option: $arg" >&2
            echo "Usage: $0 [--debug] [--universal]" >&2
            exit 1
            ;;
    esac
done

VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"

APP_DIR="build/E7ShopReroller.app"
CONTENTS_DIR="$APP_DIR/Contents"

rm -rf "$APP_DIR"
mkdir -p "$CONTENTS_DIR/MacOS" "$CONTENTS_DIR/Resources"

if [[ "$UNIVERSAL" == true ]]; then
    echo "Building E7ShopRerollerApp ($CONFIG, universal arm64 + x86_64)..."
    swift build -c "$CONFIG" --scratch-path .build/arm64 --triple arm64-apple-macosx --product E7ShopRerollerApp
    swift build -c "$CONFIG" --scratch-path .build/x86_64 --triple x86_64-apple-macosx --product E7ShopRerollerApp
    ARM_BIN="$(swift build --show-bin-path -c "$CONFIG" --scratch-path .build/arm64 --triple arm64-apple-macosx)/E7ShopRerollerApp"
    X86_BIN="$(swift build --show-bin-path -c "$CONFIG" --scratch-path .build/x86_64 --triple x86_64-apple-macosx)/E7ShopRerollerApp"
    lipo -create "$ARM_BIN" "$X86_BIN" -output "$CONTENTS_DIR/MacOS/E7ShopRerollerApp"
else
    echo "Building E7ShopRerollerApp ($CONFIG)..."
    swift build -c "$CONFIG" --product E7ShopRerollerApp
    BIN_PATH="$(swift build --show-bin-path -c "$CONFIG")/E7ShopRerollerApp"
    cp "$BIN_PATH" "$CONTENTS_DIR/MacOS/E7ShopRerollerApp"
fi

chmod +x "$CONTENTS_DIR/MacOS/E7ShopRerollerApp"

if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$CONTENTS_DIR/Resources/AppIcon.icns"
fi

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>E7ShopRerollerApp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.weinyn.e7-shop-reroller</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>E7 Shop Reroller</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 Wei. MIT License.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Displays macOS completion notifications when a Secret Shop or Gear Roller session finishes.</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>Reads the Epic Seven window to locate Secret Shop items, gear stats, and UI buttons.</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_DIR"

echo ""
echo "Bundled: $ROOT_DIR/$APP_DIR"
echo "Architectures: $(lipo -archs "$CONTENTS_DIR/MacOS/E7ShopRerollerApp")"
echo "Launch with: open \"$ROOT_DIR/$APP_DIR\""
