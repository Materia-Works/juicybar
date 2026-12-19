#!/bin/zsh
# Developer-only: renders every screen to PNG (it/en x light/dark) from synthetic data.
# It builds and runs a small host (JuicyBarSnapshots) that draws the views into bitmaps; it does NOT launch
# JuicyBar, start any source, touch Bluetooth or the network, or register a login item.
#   scripts/snapshots.sh [--only <substring>]      output: snapshots/<it|en>/<light|dark>/*.png (gitignored)
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/snapshots"
xcodegen generate >/dev/null
log="$(mktemp)"
if ! xcodebuild -project JuicyBar.xcodeproj -scheme JuicyBarSnapshots -configuration Debug \
  -derivedDataPath build -quiet build >"$log" 2>&1; then
  grep -E "error:" "$log" | sort -u | head -30; echo "build failed, full log: $log"; exit 1
fi
rm -f "$log"
bin="build/Build/Products/Debug/JuicyBarSnapshots.app/Contents/MacOS/JuicyBarSnapshots"
rm -rf "$out"
for lang in it en; do
  "$bin" "$out" -AppleLanguages "($lang)" -AppleLocale "$lang" "$@"
done
echo "PNGs in $out"
