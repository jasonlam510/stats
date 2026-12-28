#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/build/StatsSaver"
bundle="$out/latest/StatsSaver.saver"
codesign --verify --strict "$bundle"
xcrun swiftc -target "$(uname -m)-apple-macos15.0" -swift-version 5 \
    StatsSaver/{Model,Publisher,Snapshot,Dashboard}.swift StatsSaver/Tests/main.swift \
    -o "$out/StatsSaverChecks"
"$out/StatsSaverChecks" "$bundle"
