#!/bin/zsh
set -euo pipefail

STEAM_APP="${STEAM_APP:-/Applications/Steam.app}"
PLIST="$STEAM_APP/Contents/Info.plist"
TARGET_DYLIB="$STEAM_APP/Contents/MacOS/steam_rounded.dylib"

if [[ ! -d "$STEAM_APP" ]]; then
  echo "Error: $STEAM_APP not found." >&2
  exit 1
fi

echo "1/4 Removing $TARGET_DYLIB..."
rm -f "$TARGET_DYLIB"

echo "2/4 Cleaning Info.plist LSEnvironment..."
EXISTING="$(/usr/libexec/PlistBuddy -c "Print :LSEnvironment:DYLD_INSERT_LIBRARIES" "$PLIST" 2>/dev/null || true)"
if [[ -n "$EXISTING" ]]; then
  # Filter out TARGET_DYLIB from colon-separated list
  NEW_VAL=""
  IFS=':' read -rA PARTS <<< "$EXISTING"
  for p in "${PARTS[@]}"; do
    if [[ -n "$p" && "$p" != "$TARGET_DYLIB" ]]; then
      NEW_VAL="${NEW_VAL:+$NEW_VAL:}$p"
    fi
  done
  if [[ -z "$NEW_VAL" ]]; then
    /usr/libexec/PlistBuddy -c "Delete :LSEnvironment:DYLD_INSERT_LIBRARIES" "$PLIST"
  else
    /usr/libexec/PlistBuddy -c "Set :LSEnvironment:DYLD_INSERT_LIBRARIES $NEW_VAL" "$PLIST"
  fi
fi

/usr/libexec/PlistBuddy -c "Delete :LSEnvironment:STEAM_CORNER_RADIUS" "$PLIST" >/dev/null 2>&1 || true

echo "3/4 Ad-hoc re-signing Steam.app..."
codesign --force --sign - "$STEAM_APP"

echo "4/4 Refreshing LaunchServices registration..."
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$STEAM_APP"

echo ""
echo "Uninstalled! Quit Steam completely (Cmd+Q) and reopen it."
