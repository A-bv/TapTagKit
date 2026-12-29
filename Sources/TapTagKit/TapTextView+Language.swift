import UIKit

/// Marks the text itself with the content language, so VoiceOver speaks a line read
/// with the finger in that language: a line comes straight from the text, not from an
/// element that could carry its own `accessibilityLanguage`.
extension TapTextView {
    /// Tells our language marks from a language the app set itself, which is left alone.
    private static let languageKey = NSAttributedString.Key("TapTagKit.language")
    /// Tells our `#` pronunciation from one the app set itself.
    private static let hashKey = NSAttributedString.Key("TapTagKit.hash")
    /// "hashtag" in English phonetics, spoken for a `#` instead of "number sign".
    static let spokenHash = "ˈhæʃtæɡ"

    /// Marks text as it enters the storage, whichever way it does: typed, pasted, or
    /// assigned through `text` or `attributedText`.
    @objc func markLanguageOfNewText() {
        guard textStorage.editedMask.contains(.editedCharacters) else { return }
        markLanguage(in: textStorage.editedRange)
        markHashes(in: textStorage.editedRange)
    }

    /// Replaces the marks on the whole text after the configured language changed.
    func refreshLanguage() {
        textStorage.beginEditing()
        Self.removeLanguage(from: textStorage)
        let whole = NSRange(location: 0, length: textStorage.length)
        markLanguage(in: whole)
        markHashes(in: whole)
        textStorage.endEditing()
    }

    private func markLanguage(in range: NSRange) {
        guard let language = configuration.accessibility.language, range.length > 0 else { return }
        var unmarked: [NSRange] = []
        textStorage.enumerateAttribute(.accessibilitySpeechLanguage, in: range) { value, run, _ in
            if value == nil { unmarked.append(run) }
        }
        for run in unmarked {
            textStorage.addAttributes(
                [.accessibilitySpeechLanguage: language, Self.languageKey: true], range: run)
        }
    }

    /// Whether a `#` in the text is spoken as "hashtag": only for English content, whose
    /// voice says "number sign", and only while the app keeps the package's own word.
    private var speaksHashAsHashtag: Bool {
        let accessibility = configuration.accessibility
        let isEnglish = accessibility.language?.lowercased().split(separator: "-").first == "en"
        return isEnglish && accessibility.spokenHashtagWord == L.hashtag
    }

    private func markHashes(in range: NSRange) {
        guard speaksHashAsHashtag, range.length > 0 else { return }
        // Text typed right after a `#` inherits its attributes, so it would be spoken as
        // "hashtag" too: clear our pronunciation from the new text, then mark each `#`.
        var inherited: [NSRange] = []
        textStorage.enumerateAttribute(.accessibilitySpeechIPANotation, in: range) { value, run, _ in
            if value as? String == Self.spokenHash { inherited.append(run) }
        }
        for run in inherited {
            textStorage.removeAttribute(.accessibilitySpeechIPANotation, range: run)
            textStorage.removeAttribute(Self.hashKey, range: run)
        }
        let string = textStorage.string as NSString
        var rest = range
        while case let hash = string.range(of: "#", options: .literal, range: rest), hash.location != NSNotFound {
            if textStorage.attribute(.accessibilitySpeechIPANotation, at: hash.location, effectiveRange: nil) == nil {
                textStorage.addAttributes(
                    [.accessibilitySpeechIPANotation: Self.spokenHash, Self.hashKey: true], range: hash)
            }
            rest = NSRange(location: NSMaxRange(hash), length: NSMaxRange(range) - NSMaxRange(hash))
        }
    }

    /// Removes our marks from `text`, so the app gets its own text back without them.
    static func removeLanguage(from text: NSMutableAttributedString) {
        remove(.accessibilitySpeechLanguage, markedBy: languageKey, from: text)
        remove(.accessibilitySpeechIPANotation, markedBy: hashKey, from: text)
    }

    private static func remove(
        _ attribute: NSAttributedString.Key, markedBy key: NSAttributedString.Key,
        from text: NSMutableAttributedString
    ) {
        var marked: [NSRange] = []
        text.enumerateAttribute(key, in: NSRange(location: 0, length: text.length)) { value, run, _ in
            if value != nil { marked.append(run) }
        }
        for run in marked {
            text.removeAttribute(attribute, range: run)
            text.removeAttribute(key, range: run)
        }
    }
}
