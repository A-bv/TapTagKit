import UIKit

/// VoiceOver support: exposing each hashtag as its own element while selecting,
/// keeping their frames current, and speaking a word in place of the `#` symbol.
/// The UIKit overrides that drive this live on ``TapTextView`` itself.
extension TapTextView {
    /// The VoiceOver spoken form of a hashtag, e.g. "hashtag sea" for `sea`,
    /// using the configured word so VoiceOver doesn't read `#` as "number sign".
    func spokenHashtagName(_ word: String) -> String {
        let spoken = configuration.accessibility.spokenHashtagWord
        return spoken.isEmpty ? word : "\(spoken) \(word)"
    }

    /// Builds one element per hashtag occurrence; the overlay cache keeps them
    /// stable across UIKit's multi-call reads.
    func buildTagAccessibilityElements() -> [TagAccessibilityElement] {
        return viewModel.hashtagTokens(in: text ?? "").map { token in
            TagAccessibilityElement(
                container: self,
                word: token.word,
                range: token.range,
                frame: accessibilityFrame(for: token.range),
                isSelected: viewModel.isSelected(token.word),
                spokenLabel: spokenHashtagName(token.word)
            ) { [weak self] word in
                self?.processTappedWord(tappedWord: word)
            }
        }
    }

    /// Drops the cache so the next read rebuilds the elements.
    func invalidateTagAccessibilityElements() {
        cachedTagElements = nil
    }

    /// Refreshes the cached elements' frames in place after a scroll or resize.
    func refreshTagAccessibilityElementFrames() {
        guard isSelecting, UIAccessibility.isVoiceOverRunning, let elements = cachedTagElements else { return }
        for element in elements {
            element.accessibilityFrameInContainerSpace = accessibilityFrame(for: element.range)
        }
    }

    /// Nudges VoiceOver to re-read the tag elements after a selection change.
    func refreshAccessibilityIfNeeded() {
        guard isSelecting, UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    private func accessibilityFrame(for range: NSRange) -> CGRect {
        guard let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length),
              let textRange = textRange(from: start, to: end) else { return .zero }
        // Union every line's rectangle so a tag wrapped onto a second line gets a
        // frame that covers all of it, not just its first line (firstRect alone).
        let rects = selectionRects(for: textRange).map(\.rect).filter { !$0.isNull && !$0.isEmpty }
        guard let first = rects.first else { return firstRect(for: textRange) }
        return rects.dropFirst().reduce(first) { $0.union($1) }
    }
}
