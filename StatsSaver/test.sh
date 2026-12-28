#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/build/StatsSaver"
bundle="$out/standalone/StatsSaver.saver"
codesign --verify --strict "$bundle"
if [[ "$(plutil -extract CFBundleVersion raw "$bundle/Contents/Info.plist")" != 2 ]] ||
   [[ "$(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist")" != io.github.jasonlam510.StatsSaver ]]; then
    echo "Expected standalone StatsSaver version 2. Rebuild the saver." >&2
    exit 1
fi
if otool -L "$bundle/Contents/MacOS/StatsSaver" | grep -E '@rpath/|Stats.app|Kit.framework/Versions/A/Kit$'; then
    echo "Unexpected dependency in standalone saver" >&2
    exit 1
fi
xcrun swiftc -target "$(uname -m)-apple-macos15.0" -swift-version 5 -D STATS_SAVER \
    StatsSaver/{Model,Monitor,Sensors,Snapshot,Dashboard}.swift SMC/smc.swift \
    Modules/Disk/StorageDrivers.swift Modules/Net/InterfaceCounters.swift StatsSaver/Tests/main.swift \
    -o "$out/StatsSaverChecks"
"$out/StatsSaverChecks" "$bundle"
