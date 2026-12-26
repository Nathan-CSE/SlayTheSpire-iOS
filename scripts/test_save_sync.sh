#!/usr/bin/env bash
# Runs the cloud save sync rules against a temporary folder. Needs a Mac with Xcode.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
xcrun --sdk macosx swiftc -o "$OUT/test_save_sync" \
    "$ROOT/native/workshop/StS1SaveSyncCore.swift" "$ROOT/native/tests/main.swift"
"$OUT/test_save_sync"
