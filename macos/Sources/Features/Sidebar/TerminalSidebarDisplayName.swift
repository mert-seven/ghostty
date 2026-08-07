/// Pure display-name and child-visibility rules for the terminal sidebar, kept free of
/// `TerminalController`/`NSWindow` so they can be unit tested without a live `ghostty_app_t`.
enum TerminalSidebarDisplayName {
    /// Matches the fallback chain already used by the command palette's jump list
    /// (`TerminalCommandPalette.swift`): explicit rename wins, then the window title,
    /// then "Untitled".
    static func resolve(titleOverride: String?, windowTitle: String?) -> String {
        if let titleOverride, !titleOverride.isEmpty {
            return titleOverride
        }
        if let windowTitle, !windowTitle.isEmpty {
            return windowTitle
        }
        return "Untitled"
    }
}

enum TerminalSidebarChildVisibility {
    /// A tab's row shows child rows only when it holds more than one surface (i.e. it's
    /// split). A single-surface tab shows no disclosure.
    static func shouldShowChildren(surfaceCount: Int) -> Bool {
        surfaceCount > 1
    }
}
