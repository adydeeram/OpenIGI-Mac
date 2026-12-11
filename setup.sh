#!/usr/bin/env bash
# One command to build and open OpenIGI on this Mac:
#
#   ./setup.sh            build for this Mac (Intel or Apple silicon) and open the app
#   ./setup.sh --intel    build the Intel version (to copy to an Intel Mac)
#   ./setup.sh --no-open  build only
#   ./setup.sh --rebuild  build again even if nothing changed
#
# It installs .NET into this folder (nothing system-wide), downloads the pinned OpenIGI source, applies the
# Wi-Fi and Mac fixes in patches/, builds the game and the launcher, and puts OpenIGI.app in dist/.
# Run it again any time: finished steps are skipped, and if nothing changed it just opens the app.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

# Every player must build the same OpenIGI, or their games can't see each other.
OPENIGI_REPO="https://github.com/OpenIGI/OpenIGI.git"
OPENIGI_COMMIT="32d08e9985a86dd5987e6f58fc3ee8507a769276"

OPEN=1
REBUILD=0
case "$(uname -m)" in arm64) RID=osx-arm64 ;; *) RID=osx-x64 ;; esac
for arg in "$@"; do
  case "$arg" in
    --intel) RID=osx-x64 ;;
    --arm|--apple-silicon) RID=osx-arm64 ;;
    --no-open) OPEN=0 ;;
    --rebuild) REBUILD=1 ;;
    -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg (try --help)" >&2; exit 2 ;;
  esac
done

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }

step "Checking this Mac"
MACOS="$(sw_vers -productVersion)"
if [ "${MACOS%%.*}" -lt 14 ]; then
  echo "OpenIGI needs macOS 14 (Sonoma) or newer; this Mac has $MACOS." >&2
  exit 1
fi
if ! xcrun --find swiftc >/dev/null 2>&1 || ! xcrun --find codesign >/dev/null 2>&1; then
  echo "Apple's Command Line Tools are needed. A window will ask to install them;"
  echo "when that finishes, run ./setup.sh again."
  xcode-select --install 2>/dev/null || true
  exit 1
fi
echo "macOS $MACOS, building $RID"

step "Installing .NET into $ROOT/.dotnet (once)"
if ! "$ROOT/.dotnet/dotnet" --list-sdks 2>/dev/null | grep -q '^10\.'; then
  curl -fsSL https://dot.net/v1/dotnet-install.sh -o "$ROOT/.dotnet-install.sh"
  bash "$ROOT/.dotnet-install.sh" --channel 10.0 --install-dir "$ROOT/.dotnet" --no-path
  rm -f "$ROOT/.dotnet-install.sh"
fi
"$ROOT/.dotnet/dotnet" --list-sdks | tail -1

step "Getting OpenIGI ${OPENIGI_COMMIT:0:7}"
if [ ! -d "$ROOT/OpenIGI/.git" ]; then
  git init -q "$ROOT/OpenIGI"
  git -C "$ROOT/OpenIGI" remote add origin "$OPENIGI_REPO"
fi
if [ "$(git -C "$ROOT/OpenIGI" rev-parse HEAD 2>/dev/null)" != "$OPENIGI_COMMIT" ]; then
  git -C "$ROOT/OpenIGI" fetch -q --depth 1 origin "$OPENIGI_COMMIT"
  git -C "$ROOT/OpenIGI" checkout -q --force "$OPENIGI_COMMIT"
fi

step "Applying the Wi-Fi changes"
for patch in "$ROOT"/patches/*.patch; do
  if git -C "$ROOT/OpenIGI" apply --reverse --check "$patch" 2>/dev/null; then
    echo "already applied: $(basename "$patch")"
  else
    git -C "$ROOT/OpenIGI" apply "$patch"
    echo "applied: $(basename "$patch")"
  fi
done

# A fingerprint of everything that goes into the app. If it matches the last build, there is nothing to rebuild.
build_stamp() {
  {
    echo "$RID $OPENIGI_COMMIT"
    git -C "$ROOT/OpenIGI" diff HEAD
    git -C "$ROOT/OpenIGI" ls-files --others --exclude-standard -z -- apps src | xargs -0 shasum 2>/dev/null || true
    shasum "$ROOT"/patches/*.patch "$ROOT"/launcher/* "$ROOT"/scripts/*
  } | shasum | cut -d' ' -f1
}
STAMP_FILE="$ROOT/dist/.build-stamp"
STAMP="$(build_stamp)"
if [ "$REBUILD" = 0 ] && [ -d "$ROOT/dist/OpenIGI.app" ] && [ "$(cat "$STAMP_FILE" 2>/dev/null)" = "$STAMP" ]; then
  step "Nothing changed since the last build, skipping it (use --rebuild to build anyway)"
else
  step "Building the game (a few minutes the first time)"
  "$ROOT/scripts/build-engine.sh" "$RID"

  step "Building the OpenIGI app"
  "$ROOT/scripts/build-app.sh" "$RID"
  echo "$STAMP" > "$STAMP_FILE"
fi

step "Done"
echo "App:   $ROOT/dist/OpenIGI.app"
echo "Share: $ROOT/dist/OpenIGI-Mac-$RID.zip"
echo "In the app, choose your game folders, then Play, or Host Game / Scan Wi-Fi."
if [ "$OPEN" = 1 ]; then open "$ROOT/dist/OpenIGI.app"; fi
