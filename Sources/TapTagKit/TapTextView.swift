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
    /// The space the action bar occupies at the bottom changed — the bar appeared
    /// or re-wrapped (first layout, rotation, split view, a Dynamic Type change), or
    /// was dismissed (`0`). A host that lays its own text frame out above the bar can
    /// read `height` (also ``TapTextView/actionBarHeight``) and reserve exactly that
    /// much; the package already keeps its own content clear of the bar, so a host
    /// that does nothing needs none of this.
    func tapTextView(_ textView: TapTextView, didChangeActionBarHeight height: CGFloat)
    /// VoiceOver's Escape (a two-finger scrub) reached the text view with nothing left
    /// for the package to close — no keyboard up and no selection in progress. Dismiss
    /// the screen or container that presents the text view and return `true`; return
    /// `false` (the default) to let the system handle the escape.
    func tapTextViewPerformEscape(_ textView: TapTextView) -> Bool
}

public extension TapTextViewDelegate {
    func tapTextViewDidStartSelection(_ textView: TapTextView) {}
    func tapTextViewDidFinishSelection(_ textView: TapTextView) {}
    func tapTextViewDidChangeText(_ textView: TapTextView) {}
    func tapTextView(_ textView: TapTextView, didSelect tag: String) {}
    func tapTextView(_ textView: TapTextView, didDeselect tag: String) {}
    func tapTextView(_ textView: TapTextView, didChangeActionBarHeight height: CGFloat) {}
    func tapTextViewPerformEscape(_ textView: TapTextView) -> Bool { false }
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
        /// Highlights the keep button (Cancel) in the Delete confirmation, so the two-choice alert
        /// has one emphasized button: the safe choice. On iOS 26 Cancel becomes the preferred,
        /// filled button; its color comes from the app's own alert tint (its accent color or an
        /// `UIAlertController` appearance), so make that dark enough for white text (4.5:1). Delete
        /// stays the label color, never red. `false` (the default) leaves both buttons plain, and
        /// the opt-in has no effect before iOS 26, where the tint colors the text instead.
        /// Note: because iOS 26 fills only a non-cancel button, the emphasized Cancel gives up the
        /// two-finger-scrub and Esc shortcuts that dismiss an alert; tapping either button still works.
        public var highlightsCancelInConfirmation = false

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
            /// The word on the button that opens the actions menu when the bar is too
            /// small to show every action. Defaults to the localized "Actions".
            public var actionsLabel = L.actions
            /// The VoiceOver heading that names the action bar as a section, so the
            /// Headings rotor jumps straight to it — past every selected tag — and the
            /// actions read to its right. Defaults to the localized "Actions".
            public var actionsSectionLabel = L.actions
            public var selectionHint = L.hint
            public var deleteConfirmationTitle = L.deleteConfirm
            public var cancelLabel = L.cancel
            public var didSelectAnnouncement: (_ tag: String) -> String = { L.selected($0) }
            public var didDeselectAnnouncement: (_ tag: String) -> String = { L.deselected($0) }
            /// The word VoiceOver speaks before a tag, so `#sea` reads as
            /// "hashtag sea" rather than "number sign sea". Set it to "" to speak
            /// the bare word. The visible `#` is unaffected.
            public var spokenHashtagWord = L.hashtag
            /// A BCP-47 language code (e.g. `"en"`, `"fr"`) for the tags and surrounding
            /// text VoiceOver reads, so it speaks them in that language's voice rather than
            /// the device's. Set it to the language your content is written in — otherwise
            /// English hashtags on, say, a French device are read with a French accent. `nil`
            /// (the default) leaves VoiceOver on the device's own voice, exactly as before.
            public var language: String?
            /// A short VoiceOver summary read in place of every hashtag while the text is
            /// neither edited nor in selection. Given the number of hashtags, return one
            /// line (e.g. "42 hashtags"), localized. The text is then a single block at rest:
            /// a double tap edits it, and only then can its lines be read one by one, without
            /// the whole list being read first. `nil` (the default) reads the text itself.
            public var restingSummary: ((_ hashtagCount: Int) -> String)?
            /// The VoiceOver hint after the summary, saying how to edit the text.
            public var editHint = L.editHint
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
            if configuration.accessibility.language != oldValue.accessibility.language
                || configuration.accessibility.spokenHashtagWord != oldValue.accessibility.spokenHashtagWord {
                refreshLanguage()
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
    public var cleanAttributedText: NSAttributedString {
        let clean = NSMutableAttributedString(attributedString: cleanText)
        Self.removeLanguage(from: clean)
        return clean
    }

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
    /// The vertical space the action bar occupies at the bottom — its height plus
    /// its margins — or `0` when no bar is shown. A host that lays its text frame out
    /// above the bar reserves this much; see ``TapTextViewDelegate`` for the change
    /// callback. The package already keeps its own content clear, so reading this is
    /// only for a host that positions the text itself.
    public internal(set) var actionBarHeight: CGFloat = 0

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
        NotificationCenter.default.addObserver(
            self, selector: #selector(markLanguageOfNewText),
            name: NSTextStorage.willProcessEditingNotification, object: textStorage)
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
    // of the text view reading as one element. At rest with a summary, expose one block.
    public override var isAccessibilityElement: Bool {
        get { isSelecting || isResting ? false : super.isAccessibilityElement }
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
            if isResting { return [restingElement] }
            guard isSelecting else { return super.accessibilityElements }
            if let cachedSelectionElements { return cachedSelectionElements }
            let built = buildSelectionAccessibilityElements()
            cachedSelectionElements = built
            return built
        }
        set { super.accessibilityElements = newValue }
    }

    /// The single block VoiceOver finds in place of the text at rest.
    lazy var restingElement = RestingAccessibilityElement(textView: self)
    /// When editing last started, in system uptime. Internal so tests can move it back.
    var editingStart: TimeInterval = 0

    public override func layoutSubviews() {
        super.layoutSubviews()
        updateAccessibilityElementsForLayout()
        // Re-measure the bar's overlap when a host resizes this view — e.g. it ends the
        // text above the bar — so the reserved inset drops to match and never double-gaps.
        if let bar = activeBar, bar.lastReportedHeight > 0 {
            reserveSpaceForActiveBar(height: bar.lastReportedHeight)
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
