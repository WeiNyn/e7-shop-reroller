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
    echo "Building E7MCPServer ($CONFIG, universal arm64 + x86_64)..."
    swift build -c "$CONFIG" --scratch-path .build/arm64 --triple arm64-apple-macosx --product E7MCPServer
    swift build -c "$CONFIG" --scratch-path .build/x86_64 --triple x86_64-apple-macosx --product E7MCPServer
    ARM_BIN="$(swift build --show-bin-path -c "$CONFIG" --scratch-path .build/arm64 --triple arm64-apple-macosx)/E7MCPServer"
    X86_BIN="$(swift build --show-bin-path -c "$CONFIG" --scratch-path .build/x86_64 --triple x86_64-apple-macosx)/E7MCPServer"
    lipo -create "$ARM_BIN" "$X86_BIN" -output build/e7-mcp-server
else
    echo "Building E7MCPServer ($CONFIG)..."
    swift build -c "$CONFIG" --product E7MCPServer
    BIN_PATH="$(swift build --show-bin-path -c "$CONFIG")/E7MCPServer"
    cp "$BIN_PATH" build/e7-mcp-server
fi

chmod +x build/e7-mcp-server
codesign --force --sign - build/e7-mcp-server

cat << EOF

Built: $ROOT_DIR/build/e7-mcp-server ($(lipo -archs build/e7-mcp-server))

Example MCP client config (read-only mode):
{
  "mcpServers": {
    "epic-seven": {
      "command": "$ROOT_DIR/build/e7-mcp-server",
      "args": ["--read-only"]
    }
  }
}

Remove "--read-only" when you want the agent to click, scroll, select slots, or enhance.
EOF
