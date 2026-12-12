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

mkdir -p build

if [[ "$UNIVERSAL" == true ]]; then
    echo "Building e7ctl ($CONFIG, universal arm64 + x86_64)..."
    swift build -c "$CONFIG" --scratch-path .build/arm64 --triple arm64-apple-macosx --product e7ctl
    swift build -c "$CONFIG" --scratch-path .build/x86_64 --triple x86_64-apple-macosx --product e7ctl
    ARM_BIN="$(swift build --show-bin-path -c "$CONFIG" --scratch-path .build/arm64 --triple arm64-apple-macosx)/e7ctl"
    X86_BIN="$(swift build --show-bin-path -c "$CONFIG" --scratch-path .build/x86_64 --triple x86_64-apple-macosx)/e7ctl"
    lipo -create "$ARM_BIN" "$X86_BIN" -output build/e7ctl
else
    echo "Building e7ctl ($CONFIG)..."
    swift build -c "$CONFIG" --product e7ctl
    BIN_PATH="$(swift build --show-bin-path -c "$CONFIG")/e7ctl"
    cp "$BIN_PATH" build/e7ctl
fi

chmod +x build/e7ctl
codesign --force --sign - build/e7ctl

mkdir -p "$HOME/.local/bin" "$HOME/.agents/skills"
ln -sfn "$ROOT_DIR/build/e7ctl" "$HOME/.local/bin/e7ctl"
ln -sfn "$ROOT_DIR/skill/epic-seven" "$HOME/.agents/skills/epic-seven"

echo ""
echo "Installed e7ctl -> $HOME/.local/bin/e7ctl ($(lipo -archs build/e7ctl))"
echo "Installed skill -> $HOME/.agents/skills/epic-seven/SKILL.md"
echo "Resolved e7ctl: $(command -v e7ctl || echo "$HOME/.local/bin/e7ctl (add ~/.local/bin to PATH)")"
