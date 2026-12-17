#!/bin/zsh
set -euo pipefail

DIR="${0:A:h}"
STEAM_APP="${STEAM_APP:-/Applications/Steam.app}"
PLIST="$STEAM_APP/Contents/Info.plist"
TARGET_DYLIB="$STEAM_APP/Contents/MacOS/steam_rounded.dylib"
RADIUS="${1:-}"

if [[ ! -d "$STEAM_APP" ]]; then
  echo "Error: $STEAM_APP not found." >&2
  exit 1
fi

echo "1/5 Compiling universal (arm64 + x86_64) steam_rounded.dylib..."
clang -arch arm64 -arch x86_64 -dynamiclib -fobjc-arc \
  -framework Cocoa -framework QuartzCore -O2 \
  "$DIR/steam_rounded.m" -o "$DIR/steam_rounded.dylib"

echo "2/5 Installing dylib into $STEAM_APP..."
cp "$DIR/steam_rounded.dylib" "$TARGET_DYLIB"

echo "3/5 Updating Info.plist LSEnvironment..."
if [[ ! -f "$DIR/Info.plist.backup" ]]; then
  cp "$PLIST" "$DIR/Info.plist.backup"
fi

# Ensure LSEnvironment dict exists
if ! /usr/libexec/PlistBuddy -c "Print :LSEnvironment" "$PLIST" >/dev/null 2>&1; then
  /usr/libexec/PlistBuddy -c "Add :LSEnvironment dict" "$PLIST"
fi

# Append TARGET_DYLIB to DYLD_INSERT_LIBRARIES without duplicating or clobbering existing entries
EXISTING="$(/usr/libexec/PlistBuddy -c "Print :LSEnvironment:DYLD_INSERT_LIBRARIES" "$PLIST" 2>/dev/null || true)"
if [[ -z "$EXISTING" ]]; then
  /usr/libexec/PlistBuddy -c "Add :LSEnvironment:DYLD_INSERT_LIBRARIES string $TARGET_DYLIB" "$PLIST"
elif [[ ":$EXISTING:" != *":$TARGET_DYLIB:"* ]]; then
  /usr/libexec/PlistBuddy -c "Set :LSEnvironment:DYLD_INSERT_LIBRARIES ${EXISTING}:${TARGET_DYLIB}" "$PLIST"
fi

if [[ -n "$RADIUS" ]]; then
  if /usr/libexec/PlistBuddy -c "Print :LSEnvironment:STEAM_CORNER_RADIUS" "$PLIST" >/dev/null 2>&1; then
    /usr/libexec/PlistBuddy -c "Set :LSEnvironment:STEAM_CORNER_RADIUS $RADIUS" "$PLIST"
  else
    /usr/libexec/PlistBuddy -c "Add :LSEnvironment:STEAM_CORNER_RADIUS string $RADIUS" "$PLIST"
  fi
fi

echo "4/5 Ad-hoc signing dylib and Steam.app..."
codesign --force --sign - "$TARGET_DYLIB"
codesign --force --sign - "$STEAM_APP"

echo "5/5 Refreshing LaunchServices registration..."
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$STEAM_APP"

echo ""
echo "Done! Quit Steam completely (Cmd+Q) and reopen it normally from your Dock or Spotlight."
