# SteamMacRoundedWindowCorners

Makes the Steam window have the same 16pt corner radius as all other windows on MacOS 27+

<table>
  <tr>
    <td><img src="images/RoundedCorners1.png" alt="Steam rounded corner 1" /></td>
    <td><img src="images/RoundedCorners2.png" alt="Steam rounded corner 2" /></td>
  </tr>
</table>

## How this works

`steam_rounded.m` compiles into a tiny universal (`arm64` + `x86_64`) dynamic library (`steam_rounded.dylib`) loaded into Steam via `DYLD_INSERT_LIBRARIES`. At launch, it:

1. Checks the executable name and **only activates inside `steam_osx` and `Steam Helper`** — games and other child processes are untouched.
2. Swizzles `NSWindow` methods to make Steam's main windows non-opaque (`opaque = NO`, `backgroundColor = clearColor`) and clips `contentView.layer` with `cornerRadius` + `kCACornerCurveContinuous` + `masksToBounds = YES` and a matching window drop shadow.
3. Automatically skips fullscreen windows, context menus, tooltips, popups (`level > NSNormalWindowLevel`), tiny utility windows (`< 200x120`), and internal macOS text-input windows (`TUI*` / `_NS*`).

No SIP changes are required because Steam's macOS binaries (`steam_osx` and `Steam Helper`) do not enforce Hardened Runtime or Library Validation.

## Prerequisites

- macOS (Apple Silicon or Intel)
- Xcode Command Line Tools (`clang`):
  ```zsh
  xcode-select --install
  ```

## Quick Install (Works with normal Dock icon)

```zsh
git clone https://github.com/AlexPygin/SteamMacRoundedWindowCorners.git
cd SteamMacRoundedWindowCorners
./install.sh
```

Optionally pass a custom corner radius in points (default is `16`):

```zsh
./install.sh 18
```

Then **quit Steam completely** (`Cmd+Q`) and reopen it normally from your Dock, Applications folder, or Spotlight.

## Exact Manual Instructions

If you prefer to perform every step yourself instead of running `install.sh`:

### 1. Compile the universal `.dylib`

```zsh
clang -arch arm64 -arch x86_64 -dynamiclib -fobjc-arc \
  -framework Cocoa -framework QuartzCore -O2 \
  steam_rounded.m -o steam_rounded.dylib
```

### 2. Copy it into `/Applications/Steam.app`

```zsh
cp steam_rounded.dylib /Applications/Steam.app/Contents/MacOS/steam_rounded.dylib
```

### 3. Add it to `Steam.app/Contents/Info.plist`

First back up `Info.plist`:

```zsh
cp /Applications/Steam.app/Contents/Info.plist ./Info.plist.backup
```

Check whether `LSEnvironment` / `DYLD_INSERT_LIBRARIES` already exists:

```zsh
/usr/libexec/PlistBuddy -c "Print :LSEnvironment" /Applications/Steam.app/Contents/Info.plist
```

- **If `LSEnvironment` does not exist yet:**
  ```zsh
  /usr/libexec/PlistBuddy -c "Add :LSEnvironment dict" /Applications/Steam.app/Contents/Info.plist
  /usr/libexec/PlistBuddy -c "Add :LSEnvironment:DYLD_INSERT_LIBRARIES string /Applications/Steam.app/Contents/MacOS/steam_rounded.dylib" /Applications/Steam.app/Contents/Info.plist
  ```
- **If `LSEnvironment` exists, but `DYLD_INSERT_LIBRARIES` does not:**
  ```zsh
  /usr/libexec/PlistBuddy -c "Add :LSEnvironment:DYLD_INSERT_LIBRARIES string /Applications/Steam.app/Contents/MacOS/steam_rounded.dylib" /Applications/Steam.app/Contents/Info.plist
  ```
- **If `DYLD_INSERT_LIBRARIES` already exists** (append with a colon `:` so you don't overwrite existing entries):
  ```zsh
  EXISTING="$(/usr/libexec/PlistBuddy -c "Print :LSEnvironment:DYLD_INSERT_LIBRARIES" /Applications/Steam.app/Contents/Info.plist)"
  /usr/libexec/PlistBuddy -c "Set :LSEnvironment:DYLD_INSERT_LIBRARIES ${EXISTING}:/Applications/Steam.app/Contents/MacOS/steam_rounded.dylib" /Applications/Steam.app/Contents/Info.plist
  ```

### 4. Ad-hoc sign and refresh LaunchServices

```zsh
codesign --force --sign - /Applications/Steam.app/Contents/MacOS/steam_rounded.dylib
codesign --force --sign - /Applications/Steam.app
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Steam.app
```

### 5. Restart Steam

Quit Steam (`Cmd+Q`) and reopen it normally from your Dock or Spotlight.

## Non-Invasive Test Run (Without Modifying `Steam.app`)

If you want to try it first without touching `/Applications/Steam.app`:

```zsh
./launch-steam.sh
```

You can also test a custom radius or enable debug logging to `/tmp/steam_rounded.log`:

```zsh
STEAM_CORNER_RADIUS=18 STEAM_ROUNDED_DEBUG=1 ./launch-steam.sh
```

*(Note: Launching the inner `Steam.AppBundle` binary directly via `launch-steam.sh` will temporarily show a second circular Steam icon in the Dock; use `install.sh` for normal Dock integration.)*

## Configuration

| Environment Variable | Default | Description |
| --- | --- | --- |
| `STEAM_CORNER_RADIUS` | `16` | Window corner radius in points (`0`–`64`). |
| `STEAM_ROUNDED_DEBUG` | `0` | Set to `1` to log hooked windows to `/tmp/steam_rounded.log`. |

To change the corner radius after installing, either re-run `./install.sh <radius>` or update `:LSEnvironment:STEAM_CORNER_RADIUS` in `/Applications/Steam.app/Contents/Info.plist`, re-sign, and run `lsregister -f /Applications/Steam.app`.

## Uninstall

```zsh
./uninstall.sh
```

Then quit Steam (`Cmd+Q`) and reopen it.

## Notes

- **Steam updates:** Regular Steam client updates live in `~/Library/Application Support/Steam/` and do not overwrite `/Applications/Steam.app`. Only rare Steam bootstrapper updates can reset `/Applications/Steam.app/Contents/Info.plist` — if that happens, just re-run `./install.sh`.
- **Games:** The dylib checks `_NSGetExecutablePath` on load and immediately returns for any binary other than `steam_osx` or `Steam Helper`, so games launched from Steam are unaffected.

## License

MIT
