import UIKit

/// A VoiceOver element for one hashtag occurrence while a selection session is
/// active. It reads as a button whose value reflects selection, and activating
/// it (VoiceOver double-tap) toggles that tag — exactly like a sighted tap.
final class TagAccessibilityElement: UIAccessibilityElement {
    /// The tag word, without the leading `#`.
    let word: String
    /// The token's range in the text, used to recompute the frame after a scroll.
    let range: NSRange
    private let onActivate: (String) -> Void

    init(
        container: Any,
        word: String,
        range: NSRange,
        frame: CGRect,
        isSelected: Bool,
        spokenLabel: String,
        language: String?,
        onActivate: @escaping (String) -> Void
    ) {
        self.word = word
        self.range = range
        self.onActivate = onActivate
        super.init(accessibilityContainer: container)
        // Spoken form, e.g. "hashtag sea" — not "#sea", which VoiceOver reads as
        // "number sign sea". The visible text keeps its `#`.
        accessibilityLabel = spokenLabel
        // Read in the content's own language, so an English tag isn't spoken in the
        // device's accent; nil leaves VoiceOver on the device voice.
        accessibilityLanguage = language
        accessibilityFrameInContainerSpace = frame
        // `.selected` makes VoiceOver announce "selected"; `.button` prompts
        // "double-tap to activate".
        accessibilityTraits = isSelected ? [.button, .selected] : .button
    }

    override func accessibilityActivate() -> Bool {
        onActivate(word)
        return true
    }
}
