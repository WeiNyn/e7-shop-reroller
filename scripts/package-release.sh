#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="1.0.0"
UNIVERSAL=false

for arg in "$@"; do
    case "$arg" in
        --universal)
            UNIVERSAL=true
            ;;
        --help|-h)
            echo "Usage: $0 [version] [--universal]"
            exit 0
            ;;
        *)
            VERSION="$arg"
            ;;
    esac
done

EXTRA_ARGS=()
if [[ "$UNIVERSAL" == true ]]; then
    EXTRA_ARGS+=("--universal")
fi

echo "==> Packaging E7 Shop Reroller v${VERSION}..."
VERSION="$VERSION" ./scripts/bundle-app.sh ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}
./scripts/build-mcp.sh ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}

echo "Building e7ctl (release)..."
mkdir -p build
if [[ "$UNIVERSAL" == true ]]; then
    swift build -c release --scratch-path .build/arm64 --triple arm64-apple-macosx --product e7ctl
    swift build -c release --scratch-path .build/x86_64 --triple x86_64-apple-macosx --product e7ctl
    ARM_BIN="$(swift build --show-bin-path -c release --scratch-path .build/arm64 --triple arm64-apple-macosx)/e7ctl"
    X86_BIN="$(swift build --show-bin-path -c release --scratch-path .build/x86_64 --triple x86_64-apple-macosx)/e7ctl"
    lipo -create "$ARM_BIN" "$X86_BIN" -output build/e7ctl
else
    swift build -c release --product e7ctl
    BIN_PATH="$(swift build --show-bin-path -c release)/e7ctl"
    cp "$BIN_PATH" build/e7ctl
fi
chmod +x build/e7ctl
codesign --force --sign - build/e7ctl

ARCHS="$(lipo -archs build/E7ShopReroller.app/Contents/MacOS/E7ShopRerollerApp)"
if [[ "$ARCHS" == *"arm64"* && "$ARCHS" == *"x86_64"* ]]; then
    ARCH_LABEL="universal"
else
    ARCH_LABEL="${ARCHS// /-}"
fi

rm -rf dist
mkdir -p dist

DMG_NAME="E7ShopReroller-${VERSION}-macos-${ARCH_LABEL}.dmg"
ZIP_NAME="E7ShopReroller-${VERSION}-macos-${ARCH_LABEL}.zip"
TAR_NAME="e7-cli-mcp-${VERSION}-macos-${ARCH_LABEL}.tar.gz"

# 1. Create DMG
DMG_STAGE="/tmp/e7-dmg-stage-$$"
rm -rf "$DMG_STAGE"
mkdir -p "$DMG_STAGE"
ditto build/E7ShopReroller.app "$DMG_STAGE/E7ShopReroller.app"
ln -s /Applications "$DMG_STAGE/Applications"

echo "Creating dist/$DMG_NAME..."
if ! hdiutil create -volname "E7 Shop Reroller" -srcfolder "$DMG_STAGE" -ov -format UDZO "dist/$DMG_NAME"; then
    sleep 1
    hdiutil create -volname "E7 Shop Reroller" -srcfolder "$DMG_STAGE" -ov -format UDZO "dist/$DMG_NAME"
fi
rm -rf "$DMG_STAGE"

# 2. Create ZIP
echo "Creating dist/$ZIP_NAME..."
ditto -c -k --sequesterRsrc --keepParent build/E7ShopReroller.app "dist/$ZIP_NAME"

# 3. Create CLI + MCP tarball
TAR_STAGE="/tmp/e7-cli-stage-$$"
CLI_FOLDER="e7-cli-mcp-${VERSION}-macos-${ARCH_LABEL}"
rm -rf "$TAR_STAGE"
mkdir -p "$TAR_STAGE/$CLI_FOLDER/skill/epic-seven"
cp build/e7ctl "$TAR_STAGE/$CLI_FOLDER/e7ctl"
cp build/e7-mcp-server "$TAR_STAGE/$CLI_FOLDER/e7-mcp-server"
cp skill/epic-seven/SKILL.md "$TAR_STAGE/$CLI_FOLDER/skill/epic-seven/SKILL.md"
cp LICENSE "$TAR_STAGE/$CLI_FOLDER/LICENSE"

echo "Creating dist/$TAR_NAME..."
tar -C "$TAR_STAGE" -czf "dist/$TAR_NAME" "$CLI_FOLDER"
rm -rf "$TAR_STAGE"

# 4. Checksums
(cd dist && shasum -a 256 *.dmg *.zip *.tar.gz > SHA256SUMS.txt)

echo ""
echo "Release artifacts ready in dist/:"
ls -lh dist/
echo ""
cat dist/SHA256SUMS.txt
