import SwiftUI
import UIKit

/// A SwiftUI wrapper around ``TapTextView``.
///
/// Bind `isSelecting` to a SwiftUI control to start and finish hashtag-selection
/// sessions. The UIKit text view continues to own rich-text editing and the
/// self-presented action bar.
public struct TapTagView: UIViewRepresentable {
    @Binding private var text: String
    @Binding private var isSelecting: Bool

    private let configuration: TapTextView.Configuration
    private let onSelectionChange: (([String]) -> Void)?

    /// Creates the adapter.
    /// - Parameters:
    ///   - text: The edited text. The view keeps this binding in step with what
    ///     the user types and with the library's own edits.
    ///   - isSelecting: Drives the selection session: set it `true` to start one
    ///     (the toolbar appears) and `false` to finish. The view flips it back
    ///     when the user taps Done.
    ///   - configuration: Highlight colors and accessibility strings.
    ///   - onSelectionChange: Called with the selected tag words (without `#`),
    ///     in selection order, whenever the selection changes.
    public init(
        text: Binding<String>,
        isSelecting: Binding<Bool>,
        configuration: TapTextView.Configuration = .init(),
        onSelectionChange: (([String]) -> Void)? = nil
    ) {
        _text = text
        _isSelecting = isSelecting
        self.configuration = configuration
        self.onSelectionChange = onSelectionChange
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> TapTextView {
        let textView = TapTextView()
        textView.delegate = context.coordinator
        textView.tagDelegate = context.coordinator
        textView.font = .preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        return textView
    }

    public func updateUIView(_ textView: TapTextView, context: Context) {
        context.coordinator.parent = self

        if textView.text != text {
            textView.text = text
            // Assigning `text` drops the highlight, and the configuration below
            // only redraws it when a color changes, so restore it here.
            textView.reapplyHighlight()
        }
        textView.configuration = configuration

        context.coordinator.synchronizeSelection(of: textView)
    }

    public final class Coordinator: NSObject, UITextViewDelegate, TapTextViewDelegate {
        fileprivate var parent: TapTagView
        private var isSelectionStartPending = false
        private var isEndingSelectionFromBinding = false

        fileprivate init(parent: TapTagView) {
            self.parent = parent
        }

        public func textViewDidChange(_ textView: UITextView) {
            updateText(textView.text)
        }

        public func tapTextViewDidStartSelection(_ textView: TapTextView) {
            if !parent.isSelecting { parent.isSelecting = true }
            updateText(textView.text)
        }

        public func tapTextViewDidFinishSelection(_ textView: TapTextView) {
            if parent.isSelecting { parent.isSelecting = false }
            updateText(textView.text)
        }

        public func tapTextViewDidChangeText(_ textView: TapTextView) {
            updateText(textView.text)
        }

        public func tapTextView(_ textView: TapTextView, didSelect tag: String) {
            reportSelectionChange(of: textView)
        }

        public func tapTextView(_ textView: TapTextView, didDeselect tag: String) {
            reportSelectionChange(of: textView)
        }

        /// Reports the current selection to `onSelectionChange`. Suppressed while a
        /// binding-driven end is clearing the tags one by one, since that path
        /// reports once instead (see `endSelectionFromBinding`).
        private func reportSelectionChange(of textView: TapTextView) {
            guard !isEndingSelectionFromBinding else { return }
            parent.onSelectionChange?(textView.selectedTagsInOrder)
        }

        fileprivate func synchronizeSelection(of textView: TapTextView) {
            guard parent.isSelecting != textView.isSelecting else { return }

            if parent.isSelecting {
                beginSelectionWhenAttached(to: textView)
            } else {
                endSelectionFromBinding(textView)
            }
        }

        /// Ends the session because the binding flipped to `false`. This runs
        /// inside `updateUIView`, so the per-tag `didDeselect` callbacks that
        /// `endSelection` fires must not call `onSelectionChange` synchronously:
        /// the closure typically writes SwiftUI state, which is illegal during a
        /// view update. Those reports are suppressed and replaced by one
        /// asynchronous report of the now-empty selection.
        private func endSelectionFromBinding(_ textView: TapTextView) {
            let hadSelection = !textView.selectedTagsInOrder.isEmpty
            isEndingSelectionFromBinding = true
            textView.endSelection()
            isEndingSelectionFromBinding = false

            guard hadSelection, let onSelectionChange = parent.onSelectionChange else { return }
            let clearedSelection = textView.selectedTagsInOrder
            DispatchQueue.main.async { onSelectionChange(clearedSelection) }
        }

        private func beginSelectionWhenAttached(to textView: TapTextView) {
            guard textView.window == nil else {
                textView.beginSelection()
                return
            }
            guard !isSelectionStartPending else { return }

            isSelectionStartPending = true
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.isSelectionStartPending = false
                guard self.parent.isSelecting, !textView.isSelecting else { return }
                textView.beginSelection()
            }
        }

        private func updateText(_ newText: String) {
            guard parent.text != newText else { return }
            parent.text = newText
        }
    }
}
