#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/build/StatsSaver"
mkdir -p "$out"
log="$out/StatsSaver.log"
if ! xcodebuild -project Stats.xcodeproj -scheme StatsSaver -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$out/DerivedData" \
    CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO ARCHS="arm64 x86_64" build >"$log" 2>&1; then
    tail -60 "$log" >&2
    exit 1
fi
stage="$(mktemp -d "$out/artifacts.XXXXXXXX")"
bundle="$stage/StatsSaver.saver"
ditto "$out/DerivedData/Build/Products/Release/StatsSaver.saver" "$bundle"
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict "$bundle"
archs="$(lipo -archs "$bundle/Contents/MacOS/StatsSaver")"
for arch in arm64 x86_64; do
    [[ " $archs " == *" $arch "* ]] || { echo "Missing $arch" >&2; exit 1; }
done
ln -sfn "$(basename "$stage")" "$out/standalone"
echo "Verified $out/standalone/StatsSaver.saver ($archs)"
