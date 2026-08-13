# Contract: Configuration Schema Addition

Ghostty's configuration file is a stable, documented, user-facing interface (parsed from `src/config/Config.zig`, readable via `ghostty +show-config`). This feature adds exactly one new key to that interface. No other public interface (CLI flags, AppleScript/App Intents surface, C API in `include/ghostty.h`) is added or changed by this feature.

## New key: `macos-sidebar`

| | |
|---|---|
| **Type** | `bool` |
| **Default** | `false` |
| **Platform** | macOS only (ignored by other `apprt` backends, consistent with all existing `macos-*` keys) |
| **Runtime reload** | Applies to new windows only, consistent with other window-chrome keys such as `macos-titlebar-style` |

### Behavior

- When `false` (default): no behavior change from Ghostty today. Windows show the native macOS tab bar exactly as they do now.
- When `true`: each terminal window shows the sidebar described in [spec.md](../spec.md) in place of its native tab bar (FR-020), scoped to that window's own tab group (FR-023).

### Doc-comment (to be added in `src/config/Config.zig`, matching the existing style of sibling `macos-*` boolean keys such as `macos-auto-secure-input`)

```text
/// If true, terminal windows show a resizable, collapsible sidebar listing
/// that window's open tabs (and, for split tabs, their panes) in place of
/// the native macOS tab bar.
///
/// Each row shows the tab's title (or custom name, if renamed) and its
/// assigned tab color, if any. Clicking a row switches to that tab; clicking
/// a nested pane row focuses that specific pane. Rows for tabs or panes that
/// are not focused show a small indicator when they need attention (the same
/// signal that drives the terminal bell today).
///
/// The default value is false. Changing this option at runtime only applies
/// to new windows.
@"macos-sidebar": bool = false,
```

### Compatibility

- Additive only: existing config files with no `macos-sidebar` key continue to behave exactly as today (FR-022).
- No existing key's default or meaning changes.
- No new CLI subcommand or flag is introduced; the key is set the same way as any other Ghostty config value (config file, `+set-config` equivalent, etc. — whatever mechanisms already exist for boolean keys today).

## Non-goals for this contract

- No new AppleScript/App Intents surface is added for the sidebar itself. Existing automation surfaces that already expose tab title (`ScriptTab`, `TerminalEntity`) and tab color continue to work unchanged, since the sidebar only visualizes/edits state (`titleOverride`, `tabColor`) those surfaces already read.
- No new C API (`include/ghostty.h`) additions — the feature is entirely within the macOS `apprt` layer plus one config key.
