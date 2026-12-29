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
            // Re-highlight only when a highlight color changed, so re-applying an
            // unchanged configuration on every SwiftUI update stays cheap.
            if configuration.tagHighlightColor != oldValue.tagHighlightColor
                || configuration.selectedTagTextColor != oldValue.selectedTagTextColor {
                applyHighlighting()
            }
            // Rebuild a visible action bar when its tint or captions change, so a
            // change made during a selection replaces the stale bar.
            if activeBar != nil, barInputsDiffer(from: oldValue) {
                refreshActionBar()
            }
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
        resetAccessibilityLayoutTracking()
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
    /// The runs of non-tag text read while selecting, kept so their frames refresh
    /// on scroll alongside the tags, and reused across selection changes.
    var cachedTextRuns: [TextRunAccessibilityElement] = []
    /// The text and width the cached runs were measured for, so a selection toggle
    /// (same text and width) reuses them instead of measuring every character again.
    var cachedTextRunsText: String?
    var cachedTextRunsWidth: CGFloat = -1
    /// The width the runs were last laid out at, so a width change rebuilds their
    /// line split while a scroll only refreshes their frames.
    var lastAccessibilityLayoutWidth: CGFloat = -1
    /// The size category the runs were laid out at, so a text-size change (same
    /// width, new wrap) rebuilds the split too.
    var lastAccessibilityCategory: UIContentSizeCategory = .unspecified
    /// What UIKit is handed: the non-tag text runs and the tag buttons interleaved
    /// in reading order.
    var cachedSelectionElements: [Any]?

    public override var accessibilityElements: [Any]? {
        get {
            guard isSelecting else { return super.accessibilityElements }
            if let cachedSelectionElements { return cachedSelectionElements }
            let built = buildSelectionAccessibilityElements()
            cachedSelectionElements = built
            return built
        }
        set { super.accessibilityElements = newValue }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        updateAccessibilityElementsForLayout()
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

    /// Stops text typed right after a highlighted tag from wearing the tag's
    /// highlight colors, while leaving the app's own colors untouched. UIKit seeds
    /// the typing attributes from the character before the caret, keeping only
    /// standard attributes and dropping our marker, so the injected background and
    /// selected text color leak in with nothing in the typing attributes to tell
    /// them from the app's own colors. We read the marker straight from that
    /// character in the live text instead: where it is a highlighted tag the colors
    /// are ours, so they are put back to the tag's originals (removed where the tag
    /// had none); where it is not, the colors are the app's own and are left alone,
    /// so newly typed text does not fall back to the default black.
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
