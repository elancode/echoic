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
mkdir -p "$ROOT/build"
xcodegen generate >/dev/null
echo "Building…"
# Sign like the published releases (Developer ID). macOS ties permissions such as
# Screen Recording and Accessibility to the signing certificate, so a local build
# signed any other way loses them, and switching back to a release loses them again.
IDENTITY="Developer ID Application"
if ! security find-identity -v -p codesigning | grep -q "\"$IDENTITY"; then
  echo "No \"$IDENTITY\" certificate in the keychain; not installing a build macOS would treat as a different app." >&2
  exit 1
fi
if ! xcodebuild -scheme Echoic -configuration Release -derivedDataPath "$BUILD" \
    -skipPackagePluginValidation \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$IDENTITY" DEVELOPMENT_TEAM=HN2BGT46R6 \
    build >"$BUILD.log" 2>&1; then
  grep -E "error:" "$BUILD.log" | head -20 >&2
  echo "Build failed; full log: $BUILD.log" >&2
  exit 1
fi

BUILT="$BUILD/Build/Products/Release/Echoic.app"
VERSION="$(git describe --tags --dirty 2>/dev/null | sed 's/^v//')"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$BUILT/Contents/Info.plist"
# Editing Info.plist invalidates the app's signature; re-sign the app bundle itself
# (nested frameworks keep the signatures xcodebuild gave them).
codesign --force --sign "$IDENTITY" --options runtime --timestamp=none \
  --entitlements "$ROOT/Echoic/Resources/Echoic.entitlements" "$BUILT"
codesign --verify --deep --strict "$BUILT"

osascript -e 'tell application id "com.echoic.app" to quit' >/dev/null 2>&1 || true
for _ in $(seq 1 15); do pgrep -f "Echoic.app/Contents/MacOS/Echoic$" >/dev/null || break; sleep 1; done
if pgrep -f "Echoic.app/Contents/MacOS/Echoic$" >/dev/null; then
  echo "Echoic didn't quit; not replacing it." >&2
  exit 1
fi

if [ -d "$APP" ]; then mv "$APP" "$HOME/.Trash/Echoic $(date +%Y%m%d-%H%M%S).app"; fi
ditto "$BUILT" "$APP"
# Leave no second runnable copy behind.
rm -rf "$BUILT"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"
open -a "$APP"
echo "Installed and launched Echoic $VERSION from $APP"
