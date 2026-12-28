#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bundle="$PWD/build/StatsSaver/standalone/StatsSaver.saver"
parent="$HOME/Library/Screen Savers"
target="$parent/StatsSaver.saver"
if [[ $EUID == 0 ]]; then
    echo "Run as the signed-in user." >&2
    exit 1
fi
if [[ -e "$target" || -L "$target" ]]; then
    echo "Move the previous StatsSaver.saver aside before installing. No changes made." >&2
    exit 1
fi
codesign --verify --strict "$bundle"
if [[ "$(plutil -extract CFBundleVersion raw "$bundle/Contents/Info.plist")" != 2 ]] ||
   [[ "$(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist")" != io.github.jasonlam510.StatsSaver ]]; then
    echo "Expected standalone StatsSaver version 2. Rebuild the saver." >&2
    exit 1
fi
mkdir -p "$parent"
stage="$(mktemp -d "$parent/.stats-saver.XXXXXXXX")"
ditto "$bundle" "$stage/StatsSaver.saver"
codesign --verify --strict "$stage/StatsSaver.saver"
mv -n "$stage/StatsSaver.saver" "$target"
rmdir "$stage"
echo "Installed $target. Select StatsSaver in System Settings."
