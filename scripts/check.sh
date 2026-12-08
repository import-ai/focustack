#!/usr/bin/env bash
# 1) Store logic against a temp data dir. 2) Editing shortcuts in KeyPanel.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/store" "$tmp/keys"
cp Sources/Focustack/Store.swift "$tmp/store/Store.swift"
cp scripts/store-check.swift "$tmp/store/main.swift"
swiftc -o "$tmp/store-check" "$tmp/store/Store.swift" "$tmp/store/main.swift"
FOCUSTACK_DATA_DIR="$tmp/data" "$tmp/store-check"

echo
cp Sources/Focustack/Store.swift Sources/Focustack/Panels.swift "$tmp/keys/"
cp scripts/keys-check.swift "$tmp/keys/main.swift"
swiftc -o "$tmp/keys-check" "$tmp/keys/Store.swift" "$tmp/keys/Panels.swift" "$tmp/keys/main.swift"
FOCUSTACK_DATA_DIR="$tmp/data-keys" "$tmp/keys-check"
