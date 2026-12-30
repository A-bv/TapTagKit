import Foundation

/// Localized strings shipped by the package (English + French). Resolved from
/// `Bundle.module` so they follow the app's language, and overridable per
/// instance through ``TapTextView/Configuration/Accessibility``.
enum L {
    // Keys — kept together so the string table stays in sync with the code.
    private enum Key {
        static let select = "ttk.select"
        static let copy = "ttk.copy"
        static let cut = "ttk.cut"
        static let group = "ttk.group"
        static let deselect = "ttk.deselect"
        static let delete = "ttk.delete"
        static let done = "ttk.done"
        static let actions = "ttk.actions"
        static let deselectShort = "ttk.deselect.short"
        static let deleteShort = "ttk.delete.short"
        static let cancel = "ttk.cancel"
        static let deleteConfirm = "ttk.deleteConfirm"
        static let hint = "ttk.hint"
        static let editHint = "ttk.editHint"
        static let selected = "ttk.selected"
        static let deselected = "ttk.deselected"
        static let hashtag = "ttk.hashtag"
    }

    static var select: String { string(Key.select, "Select hashtags") }
    static var copy: String { string(Key.copy, "Copy") }
    static var cut: String { string(Key.cut, "Cut") }
    static var group: String { string(Key.group, "Group") }
    static var deselect: String { string(Key.deselect, "Deselect") }
    static var delete: String { string(Key.delete, "Delete") }
    static var done: String { string(Key.done, "Done") }

    /// Label for the button that collapses the other actions into a menu when the bar
    /// has too little room to show them all. "Actions" is the same word in French.
    static var actions: String { string(Key.actions, "Actions") }

    /// Shorter captions for the two longest actions, shown on the bar where the
    /// full word would not fit (French at the default text size). VoiceOver still
    /// reads the full ``deselect`` / ``delete`` label.
    static var deselectShort: String { string(Key.deselectShort, "Deselect") }
    static var deleteShort: String { string(Key.deleteShort, "Delete") }
    static var cancel: String { string(Key.cancel, "Cancel") }
    static var deleteConfirm: String { string(Key.deleteConfirm, "Delete these hashtags?") }
    static var hint: String { string(Key.hint, "Double tap a hashtag to select it.") }
    static var editHint: String { string(Key.editHint, "Double tap to edit.") }

    static func selected(_ tag: String) -> String { String(format: string(Key.selected, "Selected %@"), tag) }
    static func deselected(_ tag: String) -> String { String(format: string(Key.deselected, "Deselected %@"), tag) }

    /// The word VoiceOver speaks for a hashtag, so it reads "hashtag sea"
    /// instead of "number sign sea" for `#sea`.
    static var hashtag: String { string(Key.hashtag, "hashtag") }

    private static func string(_ key: String, _ fallback: String) -> String {
        NSLocalizedString(key, bundle: .module, value: fallback, comment: "")
    }

    /// The package's resource bundle — exposed so tests can read a specific
    /// language's table directly.
    static var bundle: Bundle { .module }
}
