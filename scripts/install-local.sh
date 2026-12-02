#!/bin/bash
# Builds the working tree and installs it as /Applications/Echoic.app, the one
# copy of Echoic that should ever run on this Mac. The installed version reads
# like "0.1.16-3-gabc1234" (from git describe) so Settings shows what's running.
#
# Refuses to replace the app while a recording is in progress.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="/Applications/Echoic.app"
DATA="$HOME/Library/Application Support/Echoic"
BUILD="$ROOT/build/local"

if [ -f "$DATA/echoic.db" ]; then
  recording=$(sqlite3 -readonly "$DATA/echoic.db" "SELECT count(*) FROM meeting WHERE status='recording'")
  recent=$(find "$DATA/meetings" -type f -newermt "$(date -v-2M +%Y-%m-%dT%H:%M:%S)" 2>/dev/null | wc -l | tr -d ' ')
  if [ "$recording" != "0" ] || [ "$recent" != "0" ]; then
    echo "Echoic is recording (or wrote audio in the last 2 minutes). Stop the recording first." >&2
    exit 1
  fi
fi

cd "$ROOT"
xcodegen generate >/dev/null
echo "Building…"
if ! xcodebuild -scheme Echoic -configuration Release -derivedDataPath "$BUILD" build >"$BUILD.log" 2>&1; then
  grep -E "error:" "$BUILD.log" | head -20 >&2
  echo "Build failed; full log: $BUILD.log" >&2
  exit 1
fi

BUILT="$BUILD/Build/Products/Release/Echoic.app"
VERSION="$(git describe --tags --dirty 2>/dev/null | sed 's/^v//')"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$BUILT/Contents/Info.plist"
codesign --force --deep --sign "Apple Development" "$BUILT" >/dev/null 2>&1 || codesign --force --deep --sign - "$BUILT"

osascript -e 'tell application id "com.echoic.app" to quit' >/dev/null 2>&1 || true
for _ in $(seq 1 15); do pgrep -f "Echoic.app/Contents/MacOS/Echoic$" >/dev/null || break; sleep 1; done
if pgrep -f "Echoic.app/Contents/MacOS/Echoic$" >/dev/null; then
  echo "Echoic didn't quit; not replacing it." >&2
  exit 1
fi

if [ -d "$APP" ]; then mv "$APP" "$HOME/.Trash/Echoic $(date +%Y%m%d-%H%M%S).app"; fi
ditto "$BUILT" "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"
open -a "$APP"
echo "Installed and launched Echoic $VERSION from $APP"
