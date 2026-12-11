#!/usr/bin/env bash
# Builds the OpenIGI game app for one Mac architecture, with the dedicated server (also used for Wi-Fi scans)
# in Contents/MacOS/server and every file ad-hoc signed.
#   scripts/build-engine.sh osx-arm64|osx-x64
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RID="${1:?usage: build-engine.sh osx-arm64|osx-x64}"
REPO="$ROOT/OpenIGI"
export DOTNET_ROOT="$ROOT/.dotnet" PATH="$ROOT/.dotnet:$PATH" DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
APP="$REPO/artifacts/stage/game-$RID/OpenIGI.app"
LOG="${DIST:-$ROOT/dist}/build-$RID.log"
mkdir -p "${DIST:-$ROOT/dist}"
: > "$LOG"

# The project's own packaging. Its last step, signing the whole bundle, fails on recent macOS (every file in
# Contents/MacOS must be signed), so that failure is expected and the bundle is signed file by file below.
echo "game..."
"$REPO/tools/package-macos.sh" "$RID" 0.0.0-local >>"$LOG" 2>&1 || true
if [ ! -x "$APP/Contents/MacOS/OpenIGI.Desktop" ]; then
  echo "error: the game did not build; see $LOG" >&2
  tail -20 "$LOG" >&2
  exit 1
fi

# The dedicated server beside the game, where the game's own Host looks for it.
echo "server..."
rm -rf "$APP/Contents/MacOS/server"
dotnet publish "$REPO/apps/OpenIGI.Server/OpenIGI.Server.csproj" -c Release --runtime "$RID" --self-contained true \
  -p:DataChannelRuntimeIdentifier="$RID" --output "$APP/Contents/MacOS/server" >>"$LOG" 2>&1 \
  || { echo "error: the server did not build; see $LOG" >&2; tail -20 "$LOG" >&2; exit 1; }
cp "$REPO/apps/OpenIGI.Server/server.cfg.example" "$APP/Contents/MacOS/server/"

echo "signing..."
find "$APP/Contents/MacOS" "$APP/Contents/Frameworks" -type f ! -path "$APP/Contents/MacOS/OpenIGI.Desktop" -print0 \
  | while IFS= read -r -d '' f; do codesign --force --sign - --timestamp=none "$f" 2>/dev/null; done
codesign --force --sign - --timestamp=none "$APP" 2>>"$LOG"
codesign --verify --deep --strict "$APP"
echo "game built: $APP"
