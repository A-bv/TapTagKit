import UIKit

extension TapTextView {
    /// The text-input range covering `range`, or nil when it can't be placed —
    /// an empty document, or an offset past the end of the text.
    func textInputRange(for range: NSRange) -> UITextRange? {
        guard let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length) else { return nil }
        return textRange(from: start, to: end)
    }

    /// The non-empty glyph rectangles of `range`, one per line it spans, so a run
    /// wrapped onto more than one line is covered on every line. `firstRect` alone
    /// would return only the first line.
    func lineRects(for range: NSRange) -> [CGRect] {
        guard let textRange = textInputRange(for: range) else { return [] }
        return selectionRects(for: textRange).map(\.rect).filter { !$0.isNull && !$0.isEmpty }
    }
}
