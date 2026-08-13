# Build & Check Guide (macOS)

Practical, verified commands for building and validating Ghostty on macOS
during development. See [HACKING.md](HACKING.md) for the general contributor
guide and [AGENTS.md](AGENTS.md) for the terse agent-facing command summary.

## Prerequisites

- **Zig**: version pinned in `build.zig.zon` (`zig version` to check).
- **Xcode**: required to build/test the macOS app itself. Command Line Tools
  alone are *not* enough (`xcodebuild` will fail with "requires Xcode").
  Verify with:

  ```shell
  xcodebuild -version
  ```

  If it reports a CLT-only error, point `xcode-select` at a full Xcode install:

  ```shell
  sudo xcode-select --switch /Applications/Xcode.app
  ```

- **SwiftLint** (optional, but required for the formatting check below):

  ```shell
  which swiftlint || brew install swiftlint
  ```

## 1. Build the core (Zig)

```shell
zig build                        # builds everything, including the macOS app bundle
zig build -Demit-macos-app=false  # skip the macOS app bundle — faster if you only touched src/
```

The plain `zig build` internally runs `xcodebuild -target Ghostty -configuration
Debug` as its final step to produce `Ghostty.app`. Its own output only shows a
terse `SwiftCompile ... (N failures)` summary on failure — **not** per-line
Swift compiler errors. If it fails, go to step 2 for real diagnostics.

## 2. Build the macOS app directly (real Swift errors)

Once `GhosttyKit.xcframework` exists (produced by step 1), you can invoke
Xcode directly and get full compiler diagnostics:

```shell
xcodebuild -project ./macos/Ghostty.xcodeproj -target Ghostty -configuration Debug
```

Redirect to a file and grep if the output is too long to read directly:

```shell
xcodebuild -project ./macos/Ghostty.xcodeproj -target Ghostty -configuration Debug \
  > /tmp/xcodebuild.log 2>&1
grep -n "error:" /tmp/xcodebuild.log
```

## 3. Run the app

```shell
zig build run                          # rebuilds if needed, then launches
open macos/build/Debug/Ghostty.app      # launches the already-built Debug app directly
```

### Enabling opt-in features (e.g. the terminal sidebar)

Some features (like `macos-sidebar`) are opt-in via the config file at
`~/.config/ghostty/config` (or `~/Library/Application Support/com.mitchellh.ghostty/config`):

```shell
mkdir -p ~/.config/ghostty
echo "macos-sidebar = true" >> ~/.config/ghostty/config
```

Quit any running Ghostty instance first — most window-chrome config keys
(including `macos-sidebar`) only apply to **new** windows, not ones already open.

## 4. Run tests

**Zig tests** (core, non-UI code — e.g. `src/config/Config.zig`):

```shell
zig build test -Dtest-filter="<name>"   # prefer a filter, full suite is slow
```

**Swift/XCTest-style tests** (`macos/Tests/`, uses the `Testing` framework —
`@Test`/`#expect`, not classic `XCTestCase`):

```shell
xcodebuild test -project ./macos/Ghostty.xcodeproj -scheme Ghostty \
  -destination 'platform=macOS,arch=arm64' \
  -only-testing:GhosttyTests/<SuiteName>   # omit to run the whole GhosttyTests target
```

Specifying `arch=arm64` avoids a multi-architecture destination ambiguity
warning/slowdown on Apple Silicon. Look for `** TEST SUCCEEDED **` / `**
TEST FAILED **` and `Test case '...' passed/failed on ...` lines in the output.

## 5. Formatting & linting

```shell
zig fmt --check .                                  # non-destructive; add file paths to scope it
swiftlint lint --strict --fix <files...>           # autocorrects, then re-run without --fix:
swiftlint lint --strict <files...>                 # --strict has no effect combined with --fix
```

`zig fmt .` (no `--check`) will also try to reformat vendored dependency
sources under `zig-pkg/` — leave those alone; only pass explicit paths under
`src/` if you want to avoid touching vendored code.

## Known gotchas

- **Transient "missing Metal Toolchain" failure**: `zig build`/`zig build
  test` occasionally fails once with `cannot execute tool 'metal' due to
  missing Metal Toolchain`, then succeeds on a plain retry. Retry once before
  concluding Metal tooling is actually broken.
- **`-Dtarget=x86_64-linux-gnu` is not a workaround** for the above — it
  switches to the GTK `apprt` backend instead, which then fails on missing
  `gtk/gtk.h` / `adwaita.h` system headers unless you have the Linux GTK
  toolchain installed.
- **`NSWindowTabGroup.isTabBarVisible` is get-only.** To change it
  programmatically, check the current value and call `window.toggleTabBar(nil)`
  (the same action the native "Show/Hide Tab Bar" menu item invokes) rather
  than assigning the property directly.
