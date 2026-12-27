import UIKit

@MainActor
public protocol TapTextViewDelegate: AnyObject {
    /// A selection session started.
    func tapTextViewDidStartSelection(_ textView: TapTextView)
    /// A selection session ended.
    func tapTextViewDidFinishSelection(_ textView: TapTextView)
    /// The text changed, whether the user typed or TapTagKit edited it
    /// (cut, delete, group, or clean-up).
    func tapTextViewDidChangeText(_ textView: TapTextView)
    /// A tag joined the selection (a tap or ``TapTextView/selectTag(_:)``).
    func tapTextView(_ textView: TapTextView, didSelect tag: String)
    /// A tag left the selection (a tap, ``TapTextView/deselectTag(_:)``,
    /// ``TapTextView/clearSelection()``, or a cut/delete that removed it).
    func tapTextView(_ textView: TapTextView, didDeselect tag: String)
}

public extension TapTextViewDelegate {
    func tapTextViewDidStartSelection(_ textView: TapTextView) {}
    func tapTextViewDidFinishSelection(_ textView: TapTextView) {}
    func tapTextViewDidChangeText(_ textView: TapTextView) {}
    func tapTextView(_ textView: TapTextView, didSelect tag: String) {}
    func tapTextView(_ textView: TapTextView, didDeselect tag: String) {}
}

/// A `UITextView` whose hashtags become tappable: enter selection mode, tap a
/// tag to highlight every occurrence, then copy, cut, group, deselect, or
/// delete the whole selection from a built-in toolbar that manages itself.
public class TapTextView: UITextView {

    /// Highlight colors and accessibility strings — injectable for theming and
    /// localization. Tweak a single field, e.g. `config.accessibility.copyLabel`.
    public struct Configuration {
        /// The default tag highlight color (a magenta).
        public static let defaultHighlightColor = UIColor(red: 0.808, green: 0.027, blue: 0.333, alpha: 1)

        public var tagHighlightColor: UIColor
        /// Text color drawn over a highlighted tag.
        public var selectedTagTextColor: UIColor
        public var accessibility: Accessibility

        /// Each label is the action's VoiceOver text and the text of the Delete
        /// confirmation button. It is also the button caption, except that a
        /// couple of captions fall back to a shorter localized form where the
        /// full word would overflow the bar (French); VoiceOver still reads the
        /// label. Setting a label replaces its caption too.
        /// Defaults are localized (English + French) from the package bundle.
        public struct Accessibility {
            public var selectButtonLabel = L.select
            public var copyLabel = L.copy
            public var cutLabel = L.cut
            public var groupLabel = L.group
            public var deselectLabel = L.deselect
            public var deleteLabel = L.delete
            public var doneLabel = L.done
            public var selectionHint = L.hint
            public var deleteConfirmationTitle = L.deleteConfirm
            public var cancelLabel = L.cancel
            public var didSelectAnnouncement: (_ tag: String) -> String = { L.selected($0) }
            public var didDeselectAnnouncement: (_ tag: String) -> String = { L.deselected($0) }
            /// The word VoiceOver speaks before a tag, so `#sea` reads as
            /// "hashtag sea" rather than "number sign sea". Set it to "" to speak
            /// the bare word. The visible `#` is unaffected.
            public var spokenHashtagWord = L.hashtag
            public init() {}
        }

        public init(
            tagHighlightColor: UIColor = Configuration.defaultHighlightColor,
            selectedTagTextColor: UIColor = .white,
            accessibility: Accessibility = Accessibility()
        ) {
            self.tagHighlightColor = tagHighlightColor
            self.selectedTagTextColor = selectedTagTextColor
            self.accessibility = accessibility
        }
    }

    public var configuration = Configuration() {
        didSet {
            applyHighlighting()
            // Accessibility strings such as the spoken hashtag word can change
            // without altering the highlight, so rebuild the exposed elements too.
            invalidateTagAccessibilityElements()
        }
    }
    public weak var tagDelegate: TapTextViewDelegate?

    /// The tag words currently selected (without the `#` prefix).
    public var selectedTags: Set<String> { Set(viewModel.selectedTags) }
    /// The selected tag words in the order they were selected.
    public var selectedTagsInOrder: [String] { viewModel.selectedTags }
    /// Whether a tag-selection session is currently active.
    public var isSelecting: Bool { tapGestureRecognizer.isEnabled }
    /// The caller's text with the selection highlight removed, safe to read and
    /// persist at any time. While a session is active `attributedText` carries
    /// the highlight overlay, so read this instead to recover the clean text
    /// without ending the session.
    public var cleanAttributedText: NSAttributedString { cleanText }

    // MARK: - Init

    public override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        installTapRecognizer()
        observeTextChanges()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        installTapRecognizer()
        observeTextChanges()
    }

    let viewModel = TagSelectionViewModel()
    /// Haptics and VoiceOver announcements, injectable for testing and to let
    /// callers customize (e.g. silence haptics). Defaults to the live services.
    public var services: TapTextViewServices = LiveTapTextViewServices()
    private var tapGestureRecognizer = UITapGestureRecognizer()
    private var activateButton: UIBarButtonItem?
    /// Pasteboard used by copy/cut. Injectable so tests avoid the shared global.
    var pasteboard: UIPasteboard = .general

    /// The captioned bar shown while a session is active. The action-bar
    /// extension (`TapTextView+ActionBar.swift`) owns it, so it is `internal`
    /// rather than `private`.
    var activeBar: TagActionBar?
    /// The text insets before the bar pushed the content up; restored on dismiss.
    var insetsBeforeBar: (content: UIEdgeInsets, indicator: UIEdgeInsets)?

    private func installTapRecognizer() {
        tapGestureRecognizer = UITapGestureRecognizer(target: self, action: #selector(tapResponse(recognizer:)))
        tapGestureRecognizer.isEnabled = false
        addGestureRecognizer(tapGestureRecognizer)
    }

    /// Reports the user's own edits to the delegate. A programmatic write to
    /// `attributedText` doesn't post this notification, so it fires for typing
    /// only; TapTagKit's own edits report through `notifyTextChanged()`.
    private func observeTextChanges() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleUserTextChange),
            name: UITextView.textDidChangeNotification, object: self)
    }

    @objc private func handleUserTextChange() {
        notifyTextChanged()
    }

    // MARK: - Session

    /// A bar button that starts a selection session — drop it in a nav bar, or
    /// just call `beginSelection()` from any control you like.
    public func makeTapTextViewButton() -> UIBarButtonItem {
        if let activateButton { return activateButton }
        let button = UIBarButtonItem(
            image: UIImage(systemName: "hand.point.up.left"),
            style: .plain, target: self, action: #selector(beginSelection))
        button.accessibilityLabel = configuration.accessibility.selectButtonLabel
        activateButton = button
        return button
    }

    /// Starts a session: suspends editing and shows the action bar. Starting a
    /// session never edits the text; call ``cleanUpHashtags()`` first if you want
    /// duplicate hashtags removed.
    @objc public func beginSelection() {
        guard !isSelecting else { return }
        resignFirstResponder()
        setEditingSuspended(true)
        services.prepareHaptics()
        accessibilityHint = configuration.accessibility.selectionHint
        presentActionBar()
        invalidateTagAccessibilityElements()
        postAccessibilityModeChange()
        tagDelegate?.tapTextViewDidStartSelection(self)
    }

    /// Ends the session immediately: clears the selection, hides the bar, and
    /// restores editing.
    @objc public func endSelection() {
        guard isSelecting else { return }
        clearSelection()
        viewModel.resetGrouping()
        setEditingSuspended(false)
        accessibilityHint = nil
        dismissActionBar()
        postAccessibilityModeChange()
        tagDelegate?.tapTextViewDidFinishSelection(self)
    }

    /// Tells VoiceOver the element structure changed (single text element ↔
    /// per-tag buttons) so it re-reads and re-focuses.
    private func postAccessibilityModeChange() {
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    /// Removes duplicate and invalid hashtags from the text, keeping the first of
    /// each duplicate (compared case-insensitively). Call it whenever you want to
    /// tidy the tags, for example before starting a selection session.
    public func cleanUpHashtags() {
        let cleaned = viewModel.cleanedText(cleanText)
        guard cleaned.string != (text ?? "") else { return }
        render(cleaned, preservingScroll: false)
        notifyTextChanged()
    }

    /// Returns `text` with duplicate and invalid hashtags removed, using the same
    /// rules as ``cleanUpHashtags()``. Handy in SwiftUI, where you can tidy a
    /// bound string on demand: `text = TapTextView.cleanedHashtags(in: text)`.
    nonisolated public static func cleanedHashtags(in text: String) -> String {
        TagSelectionViewModel().cleanedText(text)
    }

    /// The editing flags as they were before a session suspended them, so ending
    /// the session restores a read-only text view to read-only instead of forcing
    /// it editable.
    private var editingStateBeforeSession: (isEditable: Bool, isSelectable: Bool)?

    private func setEditingSuspended(_ suspended: Bool) {
        tapGestureRecognizer.isEnabled = suspended
        activateButton?.isEnabled = !suspended
        if suspended {
            if editingStateBeforeSession == nil {
                editingStateBeforeSession = (isEditable, isSelectable)
            }
            isEditable = false
            isSelectable = false
        } else {
            let restored = editingStateBeforeSession ?? (isEditable: true, isSelectable: true)
            isEditable = restored.isEditable
            isSelectable = restored.isSelectable
            editingStateBeforeSession = nil
        }
    }

    // MARK: - Tapping

    @objc private func tapResponse(recognizer: UITapGestureRecognizer) {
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

    func processTappedWord(tappedWord: String?) {
        guard let tappedWord, !tappedWord.isEmpty else { return }
        let change = viewModel.toggle(tappedWord)
        notifyDelegate(of: change.word, selected: change.isSelected)
        applyHighlighting()
    }

    // MARK: - Programmatic selection

    /// Selects `tag` (with or without a leading `#`) and highlights it.
    public func selectTag(_ tag: String) {
        guard let word = viewModel.select(tag) else { return }
        notifyDelegate(of: word, selected: true)
        applyHighlighting()
    }

    /// Removes `tag` from the selection.
    public func deselectTag(_ tag: String) {
        guard let word = viewModel.deselect(tag) else { return }
        notifyDelegate(of: word, selected: false)
        applyHighlighting()
    }

    /// Clears the whole selection (without changing the text), telling the
    /// delegate each tag was deselected.
    @objc public func clearSelection() {
        let cleared = viewModel.selectedTags
        viewModel.clear()
        for tag in cleared { tagDelegate?.tapTextView(self, didDeselect: tag) }
        applyHighlighting()
    }

    private func notifyTextChanged() {
        tagDelegate?.tapTextViewDidChangeText(self)
    }

    private func notifyDelegate(of tag: String, selected: Bool) {
        if selected {
            tagDelegate?.tapTextView(self, didSelect: tag)
        } else {
            tagDelegate?.tapTextView(self, didDeselect: tag)
        }
        announceSelectionChange(of: tag, selected: selected)
    }

    /// Posts a VoiceOver announcement so selection changes aren't silent.
    private func announceSelectionChange(of tag: String, selected: Bool) {
        let a11y = configuration.accessibility
        let spoken = spokenHashtagName(tag)
        let message = selected ? a11y.didSelectAnnouncement(spoken)
                               : a11y.didDeselectAnnouncement(spoken)
        services.announce(message)
    }

    // MARK: - Accessibility

    // While selecting, expose each hashtag as its own VoiceOver button instead
    // of the text view reading as one element.
    public override var isAccessibilityElement: Bool {
        get { isSelecting ? false : super.isAccessibilityElement }
        set { super.isAccessibilityElement = newValue }
    }

    /// Held here so UIKit's multi-call read of `accessibilityElements` does not
    /// free the elements mid-enumeration, which left only the last one reachable.
    var cachedTagElements: [TagAccessibilityElement]?

    public override var accessibilityElements: [Any]? {
        get {
            guard isSelecting else { return super.accessibilityElements }
            if let cachedTagElements { return cachedTagElements }
            let built = buildTagAccessibilityElements()
            cachedTagElements = built
            return built
        }
        set { super.accessibilityElements = newValue }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        refreshTagAccessibilityElementFrames()
    }

    // MARK: - Highlighting

    /// Marks each range we tint, storing that range's original colors, so the
    /// overlay is fully reversible. The clean text is therefore always
    /// recoverable from the live text (``cleanText``) — no separate snapshot of
    /// the caller's text is kept, so typing or restyling can never drift out of
    /// sync with it.
    private static let highlightKey = NSAttributedString.Key("TapTagKit.highlight")

    /// The caller's text as it stands now, with our highlight overlay removed and
    /// the original colors restored. Derived from the live text view every time.
    private var cleanText: NSAttributedString {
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
    private func applyHighlighting(preservingScroll: Bool = true) {
        render(cleanText, preservingScroll: preservingScroll)
    }

    /// Tints the selected tags in `clean` and writes the result. Reassigning
    /// `attributedText` resets scroll and caret, so we skip the write when
    /// nothing changed and otherwise restore the scroll offset and caret — a tap
    /// shouldn't jump a scrolled text view to the top or move the insertion point.
    /// Callers that just rewrote the text (group/delete/clean-up) pass the new
    /// clean text and `preservingScroll: false`.
    private func render(_ clean: NSAttributedString, preservingScroll: Bool) {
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
        invalidateTagAccessibilityElements()
        refreshAccessibilityIfNeeded()
    }

    /// Stops text typed right after a highlighted tag from inheriting its colors.
    private func clearTypingOverlay() {
        typingAttributes.removeValue(forKey: Self.highlightKey)
        typingAttributes.removeValue(forKey: .backgroundColor)
        if let foreground = typingAttributes[.foregroundColor] as? UIColor,
           foreground.isEqual(configuration.selectedTagTextColor) {
            typingAttributes.removeValue(forKey: .foregroundColor)
        }
    }

    // MARK: - Tag actions

    /// Copies the selected tags (space-separated, each prefixed with `#`).
    /// A no-op when nothing is selected, so it never clears the pasteboard.
    @objc public func copySelectedTags() {
        guard !viewModel.isEmpty else { return }
        pasteboard.string = viewModel.hashtagList
    }

    /// Copies the selected tags, then removes them from the text.
    /// A no-op when nothing is selected.
    @objc public func cutSelectedTags() {
        guard !viewModel.isEmpty else { return }
        copySelectedTags()
        deleteSelectedTags()
    }

    /// Moves every selected tag to the top of the text, in selection order.
    /// The tags stay selected (and highlighted) at their new position.
    @objc public func groupSelectedTags() {
        guard !viewModel.isEmpty else { return }
        let clean = cleanText
        let grouped = viewModel.groupingSelectedTagsAtTop(of: clean)
        render(grouped, preservingScroll: false)
        if grouped.string != clean.string { notifyTextChanged() }
        scrollRangeToVisible(NSRange(location: 0, length: 0))
    }

    /// Removes every selected tag from the text, reporting each as deselected.
    /// A no-op when nothing is selected.
    @objc public func deleteSelectedTags() {
        guard !viewModel.isEmpty else { return }
        let clean = cleanText
        let cleared = viewModel.selectedTags
        let remaining = viewModel.removingSelectedTags(from: clean)
        let textChanged = remaining.string != clean.string
        viewModel.clear()
        render(remaining, preservingScroll: false)
        for tag in cleared { tagDelegate?.tapTextView(self, didDeselect: tag) }
        if textChanged { notifyTextChanged() }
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
