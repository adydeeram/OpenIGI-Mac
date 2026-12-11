#!/usr/bin/env bash
# Builds dist/OpenIGI.app: the SwiftUI launcher (Intel + Apple silicon) with the game for one architecture inside.
#   scripts/build-app.sh osx-arm64|osx-x64      (after scripts/build-engine.sh with the same argument)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RID="${1:?usage: build-app.sh osx-arm64|osx-x64}"
ENGINE="$ROOT/OpenIGI/artifacts/stage/game-$RID/OpenIGI.app"
ICON_PNG="$ROOT/OpenIGI/apps/OpenIGI.Web/wwwroot/icons/icon-512.png"
DIST="${DIST:-$ROOT/dist}"
APP="$DIST/OpenIGI.app"
WORK="$ROOT/.build"

[ -d "$ENGINE" ] || { echo "error: the game isn't built for $RID; run scripts/build-engine.sh $RID" >&2; exit 1; }
rm -rf "$APP" "$WORK"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Helpers" "$WORK"

# Launcher, universal (runs natively on Intel and Apple silicon).
for arch in x86_64 arm64; do
  xcrun swiftc -O -parse-as-library -target "$arch-apple-macos14.0" \
    "$ROOT/launcher/Launcher.swift" "$ROOT/launcher/WiFi.swift" -o "$WORK/launcher-$arch"
done
lipo -create "$WORK/launcher-x86_64" "$WORK/launcher-arm64" -output "$APP/Contents/MacOS/OpenIGILauncher"
cp "$ROOT/launcher/Info.plist" "$APP/Contents/Info.plist"

# Icon from the project's own 512px icon.
ICONSET="$WORK/AppIcon.iconset"; mkdir -p "$ICONSET"
for s in 16 32 128 256; do
  sips -z $s $s "$ICON_PNG" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$ICON_PNG" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
cp "$ICON_PNG" "$ICONSET/icon_512x512.png"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# The game (already signed file by file) goes in as a helper app; then the launcher bundle is signed.
ditto "$ENGINE" "$APP/Contents/Helpers/OpenIGI.app"
codesign --force --sign - --timestamp=none "$APP/Contents/Helpers/OpenIGI.app" 2>/dev/null
codesign --force --sign - --timestamp=none "$APP" 2>/dev/null
codesign --verify --deep --strict "$APP"

ZIP="$DIST/OpenIGI-Mac-$RID.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "app built: $APP ($(du -sh "$ZIP" | cut -f1) zipped)"
