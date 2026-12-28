import UIKit

extension TapTextView {
    // MARK: - Tapping

    @objc func tapResponse(recognizer: UITapGestureRecognizer) {
        let location = recognizer.location(in: self)
        guard let word = hashtagWord(atPoint: location) else { return }

        services.playSelectionHaptic()
        processTappedWord(tappedWord: word)
    }

    /// The hashtag word (without `#`) whose token contains `index`, or nil.
    func hashtagWord(at index: Int) -> String? {
        viewModel.hashtagWord(in: text ?? "", at: index)
    }

    /// Extra reach around a tag's glyphs, so a tap just past a short tag, or in
    /// the gap between the lines of a wrapped tag, still lands on it without
    /// swallowing taps meant for the empty area around the text.
    private static let tapMargin: CGFloat = 12

    /// The hashtag word (without `#`) a tap at `point` (in this view's
    /// coordinate space) should select, or nil. A tag is hit when the point
    /// lands on its drawn glyphs; otherwise the closest tag within ``tapMargin``
    /// takes the tap, so the end of a tag and the gap between wrapped lines stay
    /// reachable. A tap well away from every tag selects nothing.
    func hashtagWord(atPoint point: CGPoint) -> String? {
        let string = text ?? ""
        var closest: (word: String, distance: CGFloat)?
        for token in viewModel.hashtagTokens(in: string) {
            for rect in tokenLineRects(for: token.range) {
                let distance = rect.distance(to: point)
                if distance == 0 { return token.word }
                if closest == nil || distance < closest!.distance {
                    closest = (token.word, distance)
                }
            }
        }
        guard let closest, closest.distance <= Self.tapMargin else { return nil }
        return closest.word
    }

    /// The non-empty glyph rectangles of a token, one per line it spans, so a
    /// tag wrapped onto a second line is reachable on every line. `firstRect`
    /// alone would return only the first line.
    private func tokenLineRects(for range: NSRange) -> [CGRect] {
        guard let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length),
              let textRange = textRange(from: start, to: end) else { return [] }
        return selectionRects(for: textRange).map(\.rect).filter { !$0.isNull && !$0.isEmpty }
    }
}

private extension CGRect {
    /// Shortest distance from `point` to this rectangle; 0 when `point` is inside.
    func distance(to point: CGPoint) -> CGFloat {
        let dx = max(minX - point.x, 0, point.x - maxX)
        let dy = max(minY - point.y, 0, point.y - maxY)
        return (dx == 0 && dy == 0) ? 0 : hypot(dx, dy)
    }
}
