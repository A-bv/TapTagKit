import UIKit

extension TapTextView {

    // MARK: - Highlighting

    /// Marks each range we tint, storing that range's original colors, so the
    /// overlay is fully reversible. The clean text is therefore always
    /// recoverable from the live text (``cleanText``) — no separate snapshot of
    /// the caller's text is kept, so typing or restyling can never drift out of
    /// sync with it.
    private static let highlightKey = NSAttributedString.Key("TapTagKit.highlight")

    /// The caller's text as it stands now, with our highlight overlay removed and
    /// the original colors restored. Derived from the live text view every time.
    var cleanText: NSAttributedString {
        stripHighlight(from: attributedText ?? NSAttributedString(string: text ?? ""))
    }

    /// Returns `source` with every range we highlighted restored to its original
    /// colors and the marker removed.
    private func stripHighlight(from source: NSAttributedString) -> NSMutableAttributedString {
        let result = NSMutableAttributedString(attributedString: source)
        let whole = NSRange(location: 0, length: result.length)
        result.enumerateAttribute(Self.highlightKey, in: whole) { value, range, _ in
            guard let original = value as? [NSAttributedString.Key: Any] else { return }
            result.removeAttribute(.backgroundColor, range: range)
            result.removeAttribute(.foregroundColor, range: range)
            result.addAttributes(original, range: range)
            result.removeAttribute(Self.highlightKey, range: range)
        }
        return result
    }

    /// Re-applies the highlight overlay to the current selection, working from
    /// the live text so anything typed or restyled since is kept.
    func applyHighlighting(preservingScroll: Bool = true) {
        render(cleanText, preservingScroll: preservingScroll)
    }

    /// Re-applies the selection highlight, which assigning `text` drops. The
    /// SwiftUI adapter calls this after it replaces the bound text, so a tag
    /// selected during a session stays highlighted across an outside edit.
    func reapplyHighlight() {
        applyHighlighting()
    }

    /// Tints the selected tags in `clean` and writes the result. Reassigning
    /// `attributedText` resets scroll and caret, so we skip the write when
    /// nothing changed and otherwise restore the scroll offset and caret — a tap
    /// shouldn't jump a scrolled text view to the top or move the insertion point.
    /// Callers that just rewrote the text (group/delete/clean-up) pass the new
    /// clean text and `preservingScroll: false`.
    func render(_ clean: NSAttributedString, preservingScroll: Bool) {
        let result = NSMutableAttributedString(attributedString: clean)
        for range in viewModel.highlightRanges(in: result.string) {
            // Capture the original colors run by run within the tag, so a tag
            // whose characters were colored differently (say a tinted `#`) is
            // restored exactly, not flattened to the first character's colors.
            var runs: [(NSRange, [NSAttributedString.Key: Any])] = []
            result.enumerateAttributes(in: range, options: []) { attributes, runRange, _ in
                var original: [NSAttributedString.Key: Any] = [:]
                if let background = attributes[.backgroundColor] { original[.backgroundColor] = background }
                if let foreground = attributes[.foregroundColor] { original[.foregroundColor] = foreground }
                runs.append((runRange, original))
            }
            for (runRange, original) in runs {
                result.addAttributes([
                    .backgroundColor: configuration.tagHighlightColor,
                    .foregroundColor: configuration.selectedTagTextColor,
                    Self.highlightKey: original,
                ], range: runRange)
            }
        }
        guard !result.isEqual(to: attributedText) else { return }
        // A highlight-only change (a selection toggle) leaves the text and its
        // layout alone, so the non-tag runs can be reused; only a rewrite (group,
        // delete, clean-up) changes the text and needs them measured again.
        let textChanged = (text ?? "") != result.string
        // Reassigning attributedText collapses the caret to the end, so save and
        // restore it with the scroll offset on the highlight path, where the text
        // content is unchanged. The rewrite paths pass preservingScroll: false and
        // let it reset, since their new text makes the old position meaningless.
        let savedOffset = contentOffset
        let savedSelection = selectedRange
        attributedText = result
        if preservingScroll {
            contentOffset = savedOffset
            selectedRange = savedSelection
        }
        // Clear the typing overlay last: restoring the selection above reloads
        // typingAttributes from the tag before the caret, undoing an earlier clear.
        clearTypingOverlay()
        if textChanged {
            invalidateTagAccessibilityElements()
        } else {
            invalidateHighlightAccessibilityElements()
        }
        refreshAccessibilityIfNeeded()
    }

    /// Stops text typed after a highlighted tag from wearing the tag's colors.
    /// UIKit seeds the typing attributes from the character before the caret but
    /// drops our marker, so we read it straight from that character in the live
    /// text: ours where the tag is highlighted (put back to the tag's originals),
    /// the app's own otherwise, so new text keeps its color instead of the tag's.
    private func clearTypingOverlay() {
        let text = attributedText ?? NSAttributedString()
        let caret = selectedRange.location
        let index = caret > 0 ? caret - 1 : caret
        guard index < text.length,
              let original = text.attribute(Self.highlightKey, at: index, effectiveRange: nil)
                as? [NSAttributedString.Key: Any] else { return }
        for key in [NSAttributedString.Key.backgroundColor, .foregroundColor] {
            if let value = original[key] {
                typingAttributes[key] = value
            } else {
                typingAttributes.removeValue(forKey: key)
            }
        }
    }
}
