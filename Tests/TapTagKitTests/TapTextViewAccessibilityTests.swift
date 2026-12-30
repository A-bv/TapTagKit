import SwiftUI
import UIKit
import XCTest
@testable import TapTagKit

/// VoiceOver behavior during a selection session: each hashtag is exposed as its
/// own element, the elements stay stable across reads, and selection is reflected
/// across every case of a tag.
@MainActor
final class TapTextViewAccessibilityTests: XCTestCase {

    func testAccessibilityElements_stayStableAndAliveAcrossReads() {
        let textView = TapTextView()
        textView.text = "#swift and #ios and #swiftui"
        textView.beginSelection()

        let first = (textView.accessibilityElements ?? []).compactMap { $0 as? TagAccessibilityElement }
        let second = (textView.accessibilityElements ?? []).compactMap { $0 as? TagAccessibilityElement }

        XCTAssertEqual(first.map(\.accessibilityLabel), ["hashtag swift", "hashtag ios", "hashtag swiftui"])
        XCTAssertEqual(first.count, second.count)
        // Reading twice must return the same retained objects, not freshly built
        // ones. UIKit enumerates accessibilityElements across several calls, so if
        // each read rebuilds them they are deallocated mid-enumeration and
        // VoiceOver can only reach the last one.
        for (earlier, later) in zip(first, second) {
            XCTAssertTrue(earlier === later, "accessibility elements must be stable across reads")
        }
    }

    /// The content language, when set, reaches both the hashtag buttons and the surrounding
    /// text as their `accessibilityLanguage`, so VoiceOver speaks them in that voice rather
    /// than the device's accent. It defaults to nil, leaving the device voice unchanged.
    func testAccessibilityLanguage_isCarriedByTheTagAndTextElements() {
        XCTAssertNil(TapTextView.Configuration().accessibility.language,
                     "the content language defaults to the device voice")

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 240))
        let textView = TapTextView(frame: window.bounds)
        var config = textView.configuration
        config.accessibility.language = "en"
        textView.configuration = config
        textView.text = "weather #swift and #code"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.beginSelection()
        window.layoutIfNeeded()

        let elements = textView.accessibilityElements ?? []
        let tags = elements.compactMap { $0 as? TagAccessibilityElement }
        let runs = elements.compactMap { $0 as? TextRunAccessibilityElement }
        XCTAssertFalse(tags.isEmpty, "a selection exposes the hashtags")
        XCTAssertFalse(runs.isEmpty, "a selection exposes the surrounding text")
        XCTAssertTrue(tags.allSatisfy { $0.accessibilityLanguage == "en" },
                      "every hashtag reads in the content language")
        XCTAssertTrue(runs.allSatisfy { $0.accessibilityLanguage == "en" },
                      "the surrounding text reads in the content language")
    }

    func testAccessibility_exposesEachHashtagAsAnActivatableButtonWhileSelecting() {
        let textView = TapTextView()
        textView.text = "#swift and #ios"

        // Not selecting: the text view is a single element, no children.
        XCTAssertNil(textView.accessibilityElements)

        textView.beginSelection()
        let tags = (textView.accessibilityElements ?? []).compactMap { $0 as? TagAccessibilityElement }

        XCTAssertEqual(tags.map(\.accessibilityLabel), ["hashtag swift", "hashtag ios"])
        XCTAssertTrue(tags.allSatisfy { $0.accessibilityTraits.contains(.button) })

        // Activating the first tag element toggles that tag, like a tap.
        _ = tags.first?.accessibilityActivate()
        XCTAssertEqual(textView.selectedTags, ["swift"])
        // Its trait now reflects selection.
        let refreshed = (textView.accessibilityElements ?? []).compactMap { $0 as? TagAccessibilityElement }
        XCTAssertTrue(refreshed.first?.accessibilityTraits.contains(.selected) == true)
    }

    func testAccessibility_marksEveryCaseVariantOfASelectedTag() {
        let textView = TapTextView()
        textView.text = "#Sun #sun"
        textView.beginSelection()
        textView.selectTag("sun")

        let tags = (textView.accessibilityElements ?? []).compactMap { $0 as? TagAccessibilityElement }
        XCTAssertEqual(tags.map(\.accessibilityLabel), ["hashtag Sun", "hashtag sun"])
        XCTAssertTrue(
            tags.allSatisfy { $0.accessibilityTraits.contains(.selected) },
            "every case variant of a selected tag must read as selected to VoiceOver")
    }

    func testAccessibilityFrame_coversEveryLineOfAWrappedTag() throws {
        // A long tag in a narrow view wraps; its VoiceOver frame must cover both
        // lines, not only the first (which firstRect alone would give).
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 120, height: 300))
        let textView = TapTextView(frame: window.bounds)
        textView.font = .systemFont(ofSize: 20)
        textView.textContainerInset = .zero
        textView.text = "#aloooooooooooongtag"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.layoutIfNeeded()
        textView.beginSelection()

        guard let start = textView.position(from: textView.beginningOfDocument, offset: 0),
              let end = textView.position(from: start, offset: (textView.text! as NSString).length),
              let range = textView.textRange(from: start, to: end) else {
            return XCTFail("could not resolve the tag range")
        }
        let rects = textView.selectionRects(for: range).map(\.rect).filter { !$0.isNull && !$0.isEmpty }
        XCTAssertGreaterThanOrEqual(rects.count, 2, "a long tag in a narrow view must wrap onto two lines")

        let element = (textView.accessibilityElements ?? []).compactMap { $0 as? TagAccessibilityElement }.first
        let frame = element?.accessibilityFrameInContainerSpace ?? .null
        let secondLine = rects.max(by: { $0.midY < $1.midY })!
        XCTAssertTrue(frame.contains(CGPoint(x: secondLine.midX, y: secondLine.midY)),
                      "a wrapped tag's VoiceOver frame must reach its second line")
    }

    func testVoiceOverLabel_speaksTheHashtagWordNotTheSymbol() {
        // "#sea" as a label makes VoiceOver say "number sign sea"; the spoken
        // label uses a word instead, and the caller can change or clear it.
        let textView = TapTextView()
        textView.text = "#sea"
        textView.beginSelection()
        func firstTagLabel() -> String? {
            (textView.accessibilityElements ?? [])
                .compactMap { $0 as? TagAccessibilityElement }.first?.accessibilityLabel
        }
        XCTAssertEqual(firstTagLabel(), "hashtag sea")

        var config = TapTextView.Configuration()
        config.accessibility.spokenHashtagWord = "dièse"
        textView.configuration = config
        XCTAssertEqual(firstTagLabel(), "dièse sea")

        config.accessibility.spokenHashtagWord = ""
        textView.configuration = config
        XCTAssertEqual(firstTagLabel(), "sea", "an empty spoken word reads the bare tag")
    }

    func testAccessibility_interleavesTheSurroundingTextWithTheTagsWhileSelecting() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 240))
        let textView = TapTextView(frame: window.bounds)
        textView.font = .systemFont(ofSize: 18)
        textView.textContainerInset = .zero
        textView.text = "weather #sun and #rain"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.layoutIfNeeded()
        textView.beginSelection()

        let elements = textView.accessibilityElements ?? []
        let textRuns = elements.compactMap { $0 as? TextRunAccessibilityElement }
        XCTAssertFalse(textRuns.isEmpty, "the surrounding words must be exposed as their own elements")

        // The surrounding words read as their own static-text elements, in reading
        // order, interleaved with the tag buttons, so VoiceOver conveys the whole
        // sentence and still exposes each tag.
        let labels = elements.compactMap { ($0 as? UIAccessibilityElement)?.accessibilityLabel }
        XCTAssertEqual(labels, ["weather", "hashtag sun", "and", "hashtag rain"])
        XCTAssertTrue(textRuns.allSatisfy { $0.accessibilityTraits.contains(.staticText) })

        // Ending the session returns the view to reading as a single element.
        textView.endSelection()
        XCTAssertNil(textView.accessibilityElements)
    }

    /// A text run and a tag never overlap, so a touch over a tag can only land on
    /// the tag. Verified with a forced wrap, where a naive whole-text element would
    /// cover the tags. This proves the element geometry, not what VoiceOver speaks;
    /// the spoken result stays on the list for a real VoiceOver listen.
    func testAccessibility_noTextRunFrameOverlapsATag_soATagTouchIsUnambiguous() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 260))
        let textView = TapTextView(frame: window.bounds)
        textView.font = .systemFont(ofSize: 18)
        textView.textContainerInset = .zero
        textView.text = "a long weather report today #sun and #rain tonight"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.layoutIfNeeded()
        textView.beginSelection()

        let elements = textView.accessibilityElements ?? []
        let tagFrames = elements
            .compactMap { ($0 as? TagAccessibilityElement)?.accessibilityFrameInContainerSpace }
        let runFrames = elements
            .compactMap { ($0 as? TextRunAccessibilityElement)?.accessibilityFrameInContainerSpace }
        XCTAssertFalse(runFrames.isEmpty, "the surrounding text must expose runs")
        XCTAssertFalse(tagFrames.isEmpty, "the tags must be exposed")

        for tagFrame in tagFrames {
            let tagCenter = CGPoint(x: tagFrame.midX, y: tagFrame.midY)
            for runFrame in runFrames {
                XCTAssertFalse(runFrame.contains(tagCenter),
                    "a tag's center must not fall inside a text run, so touching the tag selects it")
            }
        }
    }

    /// A width change re-wraps the text onto different lines. The runs built for the
    /// old width must be rebuilt, not refreshed in place, or a run spanning the new
    /// lines would cover the tags. Shrinks the view mid-selection and checks that no
    /// rebuilt run covers a tag.
    func testAccessibility_rebuildsTextRunsOnAWidthChange_soNoneCoversATag() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 420, height: 320))
        let textView = TapTextView(frame: window.bounds)
        textView.font = .systemFont(ofSize: 18)
        textView.textContainerInset = .zero
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.text = "a long weather report today #sun and #rain tonight"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.layoutIfNeeded()
        textView.beginSelection()

        // Build and capture the runs at the wide width.
        let wideRunFrames = (textView.accessibilityElements ?? [])
            .compactMap { ($0 as? TextRunAccessibilityElement)?.accessibilityFrameInContainerSpace }
        XCTAssertFalse(wideRunFrames.isEmpty, "the surrounding text must expose runs at the wide width")

        // Shrink so the text wraps onto more lines than it did at 420pt.
        window.frame = CGRect(x: 0, y: 0, width: 200, height: 320)
        textView.frame = window.bounds
        textView.layoutIfNeeded()

        let elements = textView.accessibilityElements ?? []
        let tagFrames = elements
            .compactMap { ($0 as? TagAccessibilityElement)?.accessibilityFrameInContainerSpace }
        let runFrames = elements
            .compactMap { ($0 as? TextRunAccessibilityElement)?.accessibilityFrameInContainerSpace }
        XCTAssertFalse(runFrames.isEmpty, "the surrounding text must expose runs after the resize")
        XCTAssertFalse(tagFrames.isEmpty, "the tags must be exposed after the resize")

        // The runs must be rebuilt for the 200pt lines, not served from the 420pt
        // cache: a stale cache would hand back the identical wide frames. This is what
        // makes the no-overlap check below a real test of the rebuild and not a frame
        // set that was already correct at the wide width.
        XCTAssertNotEqual(runFrames, wideRunFrames,
            "a width change must rebuild the runs, not reuse the frames measured at the old width")

        for tagFrame in tagFrames {
            let tagCenter = CGPoint(x: tagFrame.midX, y: tagFrame.midY)
            for runFrame in runFrames {
                XCTAssertFalse(runFrame.contains(tagCenter),
                    "after a width change, a run rebuilt for the new lines must not cover a tag")
            }
        }
    }

    /// A Dynamic Type change re-wraps the text at the SAME width, so keying the
    /// rebuild on width alone would miss it and leave the runs split for the old,
    /// smaller lines. Grows the text size mid-selection and checks the runs are
    /// rebuilt for the new lines and still cover no tag.
    func testAccessibility_rebuildsTextRunsOnADynamicTypeChange_soNoneCoversATag() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 400))
        let textView = TapTextView(frame: window.bounds)
        textView.font = .preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.textContainerInset = .zero
        textView.text = "a long weather report today #sun and #rain tonight"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        // Pin a normal baseline so the test is independent of the simulator's global
        // text size, which a screenshot run may have left large.
        textView.traitOverrides.preferredContentSizeCategory = .large
        textView.layoutIfNeeded()
        textView.beginSelection()

        // Build and capture the runs at the default text size.
        let smallRunFrames = (textView.accessibilityElements ?? [])
            .compactMap { ($0 as? TextRunAccessibilityElement)?.accessibilityFrameInContainerSpace }
        XCTAssertFalse(smallRunFrames.isEmpty, "the surrounding text must expose runs at the default size")

        // A larger text size re-wraps the text without changing the width.
        textView.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        textView.layoutIfNeeded()

        let elements = textView.accessibilityElements ?? []
        let tagFrames = elements
            .compactMap { ($0 as? TagAccessibilityElement)?.accessibilityFrameInContainerSpace }
        let runFrames = elements
            .compactMap { ($0 as? TextRunAccessibilityElement)?.accessibilityFrameInContainerSpace }
        XCTAssertFalse(runFrames.isEmpty, "the surrounding text must expose runs after the size change")
        XCTAssertFalse(tagFrames.isEmpty, "the tags must be exposed after the size change")
        XCTAssertNotEqual(runFrames, smallRunFrames,
            "a Dynamic Type change must rebuild the runs for the new line wrap, not reuse the old frames")

        for tagFrame in tagFrames {
            let tagCenter = CGPoint(x: tagFrame.midX, y: tagFrame.midY)
            for runFrame in runFrames {
                XCTAssertFalse(runFrame.contains(tagCenter),
                    "after a text-size change, a run rebuilt for the new lines must not cover a tag")
            }
        }
    }

    /// Point 4's split decision, tested directly on rectangles so it does not depend
    /// on how a given OS lays out bidirectional text. Characters that butt together
    /// (or overlap) are one run; a wide gap — where a tag sits between two runs on one
    /// visual line — starts a new run, in either writing direction.
    func testIsAdjacent_splitsOnlyAcrossAVisualGap() {
        let textView = TapTextView()
        let base = CGRect(x: 0, y: 0, width: 10, height: 20)
        let butting = CGRect(x: 10, y: 0, width: 10, height: 20)
        let overlapping = CGRect(x: 5, y: 0, width: 10, height: 20)
        let farAway = CGRect(x: 60, y: 0, width: 10, height: 20)

        XCTAssertTrue(textView.isAdjacent(butting, to: base), "characters that butt edge to edge are one run")
        XCTAssertTrue(textView.isAdjacent(base, to: butting), "adjacency holds in either order")
        XCTAssertTrue(textView.isAdjacent(overlapping, to: base), "overlapping rectangles are one run")
        XCTAssertFalse(textView.isAdjacent(farAway, to: base), "a wide gap (a tag in between) splits the run")
        XCTAssertFalse(textView.isAdjacent(base, to: farAway), "the split holds in either order")
    }

    /// A gap that mixes left-to-right and right-to-left text on one visual line.
    /// Bidi lays the Hebrew out reversed, so the logical step from the Latin text
    /// into the Hebrew is a visual jump: the run must split there rather than cover
    /// the jump with one wide frame. Exercises the detached branch end to end.
    func testAccessibility_splitsAMixedDirectionRunRatherThanSpanningTheGap() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 200))
        let textView = TapTextView(frame: window.bounds)
        textView.font = .systemFont(ofSize: 18)
        textView.textContainerInset = .zero
        textView.text = "#x abcשלום #y"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.layoutIfNeeded()
        textView.beginSelection()

        let runs = (textView.accessibilityElements ?? []).compactMap { $0 as? TextRunAccessibilityElement }
        XCTAssertGreaterThanOrEqual(runs.count, 2,
            "a mixed-direction run must split at the visual gap, not span it with one frame")
        // The split frames cover their own characters only: none holds another's center.
        for outer in runs {
            for inner in runs where inner !== outer {
                let center = CGPoint(x: inner.accessibilityFrameInContainerSpace.midX,
                                     y: inner.accessibilityFrameInContainerSpace.midY)
                XCTAssertFalse(outer.accessibilityFrameInContainerSpace.contains(center),
                    "split runs cover only their own characters, so their frames do not overlap")
            }
        }
    }

    /// A selection toggle changes only the highlight, not the text or its layout, so
    /// the measured text runs must be handed back as the same objects — not rebuilt
    /// and re-measured character by character (point 5).
    func testAccessibility_reusesTheMeasuredTextRunsAcrossASelectionToggle() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 200))
        let textView = TapTextView(frame: window.bounds)
        textView.font = .systemFont(ofSize: 18)
        textView.textContainerInset = .zero
        textView.text = "weather #sun and #rain"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.layoutIfNeeded()
        textView.beginSelection()

        let before = (textView.accessibilityElements ?? []).compactMap { $0 as? TextRunAccessibilityElement }
        XCTAssertFalse(before.isEmpty, "the surrounding words must be exposed as runs")

        textView.selectTag("sun")

        let after = (textView.accessibilityElements ?? []).compactMap { $0 as? TextRunAccessibilityElement }
        XCTAssertEqual(before.count, after.count, "a selection toggle must not change the runs")
        for (earlier, later) in zip(before, after) {
            XCTAssertTrue(earlier === later,
                "a selection toggle must reuse the measured runs, not re-measure every character")
        }
    }

    /// With a resting summary set, VoiceOver reads one short line for the whole field
    /// instead of every hashtag. It is off by default, leaving the text read as before.
    func testRestingSummary_readsOneLineAtRest_andIsOffByDefault() {
        XCTAssertNil(TapTextView.Configuration().accessibility.restingSummary,
                     "the resting summary is off by default")

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 240))
        let textView = TapTextView(frame: window.bounds)
        textView.text = "weather #sun and #rain today"
        window.addSubview(textView)
        window.makeKeyAndVisible()

        let withoutSummary = textView.accessibilityValue
        XCTAssertNotEqual(withoutSummary, "2 hashtags",
                          "without a summary the field doesn't read one")

        var config = textView.configuration
        config.accessibility.restingSummary = { "\($0) hashtags" }
        textView.configuration = config

        XCTAssertEqual(textView.accessibilityValue, "2 hashtags",
                       "at rest the field reads the summary, not every hashtag")
    }

    /// Starting to edit must not read the whole list, so the value is empty at first. It must
    /// then come back, or VoiceOver can't read the line under the finger. The field stays
    /// editable text before, during and after.
    func testRestingSummary_isQuietOnlyAsEditingStarts_andTheTextStaysEditable() {
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 300))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let textView = TapTextView(frame: host.view.bounds)
        textView.text = "weather #sun and #rain"
        var config = textView.configuration
        config.accessibility.restingSummary = { "\($0) hashtags" }
        textView.configuration = config
        host.view.addSubview(textView)

        XCTAssertEqual(textView.accessibilityValue, "2 hashtags", "at rest: the summary")
        XCTAssertTrue(textView.isEditable, "it is an editable text field before editing")
        let traits = textView.accessibilityTraits

        XCTAssertTrue(textView.becomeFirstResponder(), "the field must accept editing")
        XCTAssertTrue(textView.isEditable, "it is still an editable text field while edited")
        XCTAssertGreaterThan(textView.editingStart, 0, "the start of editing is noted")
        // Set the start by hand on both sides of the limit: a slow machine can take longer than it.
        let now = ProcessInfo.processInfo.systemUptime
        textView.editingStart = now + 60
        XCTAssertEqual(textView.accessibilityValue, "", "starting to edit doesn't read the whole list")
        textView.editingStart = now - TapTextView.quietEditingStart
        XCTAssertNotEqual(textView.accessibilityValue, "", "the text comes back, to be read by line")
        XCTAssertNotEqual(textView.accessibilityValue, "2 hashtags", "the summary is only for rest")
        textView.selectedRange = NSRange(location: 0, length: 0)
        textView.insertText("a ")
        XCTAssertEqual(textView.text, "a weather #sun and #rain", "typing still edits the real text")

        XCTAssertTrue(textView.resignFirstResponder())
        XCTAssertTrue(textView.isEditable, "it stays an editable text field after editing")
        XCTAssertEqual(textView.accessibilityTraits, traits, "the traits are left alone")
        XCTAssertEqual(textView.accessibilityValue, "2 hashtags", "after editing the summary returns")
    }

    /// VoiceOver's Escape backs out in turn: it closes the keyboard first, then ends a
    /// selection, then asks the delegate to dismiss the screen and reports what it returns.
    func testAccessibilityPerformEscape_closesKeyboardThenSelectionThenAsksTheDelegate() {
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 300))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let textView = TapTextView(frame: host.view.bounds)
        textView.text = "weather #sun and #rain"
        host.view.addSubview(textView)

        // 1. Keyboard up: escape closes it and stops there.
        XCTAssertTrue(textView.becomeFirstResponder())
        XCTAssertTrue(textView.accessibilityPerformEscape(), "escape handles the open keyboard")
        XCTAssertFalse(textView.isFirstResponder, "escape closed the keyboard")

        // 2. Selecting: escape ends the selection and stops there.
        textView.beginSelection()
        XCTAssertTrue(textView.isSelecting)
        XCTAssertTrue(textView.accessibilityPerformEscape(), "escape handles a selection")
        XCTAssertFalse(textView.isSelecting, "escape ended the selection")

        // 3. At rest: escape asks the delegate, and reports whether it dismissed the screen.
        let closer = EscapeCloser()
        textView.tagDelegate = closer
        XCTAssertTrue(textView.accessibilityPerformEscape(), "at rest escape asks the delegate to close")
        XCTAssertTrue(closer.asked, "the delegate was asked to dismiss the screen")

        closer.handled = false
        XCTAssertFalse(textView.accessibilityPerformEscape(),
                       "a delegate that doesn't close lets escape fall through")
    }
}

/// Records and answers the escape hook, for the escape-chaining test.
@MainActor
private final class EscapeCloser: TapTextViewDelegate {
    var asked = false
    var handled = true
    func tapTextViewPerformEscape(_ textView: TapTextView) -> Bool {
        asked = true
        return handled
    }
}
