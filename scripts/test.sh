#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

DEVELOPER_DIR="$(xcode-select -p)"
CLT_TESTING_PLUGIN="/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"

if [[ "$DEVELOPER_DIR" == "/Library/Developer/CommandLineTools" && -d "$CLT_TESTING_PLUGIN" ]]; then
    exec swift test -Xswiftc -plugin-path -Xswiftc "$CLT_TESTING_PLUGIN" "$@"
else
    exec swift test "$@"
fi
