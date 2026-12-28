#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source_dir="$PWD/build/StatsSaver/latest"
app="$HOME/Applications/Stats.app"
saver="$HOME/Library/Screen Savers/StatsSaver.saver"
if [[ $EUID == 0 ]]; then
    echo "Run as the signed-in user." >&2
    exit 1
fi
if pgrep -x -u "$UID" Stats >/dev/null; then
    echo "Quit Stats before installing the local build." >&2
    exit 1
fi
for item in Stats.app StatsSaver.saver; do
    codesign --verify --deep --strict "$source_dir/$item"
done
for dest in "$app" "$saver"; do
    if [[ -e "$dest" || -L "$dest" ]]; then
        echo "Move the existing bundle aside before installing: $dest" >&2
        exit 1
    fi
done
mkdir -p "$HOME/Applications" "$HOME/Library/Screen Savers"
stage="$(mktemp -d "$HOME/.stats-saver-install.XXXXXXXX")"
app_created=false
saver_created=false
rollback() {
    if $saver_created; then mv "$saver" "$stage/StatsSaver.saver"; fi
    if $app_created; then mv "$app" "$stage/Stats.app"; fi
    echo "Installation interrupted. Staged files remain at $stage" >&2
}
trap rollback EXIT
for item in Stats.app StatsSaver.saver; do
    ditto "$source_dir/$item" "$stage/$item"
    codesign --verify --deep --strict "$stage/$item"
done
mv -n "$stage/Stats.app" "$app"
[[ ! -e "$stage/Stats.app" ]]
app_created=true
mv -n "$stage/StatsSaver.saver" "$saver"
[[ ! -e "$stage/StatsSaver.saver" ]]
saver_created=true
defaults write eu.exelban.Stats StatsSaverEnabled -bool true
trap - EXIT
rmdir "$stage"
echo "Launch $app and select StatsSaver in System Settings."
