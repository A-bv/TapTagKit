import SwiftUI
import XCTest
@testable import TapTagKit

/// Tests that the live text view stays the single source of truth: typing,
/// restyling, and the library's own edits never drift out of sync with the
/// highlight overlay, and the delegate reports what actually happened.
@MainActor
final class TapTextViewTextSyncTests: XCTestCase {

    // MARK: - Single source of truth for the text

    func testTyping_isNotRevertedWhenConfigurationReapplies() {
        let textView = TapTextView()
        textView.text = "start"
        // Simulate a keystroke: the keyboard mutates the text storage directly,
        // without going through our `text` setter — exactly the state after the
        // user types.
        textView.textStorage.replaceCharacters(in: NSRange(location: 5, length: 0), with: " typed")
        XCTAssertEqual(textView.text, "start typed")

        // SwiftUI's updateUIView re-assigns `configuration` on every change, which
        // re-runs highlighting. It must not write stale text over what was typed.
        let config = textView.configuration
        textView.configuration = config

        XCTAssertEqual(textView.text, "start typed")
    }

    func testCleanUpHashtags_operatesOnTypedTextNotAStaleSnapshot() {
        let textView = TapTextView()
        textView.text = "#a #a"
        textView.textStorage.replaceCharacters(in: NSRange(location: 5, length: 0), with: " #b #b")
        XCTAssertEqual(textView.text, "#a #a #b #b")

        textView.cleanUpHashtags()

        // Clean-up must dedupe the live text, not discard the typed tags.
        XCTAssertEqual(textView.text, "#a #b")
    }

    func testOutOfSessionDeselect_afterAnEditBetween_stillRemovesTheHighlight() {
        let textView = TapTextView()
        textView.text = "#sun and #sea"
        textView.selectTag("sun")
        // Edit the live text while the tag is highlighted, as typing would.
        textView.textStorage.replaceCharacters(
            in: NSRange(location: textView.textStorage.length, length: 0), with: " more")

        textView.deselectTag("sun")

        // The overlay is reversible, so deselecting still strips it even though the
        // text changed since it was applied — no highlight baked permanently in.
        XCTAssertTrue(
            highlightRanges(in: textView.attributedText, color: textView.configuration.tagHighlightColor).isEmpty,
            "a deselect after an intervening edit must still remove the highlight")
        XCTAssertEqual(textView.text, "#sun and #sea more")
    }

    func testDelete_afterTypingOutOfSession_keepsTheTypedText() {
        let textView = TapTextView()
        textView.text = "#sun and #sea"
        textView.selectTag("sun")
        textView.textStorage.replaceCharacters(
            in: NSRange(location: textView.textStorage.length, length: 0), with: " typed")

        textView.deleteSelectedTags()

        // Delete reads the live text, so typing since selection isn't lost.
        XCTAssertEqual(textView.text, "and #sea typed")
    }

    // MARK: - Session lifecycle

    func testReturningToWindow_restoresTheActionBarMidSession() {
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = host
        window.makeKeyAndVisible()

        let textView = TapTextView()
        host.view.addSubview(textView)
        textView.beginSelection()

        textView.removeFromSuperview()
        XCTAssertFalse(host.view.subviews.contains { $0 is TagActionBar })

        host.view.addSubview(textView)

        // The session is still active, so the bar must come back — otherwise the
        // user is stranded non-editable with no Done button.
        XCTAssertTrue(textView.isSelecting)
        XCTAssertTrue(host.view.subviews.contains { $0 is TagActionBar })
    }

    func testEndSelection_calledTwiceFinishesOnce() {
        let delegate = SpyDelegate()
        let textView = TapTextView()
        textView.tagDelegate = delegate
        textView.beginSelection()

        textView.endSelection()
        textView.endSelection()   // second call is a no-op

        XCTAssertEqual(delegate.finishCount, 1)
    }

    func testEndSelection_restoresThePriorReadOnlyState() {
        let textView = TapTextView()
        textView.isEditable = false     // a read-only text view
        textView.text = "#sun"

        textView.beginSelection()
        XCTAssertFalse(textView.isEditable)   // suspended during the session

        textView.endSelection()
        XCTAssertFalse(textView.isEditable, "Ending a session must restore the prior read-only state")
    }

    // MARK: - Delegate

    func testSwiftUIAdapter_propagatesTextAndSelectionChanges() {
        var text = "#swift"
        var isSelecting = false
        let view = TapTagView(
            text: Binding(get: { text }, set: { text = $0 }),
            isSelecting: Binding(get: { isSelecting }, set: { isSelecting = $0 })
        )
        let coordinator = view.makeCoordinator()
        let textView = TapTextView()

        textView.text = "#swift #ios"
        coordinator.tapTextViewDidChangeText(textView)
        coordinator.tapTextViewDidStartSelection(textView)

        XCTAssertEqual(text, "#swift #ios")
        XCTAssertTrue(isSelecting)

        coordinator.tapTextViewDidFinishSelection(textView)
        XCTAssertFalse(isSelecting)
    }

    func testSwiftUIAdapter_reportsTheSelectionThroughOnSelectionChange() {
        var selection: [String] = []
        let view = TapTagView(
            text: .constant("#sun and #sea"),
            isSelecting: .constant(true),
            onSelectionChange: { selection = $0 }
        )
        let coordinator = view.makeCoordinator()
        let textView = TapTextView()
        textView.tagDelegate = coordinator
        textView.text = "#sun and #sea"

        textView.selectTag("sun")
        textView.selectTag("sea")
        XCTAssertEqual(selection, ["sun", "sea"], "the closure reports the selection in order")

        textView.deselectTag("sun")
        XCTAssertEqual(selection, ["sea"], "the closure reports the selection after a deselect")
    }

    func testDelegate_reportsSelectionTextAndLifecycleChanges() {
        let delegate = SpyDelegate()
        let textView = TapTextView()
        textView.tagDelegate = delegate
        textView.text = "#sun and #sea"

        textView.beginSelection()
        textView.selectTag("sun")
        textView.deselectTag("sun")
        textView.selectTag("sea")
        textView.deleteSelectedTags()
        textView.endSelection()

        XCTAssertEqual(delegate.startCount, 1)
        XCTAssertEqual(delegate.finishCount, 1)
        XCTAssertEqual(delegate.selected, ["sun", "sea"])
        XCTAssertTrue(delegate.deselected.contains("sun"))
        XCTAssertGreaterThan(delegate.changeCount, 0)   // delete changed the text
    }

    func testClearSelection_notifiesDelegateForEachDeselectedTag() {
        let delegate = SpyDelegate()
        let textView = TapTextView()
        textView.tagDelegate = delegate
        textView.text = "#sun and #sea"
        textView.selectTag("sun")
        textView.selectTag("sea")

        textView.clearSelection()

        XCTAssertEqual(Set(delegate.deselected), ["sun", "sea"])
    }

    func testDelete_reportsEachRemovedTagAsDeselected() {
        let delegate = SpyDelegate()
        let textView = TapTextView()
        textView.tagDelegate = delegate
        textView.text = "#sun and #sea"
        textView.selectTag("sun")
        textView.selectTag("sea")

        textView.deleteSelectedTags()

        // Delete empties the selection, so each tag is reported as deselected,
        // matching the per-tag callback clear and Done already send.
        XCTAssertEqual(Set(delegate.deselected), ["sun", "sea"])
        XCTAssertGreaterThan(delegate.changeCount, 0)
    }

    func testUserTextChangeNotification_firesTheChangeDelegate() {
        let delegate = SpyDelegate()
        let textView = TapTextView()
        textView.tagDelegate = delegate

        // A user edit posts this notification; a programmatic write does not. The
        // view forwards it as a text-change callback, so the name is honest.
        NotificationCenter.default.post(name: UITextView.textDidChangeNotification, object: textView)

        XCTAssertEqual(delegate.changeCount, 1)
    }

    func testDelete_withNoMatchingTagInText_reportsNoTextChange() {
        let delegate = SpyDelegate()
        let textView = TapTextView()
        textView.tagDelegate = delegate
        textView.text = "hello"

        // A tag can be selected without being present in the text. Deleting it
        // removes nothing, so no text change must be reported to the delegate.
        textView.selectTag("ghost")
        textView.deleteSelectedTags()

        XCTAssertEqual(textView.text, "hello")
        XCTAssertEqual(delegate.changeCount, 0)
    }

    // MARK: - Highlight lifecycle (outside a session)

    func testOutOfSessionDeselect_removesTheHighlight() {
        let textView = TapTextView()
        textView.text = "#sun and #sea"

        textView.selectTag("sun")
        XCTAssertEqual(
            highlightRanges(in: textView.attributedText, color: textView.configuration.tagHighlightColor).count, 1,
            "selecting a tag outside a session should highlight it")

        textView.deselectTag("sun")
        XCTAssertTrue(
            highlightRanges(in: textView.attributedText, color: textView.configuration.tagHighlightColor).isEmpty,
            "deselecting must remove the highlight, not leave it baked into the text")
    }

    func testOutOfSessionClear_removesEveryHighlight() {
        let textView = TapTextView()
        textView.text = "#sun and #sea"
        textView.selectTag("sun")
        textView.selectTag("sea")
        XCTAssertEqual(
            highlightRanges(in: textView.attributedText, color: textView.configuration.tagHighlightColor).count, 2)

        textView.clearSelection()
        XCTAssertTrue(
            highlightRanges(in: textView.attributedText, color: textView.configuration.tagHighlightColor).isEmpty,
            "clearing must remove every highlight")
    }

    func testBeginThenEndSelection_afterOutOfSessionSelect_leavesNoHighlight() {
        let textView = TapTextView()
        textView.text = "#sun and #sea"
        textView.selectTag("sun")            // highlighted outside a session

        textView.beginSelection()            // must not bake the highlight into a base
        textView.endSelection()              // clears the selection

        XCTAssertTrue(
            highlightRanges(in: textView.attributedText, color: textView.configuration.tagHighlightColor).isEmpty,
            "begin then end must not leave a stale highlight")
    }

    func testSelectingATag_leavesNoHighlightInTheTypingAttributes() {
        let textView = TapTextView()
        textView.text = "#swift here"
        // Put the caret right after the tag, where text typed next would inherit
        // the tag's colors unless the typing attributes are cleaned last.
        textView.selectedRange = NSRange(location: 6, length: 0)

        textView.selectTag("swift")

        let background = textView.typingAttributes[.backgroundColor] as? UIColor
        XCTAssertNotEqual(background, textView.configuration.tagHighlightColor,
                          "text typed after a selected tag must not inherit the highlight color")
    }

    func testSelectingATag_keepsTheAppsTextColorForTypingAfterTheTag() {
        let textView = TapTextView()
        // An app whose text is white, say on a dark background. The selected-tag text
        // color is also white by default, so clearing the typing overlay must not
        // conflate the two and drop the color, which would make text typed next fall
        // back to black.
        let appTextColor = UIColor.white
        textView.attributedText = NSAttributedString(
            string: "#swift here", attributes: [.foregroundColor: appTextColor])
        // Put the caret right after the tag, where typed text inherits its colors.
        textView.selectedRange = NSRange(location: 6, length: 0)

        textView.selectTag("swift")

        let foreground = textView.typingAttributes[.foregroundColor] as? UIColor
        XCTAssertEqual(
            foreground, appTextColor,
            "text typed after a selected tag must keep the app's text color, not fall back to black")
    }

    // MARK: - SwiftUI host (through updateUIView)

    func testSwiftUIHost_rendersBoundTextThroughUpdateUIView() {
        var text = "#swift and #ios"
        let host = UIHostingController(rootView: TapTagView(
            text: Binding(get: { text }, set: { text = $0 }),
            isSelecting: .constant(false)))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))

        let textView = firstSubview(ofType: TapTextView.self, in: host.view)
        XCTAssertNotNil(textView, "TapTagView should build a TapTextView")
        XCTAssertEqual(textView?.text, "#swift and #ios",
                       "the bound text must reach the UIKit view through updateUIView")
    }

    /// Runs the main loop until `condition` is true, for up to 10 seconds.
    private func runMainLoop(until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(10)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }

    func testEndingASessionThroughTheBinding_reportsTheClearedSelectionOnce() {
        var reports: [[String]] = []
        let host = UIHostingController(rootView: TapTagView(
            text: .constant("#sun and #sea"),
            isSelecting: .constant(true),
            onSelectionChange: { reports.append($0) }))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        let textView = firstSubview(ofType: TapTextView.self, in: host.view)!
        // The session can start after the view is on screen, later on a busy
        // machine.
        runMainLoop { textView.isSelecting }
        XCTAssertTrue(textView.isSelecting, "the binding must start the session")
        textView.selectTag("sun")
        textView.selectTag("sea")
        XCTAssertEqual(textView.selectedTagsInOrder.count, 2, "both tags must be selected")
        reports.removeAll()   // the per-selection reports aren't what's under test

        // Flip the binding to false, as a SwiftUI state change would, by
        // re-rendering the host. This ends the session from inside updateUIView.
        host.rootView = TapTagView(
            text: .constant("#sun and #sea"),
            isSelecting: .constant(false),
            onSelectionChange: { reports.append($0) })
        host.view.layoutIfNeeded()
        // Wait for the asynchronous report, then a little longer to catch a
        // second one.
        runMainLoop { !reports.isEmpty }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))

        XCTAssertFalse(textView.isSelecting, "the binding change must end the session")
        XCTAssertEqual(reports, [[]],
                       "ending the session reports the cleared selection once, after the view update")
    }

    func testExternalTextChangeDuringSelection_keepsTheSelectedTagHighlighted() {
        var text = "#sun and #sea"
        func makeView() -> TapTagView {
            TapTagView(text: Binding(get: { text }, set: { text = $0 }), isSelecting: .constant(true))
        }
        let host = UIHostingController(rootView: makeView())
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        let textView = firstSubview(ofType: TapTextView.self, in: host.view)!
        runMainLoop { textView.isSelecting }
        XCTAssertTrue(textView.isSelecting, "the binding must start the session")

        textView.selectTag("sun")
        let color = textView.configuration.tagHighlightColor
        XCTAssertEqual(highlightRanges(in: textView.attributedText, color: color).count, 1,
                       "the selected tag starts highlighted")

        // An app replaces the bound text mid-selection; the tag is still present.
        text = "#sun and #sea today"
        host.rootView = makeView()
        host.view.layoutIfNeeded()
        runMainLoop { textView.text == "#sun and #sea today" }

        XCTAssertEqual(textView.text, "#sun and #sea today")
        XCTAssertEqual(highlightRanges(in: textView.attributedText, color: color).count, 1,
                       "the selected tag must stay highlighted after an external text change")
    }

    // MARK: - One hashtag definition

    func testCleanedHashtags_ignoresHashesInsideWordsAndURLs() {
        // A '#' not at a whitespace boundary (URL fragment, mid-word) is not a tag,
        // so the real hashtag is never dropped as that fragment's "duplicate".
        XCTAssertEqual(
            TapTextView.cleanedHashtags(in: "https://x.com/#top #top end"),
            "https://x.com/#top #top end")
    }

    func testHashtagWord_ignoresAHashInsideAWord() {
        let textView = TapTextView()
        textView.text = "a#sun and #sea"

        // The '#' in "a#sun" is mid-word, so a tap there lands on no tag.
        XCTAssertNil(textView.hashtagWord(at: 2))
        XCTAssertEqual(textView.hashtagWord(at: 11), "sea")
    }
}
