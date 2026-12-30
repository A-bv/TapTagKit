import UIKit

/// VoiceOver support outside a selection session, used when the app sets
/// ``TapTextView/Configuration/Accessibility/restingSummary``: the text is one block at
/// rest, and a normal text field, read line by line, once it is edited.
extension TapTextView {
    /// How long the value stays empty once editing starts: long enough for VoiceOver to
    /// announce the field, short enough to be over before the finger looks for a line.
    static let quietEditingStart: TimeInterval = 1

    /// Whether the text stands as a single block: a summary is set, and the text is
    /// neither edited nor in selection.
    var isResting: Bool {
        configuration.accessibility.restingSummary != nil && !isSelecting && !isFirstResponder
    }

    /// The summary at rest, and nothing just as editing starts, when VoiceOver would read
    /// the whole list. The real text then comes back, because VoiceOver needs it to read
    /// the line under the finger. The traits and the text itself are never changed.
    public override var accessibilityValue: String? {
        get {
            guard !isSelecting, let summary = configuration.accessibility.restingSummary else {
                return super.accessibilityValue
            }
            guard isFirstResponder else {
                return summary(viewModel.hashtagTokens(in: text ?? "").count)
            }
            let elapsed = ProcessInfo.processInfo.systemUptime - editingStart
            return elapsed < Self.quietEditingStart ? "" : super.accessibilityValue
        }
        set { super.accessibilityValue = newValue }
    }

    @discardableResult
    public override func becomeFirstResponder() -> Bool {
        let wasResting = isResting
        if !isFirstResponder { editingStart = ProcessInfo.processInfo.systemUptime }
        let became = super.becomeFirstResponder()
        // The block is gone: move VoiceOver to the text field that replaces it.
        if wasResting, !isResting { postRestingChange(focusing: self) }
        return became
    }

    @discardableResult
    public override func resignFirstResponder() -> Bool {
        let wasResting = isResting
        let resigned = super.resignFirstResponder()
        // No focus target: another field may be taking over, such as the find bar.
        if !wasResting, isResting { postRestingChange(focusing: nil) }
        return resigned
    }

    private func postRestingChange(focusing element: Any?) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .layoutChanged, argument: element)
    }

    /// VoiceOver's Escape (a two-finger scrub) steps back out in turn: it closes the
    /// keyboard first, then ends a selection, then asks the delegate to dismiss the
    /// screen — so a VoiceOver user can always back out without hunting for a control.
    public override func accessibilityPerformEscape() -> Bool {
        if isFirstResponder { resignFirstResponder(); return true }
        if isSelecting { endSelection(); return true }
        if tagDelegate?.tapTextViewPerformEscape(self) == true { return true }
        return super.accessibilityPerformEscape()
    }
}

/// The text view as one block. Everything is read from the text view when VoiceOver asks,
/// so a label, count, size, or scroll change never leaves it stale.
final class RestingAccessibilityElement: UIAccessibilityElement {
    private weak var textView: TapTextView?

    init(textView: TapTextView) {
        self.textView = textView
        super.init(accessibilityContainer: textView)
    }

    override var accessibilityLabel: String? {
        get { textView?.accessibilityLabel }
        set { textView?.accessibilityLabel = newValue }
    }

    override var accessibilityValue: String? {
        get { textView?.accessibilityValue }
        set { textView?.accessibilityValue = newValue }
    }

    override var accessibilityHint: String? {
        get {
            guard let textView, textView.isEditable else { return nil }
            return textView.configuration.accessibility.editHint
        }
        set { super.accessibilityHint = newValue }
    }

    /// The visible part of the text view, wherever the text inside is scrolled.
    override var accessibilityFrame: CGRect {
        get {
            guard let textView, let superview = textView.superview else { return .zero }
            return UIAccessibility.convertToScreenCoordinates(textView.frame, in: superview)
        }
        set { super.accessibilityFrame = newValue }
    }

    override func accessibilityActivate() -> Bool {
        textView?.becomeFirstResponder() ?? false
    }
}
