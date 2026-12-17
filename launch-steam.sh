#!/bin/zsh
set -euo pipefail

DIR="${0:A:h}"
DYLIB="$DIR/steam_rounded.dylib"

if [[ ! -f "$DYLIB" ]]; then
  echo "Compiling steam_rounded.dylib..."
  clang -arch arm64 -arch x86_64 -dynamiclib -fobjc-arc \
    -framework Cocoa -framework QuartzCore -O2 \
    "$DIR/steam_rounded.m" -o "$DYLIB"
fi

export DYLD_INSERT_LIBRARIES="${DYLD_INSERT_LIBRARIES:+$DYLD_INSERT_LIBRARIES:}$DYLIB"
export STEAM_CORNER_RADIUS="${STEAM_CORNER_RADIUS:-16}"

STEAM_BIN="$HOME/Library/Application Support/Steam/Steam.AppBundle/Steam/Contents/MacOS/steam_osx"
if [[ ! -x "$STEAM_BIN" ]]; then
  STEAM_BIN="/Applications/Steam.app/Contents/MacOS/steam_osx"
fi

exec "$STEAM_BIN" "$@"
