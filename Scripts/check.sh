#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
check_dir="$(mktemp -d)"
trap 'rm -rf "$check_dir"' EXIT
swiftc -O -module-cache-path "$check_dir/cache" KanjiHelper/Core/*.swift Tests/Verify.swift -o "$check_dir/verify"
"$check_dir/verify" "$PWD/KanjiHelper/Resources"
