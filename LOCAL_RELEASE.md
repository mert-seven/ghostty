# Local Release & Install (this fork)

How to build a release build of this fork (with the terminal sidebar feature)
and install/update it as your day-to-day `/Applications/Ghostty.app`, replacing
the Homebrew-managed build. See [BUILD_AND_CHECK.md](BUILD_AND_CHECK.md) for the
day-to-day dev build/test/lint loop — this doc is specifically about producing
and installing an optimized build for actual use.

## Background

- `/Applications/Ghostty.app` was originally installed via `brew install --cask
  ghostty`. Homebrew still considers itself the owner of that path.
- This doc's install method **replaces the app bundle in place** without
  unlinking it from Homebrew. That means a future `brew upgrade` / `brew upgrade
  --cask` will silently overwrite this custom build back to the stock release.
  Re-run the **Update** steps below after any such upgrade if you want to keep
  the sidebar build. (If you'd rather stop Homebrew from managing it at all, run
  `brew uninstall --cask ghostty` before the first install below — optional.)

## Prerequisites

Same as [BUILD_AND_CHECK.md](BUILD_AND_CHECK.md): a full Xcode install (not just
Command Line Tools) and the pinned Zig version (`zig version` vs. `build.zig.zon`).

## 1. Build a release binary

```sh
cd "/Users/mert_seven/Desktop/SidePss/ghostty-fork-1-speckit/ghostty"
zig build -Doptimize=ReleaseFast
```

This builds with optimizations and safety checks off (the same mode Ghostty's own
release builds use — see `PACKAGING.md`). Internally this runs `xcodebuild
-configuration ReleaseLocal`, producing the app bundle at:

```
macos/build/ReleaseLocal/Ghostty.app
```

(Not `Debug/Ghostty.app` — that's only produced by a plain `zig build` with no
`-Doptimize` flag, and is unoptimized/slower, meant for development only.)

## 2. Install (first time) / Update (subsequent builds)

The same steps work for both — this always fully replaces whatever's currently
installed with your freshly built app:

```sh
# Quit any running Ghostty first. Window-chrome config keys (like macos-sidebar)
# only apply to new windows, and the app bundle can't be overwritten while running.
osascript -e 'quit app "Ghostty"' 2>/dev/null || true

# Back up whatever's currently installed, then swap in the new build.
# `ditto` (not `cp -R`) correctly preserves resource forks/extended attributes/
# code signature for .app bundles.
rm -rf /Applications/Ghostty.app.bak
mv /Applications/Ghostty.app /Applications/Ghostty.app.bak
ditto "macos/build/ReleaseLocal/Ghostty.app" "/Applications/Ghostty.app"

# Launch it.
open /Applications/Ghostty.app
```

Verify the swap worked and check the build identity:

```sh
/Applications/Ghostty.app/Contents/MacOS/ghostty +version
```

## 3. Enable the sidebar

The sidebar is opt-in and off by default (`macos-sidebar = false`). Your config
lives at `~/Library/Application Support/com.mitchellh.ghostty/config` (this
install has no `~/.config/ghostty/config`, so that's the one actually in effect).
One-time setup:

```sh
mkdir -p ~/Library/Application\ Support/com.mitchellh.ghostty
grep -q '^macos-sidebar' ~/Library/Application\ Support/com.mitchellh.ghostty/config 2>/dev/null \
  || echo "macos-sidebar = true" >> ~/Library/Application\ Support/com.mitchellh.ghostty/config
```

Already-open windows won't pick this up — only new windows do. Quit and relaunch
Ghostty (step 2 above already does this) after changing it.

## Rollback

Restore the previous app bundle from the backup made in step 2:

```sh
osascript -e 'quit app "Ghostty"' 2>/dev/null || true
rm -rf /Applications/Ghostty.app
mv /Applications/Ghostty.app.bak /Applications/Ghostty.app
open /Applications/Ghostty.app
```

To go back to a genuinely Homebrew-managed install afterward:
`brew reinstall --cask ghostty`.

## Quick reference: full rebuild + reinstall in one go

```sh
cd "/Users/mert_seven/Desktop/SidePss/ghostty-fork-1-speckit/ghostty" && \
zig build -Doptimize=ReleaseFast && \
osascript -e 'quit app "Ghostty"' 2>/dev/null; \
rm -rf /Applications/Ghostty.app.bak && \
mv /Applications/Ghostty.app /Applications/Ghostty.app.bak && \
ditto "macos/build/ReleaseLocal/Ghostty.app" "/Applications/Ghostty.app" && \
open /Applications/Ghostty.app
```
