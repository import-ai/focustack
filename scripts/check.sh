#!/usr/bin/env bash
# 1) Store logic against a temp data dir. 2) Editing shortcuts in KeyPanel. 3) Per-display placement.
# 4) Full-screen detection.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/store" "$tmp/keys" "$tmp/placement" "$tmp/fullscreen"
cp Sources/Focustack/Store.swift "$tmp/store/Store.swift"
cp scripts/store-check.swift "$tmp/store/main.swift"
swiftc -o "$tmp/store-check" "$tmp/store/Store.swift" "$tmp/store/main.swift"
FOCUSTACK_DATA_DIR="$tmp/data" "$tmp/store-check"

echo
cp Sources/Focustack/Store.swift Sources/Focustack/Panels.swift "$tmp/keys/"
cp scripts/keys-check.swift "$tmp/keys/main.swift"
swiftc -o "$tmp/keys-check" "$tmp/keys/Store.swift" "$tmp/keys/Panels.swift" "$tmp/keys/main.swift"
FOCUSTACK_DATA_DIR="$tmp/data-keys" "$tmp/keys-check"

echo
cp Sources/Focustack/Placement.swift "$tmp/placement/Placement.swift"
cp scripts/placement-check.swift "$tmp/placement/main.swift"
swiftc -o "$tmp/placement-check" "$tmp/placement/Placement.swift" "$tmp/placement/main.swift"
"$tmp/placement-check"

echo
cp Sources/Focustack/FullScreenDetection.swift "$tmp/fullscreen/"
cp scripts/fullscreen-check.swift "$tmp/fullscreen/main.swift"
swiftc -o "$tmp/fullscreen-check" "$tmp/fullscreen/FullScreenDetection.swift" "$tmp/fullscreen/main.swift"
"$tmp/fullscreen-check"
