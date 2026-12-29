import UIKit

/// VoiceOver support: exposing each hashtag as its own element while selecting,
/// reading the surrounding text alongside them, keeping their frames current, and
/// speaking a word in place of the `#` symbol. The UIKit overrides that drive this
/// live on ``TapTextView`` itself.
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

    /// The elements VoiceOver reads while selecting, in reading order: each run of
    /// non-tag text as its own static-text element, interleaved with one button per
    /// hashtag. Each element's frame covers only its own characters on one line, so
    /// no element overlaps a tag and a touch over a tag always lands on the tag.
    func buildSelectionAccessibilityElements() -> [Any] {
        let tags = buildTagAccessibilityElements()
        cachedTagElements = tags
        guard let content = text, !content.isEmpty else {
            cachedTextRuns = []
            cachedTextRunsText = nil
            return tags
        }
        // Measure the non-tag runs only when the text or the width changed; a
        // selection toggle leaves both alone, so the cached runs are reused and no
        // character is measured again — only the tags are rebuilt, to show the new
        // selection. Their frames still refresh in place on a scroll.
        let width = bounds.width
        if cachedTextRuns.isEmpty || cachedTextRunsText != content || cachedTextRunsWidth != width {
            cachedTextRuns = buildTextRuns(in: content)
            cachedTextRunsText = content
            cachedTextRunsWidth = width
        }
        return interleave(runs: cachedTextRuns, with: tags)
    }

    /// Merges the non-tag runs and the tag buttons into one reading-order list. Both
    /// are in document order, and each run lies wholly between two tags, so a single
    /// pass places every run before the tag that follows it.
    private func interleave(runs: [TextRunAccessibilityElement], with tags: [TagAccessibilityElement]) -> [Any] {
        var elements: [Any] = []
        var runIndex = 0
        for tag in tags {
            while runIndex < runs.count, runs[runIndex].range.location < tag.range.location {
                elements.append(runs[runIndex])
                runIndex += 1
            }
            elements.append(tag)
        }
        while runIndex < runs.count {
            elements.append(runs[runIndex])
            runIndex += 1
        }
        return elements
    }

    /// Builds the non-tag runs for the whole text, in document order, by splitting
    /// each gap between tags into per-line, same-direction runs.
    private func buildTextRuns(in content: String) -> [TextRunAccessibilityElement] {
        let length = (content as NSString).length
        var runs: [TextRunAccessibilityElement] = []
        var cursor = 0
        for tag in cachedTagElements ?? [] {
            let gap = NSRange(location: cursor, length: max(0, tag.range.location - cursor))
            runs.append(contentsOf: textRunElements(in: gap))
            cursor = max(cursor, NSMaxRange(tag.range))
        }
        runs.append(contentsOf: textRunElements(in: NSRange(location: cursor, length: max(0, length - cursor))))
        return runs
    }

    /// Drops every cache so the next read rebuilds the elements, including measuring
    /// the text runs again. Used when the text, width, or configuration changed.
    func invalidateTagAccessibilityElements() {
        cachedTagElements = nil
        cachedTextRuns = []
        cachedTextRunsText = nil
        cachedTextRunsWidth = -1
        cachedSelectionElements = nil
    }

    /// Drops only the tag and interleaved caches, keeping the measured text runs, so
    /// a selection change rebuilds the tags without measuring the text again.
    func invalidateHighlightAccessibilityElements() {
        cachedTagElements = nil
        cachedSelectionElements = nil
    }

    /// Keeps the exposed elements right as the view lays out. A width change or a
    /// Dynamic Type change both re-wrap the text, so the per-line runs built for the
    /// old layout would span the new lines and cover the tags: rebuild them. A scroll
    /// leaves the lines alone, so only their frames need to move.
    func updateAccessibilityElementsForLayout() {
        guard isSelecting else { return }
        let category = traitCollection.preferredContentSizeCategory
        let firstLayout = lastAccessibilityLayoutWidth < 0
        if bounds.width != lastAccessibilityLayoutWidth || category != lastAccessibilityCategory {
            lastAccessibilityLayoutWidth = bounds.width
            lastAccessibilityCategory = category
            invalidateTagAccessibilityElements()
            // The session's first layout already follows beginSelection's
            // .screenChanged, so it needs no second notification of its own.
            if !firstLayout, UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .layoutChanged, argument: nil)
            }
        } else if UIAccessibility.isVoiceOverRunning {
            refreshTagAccessibilityElementFrames()
        }
    }

    /// Clears the layout tracking so the next session's first layout is treated as a
    /// first layout: it builds the elements once at the then-current width and text
    /// size, with no redundant rebuild or extra VoiceOver notification.
    func resetAccessibilityLayoutTracking() {
        lastAccessibilityLayoutWidth = -1
        lastAccessibilityCategory = .unspecified
    }

    /// Refreshes the cached elements' frames in place after a scroll.
    func refreshTagAccessibilityElementFrames() {
        guard isSelecting, UIAccessibility.isVoiceOverRunning else { return }
        for element in cachedTagElements ?? [] {
            element.accessibilityFrameInContainerSpace = accessibilityFrame(for: element.range)
        }
        for run in cachedTextRuns {
            run.accessibilityFrameInContainerSpace = accessibilityFrame(for: run.range)
        }
    }

    /// Nudges VoiceOver to re-read the tag elements after a selection change.
    func refreshAccessibilityIfNeeded() {
        guard isSelecting, UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    /// Splits a range of non-tag text into one static-text element per line, so
    /// each element's frame is a single line's rectangle that never overlaps a tag
    /// on another line. A run that is only whitespace is dropped: there is nothing
    /// to read, and leaving it out keeps the reading order clean.
    private func textRunElements(in range: NSRange) -> [TextRunAccessibilityElement] {
        guard range.length > 0, let content = text else { return [] }
        let string = content as NSString
        guard NSMaxRange(range) <= string.length else { return [] }

        var runs: [TextRunAccessibilityElement] = []
        var runStart = range.location
        var runFrame = CGRect.null
        var lineY: CGFloat?
        var previousRect: CGRect?

        func flush(end: Int) {
            guard end > runStart, !runFrame.isNull, !runFrame.isEmpty else { return }
            let runRange = NSRange(location: runStart, length: end - runStart)
            let label = string.substring(with: runRange)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { return }
            runs.append(TextRunAccessibilityElement(
                container: self, range: runRange, label: label, frame: runFrame))
        }

        for index in range.location..<NSMaxRange(range) {
            guard let rect = rectForCharacter(at: index) else { continue }
            let onNewLine = lineY.map { abs(rect.minY - $0) > 1 } ?? false
            // On the same line, a character that doesn't butt against the run so far
            // sits across a visual gap — a tag between two bidirectional runs — so
            // start a new element rather than let one frame span the tag.
            var detached = false
            if !onNewLine, let previousRect { detached = !isAdjacent(rect, to: previousRect) }
            if onNewLine || detached {
                flush(end: index)
                runStart = index
                runFrame = rect
            } else {
                runFrame = runFrame.isNull ? rect : runFrame.union(rect)
            }
            lineY = rect.minY
            previousRect = rect
        }
        flush(end: NSMaxRange(range))
        return runs
    }

    /// Whether two character rectangles on one line touch, in either writing
    /// direction. Characters within a word butt edge to edge; a wide gap between
    /// them means a tag is laid out in between. Internal so point 4's split decision
    /// is unit-tested directly, without depending on bidirectional text layout.
    func isAdjacent(_ rect: CGRect, to previous: CGRect) -> Bool {
        let tolerance: CGFloat = 4
        return rect.intersects(previous)
            || abs(rect.minX - previous.maxX) <= tolerance
            || abs(previous.minX - rect.maxX) <= tolerance
    }

    /// The rectangle of the single character at `index`, or nil when the text
    /// input can't place it (an empty or offscreen position).
    private func rectForCharacter(at index: Int) -> CGRect? {
        guard let start = position(from: beginningOfDocument, offset: index),
              let end = position(from: start, offset: 1),
              let charRange = textRange(from: start, to: end) else { return nil }
        let rect = firstRect(for: charRange)
        return (rect.isNull || rect.isInfinite || rect.isEmpty) ? nil : rect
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

/// A static-text accessibility element for a run of non-tag text, carrying the
/// character range it covers so its frame can refresh on scroll.
final class TextRunAccessibilityElement: UIAccessibilityElement {
    let range: NSRange

    init(container: Any, range: NSRange, label: String, frame: CGRect) {
        self.range = range
        super.init(accessibilityContainer: container)
        accessibilityLabel = label
        accessibilityTraits = .staticText
        accessibilityFrameInContainerSpace = frame
    }
}
