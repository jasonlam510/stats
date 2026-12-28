#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/build/StatsSaver"
mkdir -p "$out"
for scheme in Stats StatsSaver; do
    log="$out/$scheme.log"
    echo "Building $scheme (arm64 and x86_64)"
    if ! xcodebuild -project Stats.xcodeproj -scheme "$scheme" -configuration Release \
        -destination 'generic/platform=macOS' -derivedDataPath "$PWD/build/DD" \
        CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO ARCHS="arm64 x86_64" build >"$log" 2>&1; then
        tail -60 "$log" >&2
        exit 1
    fi
done
products="$PWD/build/DD/Build/Products/Release"
# Keep signing separate from Xcode's incremental products.
stage="$(mktemp -d "$out/artifacts.XXXXXXXX")"
for item in Stats.app StatsSaver.saver; do
    ditto "$products/$item" "$stage/$item"
done
contents="$stage/Stats.app/Contents"
for nested in "$contents"/PlugIns/*.appex/Contents/Frameworks/*.framework \
    "$contents"/Frameworks/*.framework "$contents"/Library/LaunchServices/* \
    "$contents"/Library/LoginItems/*.app "$contents"/PlugIns/*.appex; do
    codesign --force --sign - --timestamp=none "$nested"
done
for item in Stats.app StatsSaver.saver; do
    codesign --force --sign - --timestamp=none "$stage/$item"
    codesign --verify --deep --strict "$stage/$item"
    archs="$(lipo -archs "$stage/$item/Contents/MacOS/${item%.*}")"
    for arch in arm64 x86_64; do
        [[ " $archs " == *" $arch "* ]] || { echo "$item lacks $arch" >&2; exit 1; }
    done
done
ln -sfn "$(basename "$stage")" "$out/latest"
echo "Verified local builds in $stage"
