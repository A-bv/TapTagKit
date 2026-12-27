import SwiftUI
import UIKit
import XCTest
@testable import TapTagKit

@MainActor
final class TapTextViewTests: XCTestCase {

    func testActionBar_hasSixCaptionedItems() {
        let textView = TapTextView()
        let a11y = textView.configuration.accessibility
        let items = textView.makeActionBar().items

        // copy, cut, group, deselect, delete, done — each captioned/labeled.
        // Compared against the (localized) config labels, not English literals.
        XCTAssertEqual(items.count, 6)
        XCTAssertTrue(items.allSatisfy { !$0.title.isEmpty })
        XCTAssertTrue(items.contains { $0.title == a11y.doneLabel && $0.confirmationTitle == nil })
        XCTAssertTrue(items.contains {
            $0.title == a11y.deleteLabel && $0.confirmationTitle == a11y.deleteConfirmationTitle
        })
    }

    func testInjectedServices_receiveHapticsAndAnnouncements() {
        let services = SpyServices()
        let textView = TapTextView()
        textView.services = services
        textView.text = "#swift #ios"

        textView.beginSelection()
        XCTAssertEqual(services.prepareCount, 1)

        textView.selectTag("swift")
        XCTAssertEqual(services.announcements.count, 1)
        XCTAssertEqual(services.announcements.first?.contains("swift"), true)
    }

    func testBeginSelection_doesNotMutateText() {
        let textView = TapTextView()
        textView.text = "#swift #swift #ios #IOS #! #swiftui"

        textView.beginSelection()

        // Starting a session must not edit the text; clean-up is explicit now.
        XCTAssertEqual(textView.text, "#swift #swift #ios #IOS #! #swiftui")
    }

    func testActionBar_hostsItsControllerInTheVCTreeDuringSession() {
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = host
        window.makeKeyAndVisible()

        let textView = TapTextView()
        host.view.addSubview(textView)

        textView.beginSelection()
        // The bar's SwiftUI hosting controller must be a child VC so its alert
        // (Delete confirmation) can present.
        XCTAssertFalse(host.children.isEmpty)

        textView.endSelection()
        XCTAssertTrue(host.children.isEmpty)
    }

    func testActionBar_isHostedOnTheOwningViewControllerNotTheWindow() {
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = host
        window.makeKeyAndVisible()

        let textView = TapTextView()
        host.view.addSubview(textView)

        textView.beginSelection()

        // The bar must sit in the owning VC's view so it tracks that container
        // (e.g. a sheet or split-view column), not pin to the window.
        XCTAssertTrue(host.view.subviews.contains { $0 is TagActionBar })
        XCTAssertFalse(window.subviews.contains { $0 is TagActionBar })
    }

    func testLeavingTheWindow_tearsDownTheActionBar() {
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = host
        window.makeKeyAndVisible()

        let textView = TapTextView()
        host.view.addSubview(textView)
        textView.beginSelection()
        XCTAssertTrue(host.view.subviews.contains { $0 is TagActionBar })

        // Discarding the text view must remove the bar it added, so a torn-down
        // text view never leaves its toolbar (or hosting controller) behind.
        textView.removeFromSuperview()

        XCTAssertFalse(host.view.subviews.contains { $0 is TagActionBar })
        XCTAssertTrue(host.children.isEmpty)
    }

    func testActionBar_insetsTextWhileShownAndRestoresAfter() {
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = host
        window.makeKeyAndVisible()

        let textView = TapTextView()
        host.view.addSubview(textView)
        let before = textView.contentInset.bottom

        textView.beginSelection()
        XCTAssertGreaterThan(textView.contentInset.bottom, before)

        textView.endSelection()
        XCTAssertEqual(textView.contentInset.bottom, before, accuracy: 0.5)
    }

    func testDoneAction_endsSelectionWithoutConfirmation() {
        let textView = TapTextView()
        textView.beginSelection()
        let done = textView.makeActionBar().items.first {
            $0.title == textView.configuration.accessibility.doneLabel
        }

        done?.handler()

        XCTAssertFalse(textView.isSelecting)
    }

    func testTapTextViewButton_usesTheConfiguredAccessibilityLabel() {
        let textView = TapTextView()
        var config = TapTextView.Configuration()
        config.accessibility.selectButtonLabel = "Choisir les hashtags"
        textView.configuration = config

        let button = textView.makeTapTextViewButton()

        XCTAssertEqual(button.accessibilityLabel, "Choisir les hashtags")
    }

    func testActionBar_usesConfiguredLabels() {
        let textView = TapTextView()
        var config = TapTextView.Configuration()
        config.accessibility.copyLabel = "Copier"
        textView.configuration = config

        let titles = textView.makeActionBar().items.map(\.title)
        XCTAssertTrue(titles.contains("Copier"))
    }

    func testActionBar_shortensDefaultCaptionButKeepsFullVoiceOverLabel() {
        let textView = TapTextView()
        let a11y = textView.configuration.accessibility
        let items = textView.makeActionBar().items
        let deselect = items.first { $0.title == a11y.deselectLabel }
        let delete = items.first { $0.confirmationTitle != nil }

        // The VoiceOver label (title) keeps the full word; the visible caption
        // uses the shorter localized form so the bar fits at the default size.
        XCTAssertEqual(deselect?.title, L.deselect)
        XCTAssertEqual(deselect?.caption, L.deselectShort)
        XCTAssertEqual(delete?.title, L.delete)
        XCTAssertEqual(delete?.caption, L.deleteShort)
    }

    func testActionBar_customLabelAlsoReplacesCaption() {
        let textView = TapTextView()
        var config = TapTextView.Configuration()
        config.accessibility.deleteLabel = "Effacer tout"
        textView.configuration = config

        let delete = textView.makeActionBar().items.first { $0.confirmationTitle != nil }
        XCTAssertEqual(delete?.title, "Effacer tout")
        XCTAssertEqual(delete?.caption, "Effacer tout")
    }

    func testTap_hitsTheGlyphs_notTheNearestCaret() {
        // A laid-out text view in a key window, so glyph rects resolve.
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 400))
        let textView = TapTextView(frame: window.bounds)
        textView.font = .systemFont(ofSize: 24)
        textView.text = "#swift"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.layoutIfNeeded()
        textView.beginSelection()

        // Rect of the "#swift" token in the view's coordinate space.
        guard let start = textView.position(from: textView.beginningOfDocument, offset: 0),
              let end = textView.position(from: start, offset: 6),
              let range = textView.textRange(from: start, to: end) else {
            return XCTFail("could not resolve the tag range")
        }
        let rect = textView.firstRect(for: range)
        XCTAssertFalse(rect.isNull || rect.isEmpty, "need a laid-out glyph rect, got \(rect)")

        // Centre of the tag selects it.
        XCTAssertEqual(textView.hashtagWord(atPoint: CGPoint(x: rect.midX, y: rect.midY)), "swift")

        // Right half of the last letter: just inside the token's right edge. The
        // old closest-position lookup snapped past the tag here and missed it.
        XCTAssertEqual(textView.hashtagWord(atPoint: CGPoint(x: rect.maxX - 1, y: rect.midY)), "swift",
                       "a tap on the right half of the last letter must select the tag")

        // Just past the tag (within the touch margin) still lands on it.
        XCTAssertEqual(textView.hashtagWord(atPoint: CGPoint(x: rect.maxX + 6, y: rect.midY)), "swift",
                       "a tap a few points past a short tag must still select it")

        // Empty space well below the text must not snap back onto the tag.
        XCTAssertNil(textView.hashtagWord(atPoint: CGPoint(x: rect.midX, y: rect.maxY + 150)),
                     "a tap in the empty area below the text must select nothing")
        // Far to the side, beyond the margin, selects nothing either.
        XCTAssertNil(textView.hashtagWord(atPoint: CGPoint(x: rect.maxX + 80, y: rect.midY)),
                     "a tap well beside the text must select nothing")
    }

    func testTap_onAWrappedTag_worksOnEveryLine() throws {
        // A long tag in a narrow view wraps onto a second line.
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
        try XCTSkipUnless(rects.count >= 2, "tag did not wrap in this environment")

        // firstRect would cover only the first line; every line must be tappable.
        for rect in rects {
            XCTAssertEqual(textView.hashtagWord(atPoint: CGPoint(x: rect.midX, y: rect.midY)),
                           "aloooooooooooongtag", "each line of a wrapped tag must be tappable")
        }
    }

    func testTap_betweenTwoTags_picksTheCloserOne() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 200))
        let textView = TapTextView(frame: window.bounds)
        textView.font = .systemFont(ofSize: 20)
        textView.text = "#aa #bb"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.layoutIfNeeded()
        textView.beginSelection()

        func rect(location: Int, length: Int) -> CGRect {
            let start = textView.position(from: textView.beginningOfDocument, offset: location)!
            let end = textView.position(from: start, offset: length)!
            return textView.firstRect(for: textView.textRange(from: start, to: end)!)
        }
        let a = rect(location: 0, length: 3)   // #aa
        let b = rect(location: 4, length: 3)   // #bb
        let y = a.midY

        // A point in the gap, nearer #aa, picks it; nearer #bb picks that.
        XCTAssertEqual(textView.hashtagWord(atPoint: CGPoint(x: a.maxX + (b.minX - a.maxX) * 0.25, y: y)), "aa")
        XCTAssertEqual(textView.hashtagWord(atPoint: CGPoint(x: a.maxX + (b.minX - a.maxX) * 0.75, y: y)), "bb")
    }

    func testCleanedHashtags_staticHelperRemovesDuplicatesAndInvalid() {
        // The string helper SwiftUI callers use to tidy a bound value on demand.
        XCTAssertEqual(TapTextView.cleanedHashtags(in: "#sun #Sun #sea #! end"), "#sun #sea end")
    }

    func testCleanUpHashtags_removesDuplicates() {
        let textView = TapTextView()
        textView.text = "#sun #sun #sea"

        textView.cleanUpHashtags()

        XCTAssertEqual(textView.text, "#sun #sea")
    }

    func testProgrammaticSelection_selectsDeselectsAndClears() {
        let textView = TapTextView()
        textView.text = "#sun and #sea"

        textView.selectTag("#sun")          // leading # is tolerated
        textView.selectTag("sea")
        XCTAssertEqual(textView.selectedTagsInOrder, ["sun", "sea"])

        textView.selectTag("sun")           // duplicate is a no-op
        XCTAssertEqual(textView.selectedTagsInOrder, ["sun", "sea"])

        textView.deselectTag("sun")
        XCTAssertEqual(textView.selectedTagsInOrder, ["sea"])

        textView.clearSelection()
        XCTAssertTrue(textView.selectedTagsInOrder.isEmpty)
    }

    func testCopySelectedTags_writesHashPrefixedListToPasteboard() {
        let pasteboard = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: pasteboard.name) }
        let textView = TapTextView()
        textView.pasteboard = pasteboard
        textView.text = "#sun and #sea"
        textView.selectTag("sun")
        textView.selectTag("sea")

        textView.copySelectedTags()

        XCTAssertEqual(pasteboard.string, "#sun #sea")
    }

    func testCopyAndCut_withEmptySelectionAreNoOps() {
        let pasteboard = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: pasteboard.name) }
        pasteboard.string = "keep me"
        let textView = TapTextView()
        textView.pasteboard = pasteboard
        textView.text = "#sun and #sea"   // nothing selected

        textView.copySelectedTags()
        XCTAssertEqual(pasteboard.string, "keep me", "Copy with no selection must not clear the pasteboard")

        textView.cutSelectedTags()
        XCTAssertEqual(pasteboard.string, "keep me", "Cut with no selection must not clear the pasteboard")
        XCTAssertEqual(textView.text, "#sun and #sea", "Cut with no selection must not change the text")
    }

    func testHighlight_usesConfiguredSelectedTextColor() {
        let textView = TapTextView()
        var config = TapTextView.Configuration()
        config.selectedTagTextColor = .systemYellow
        textView.configuration = config
        textView.text = "#sun"

        textView.selectTag("sun")

        var found = false
        textView.attributedText.enumerateAttribute(
            .foregroundColor, in: NSRange(location: 0, length: textView.attributedText.length)) { value, _, _ in
            if let color = value as? UIColor, color == .systemYellow { found = true }
        }
        XCTAssertTrue(found)
    }

    func testTappingAWord_togglesItsSelection() {
        let textView = TapTextView()
        textView.text = "#sun and #sea"

        textView.processTappedWord(tappedWord: "sun")
        XCTAssertEqual(textView.selectedTags, ["sun"])

        textView.processTappedWord(tappedWord: "sun")
        XCTAssertTrue(textView.selectedTags.isEmpty)
    }

    func testDelete_removesSelectedTagsFromTheText() {
        let textView = TapTextView()
        textView.text = "#sun and #sea"
        textView.processTappedWord(tappedWord: "sun")

        textView.deleteSelectedTags()

        XCTAssertFalse(textView.text.contains("#sun"))
        XCTAssertTrue(textView.text.contains("#sea"))
    }

    func testTagsWithRegexMetacharacters_doNotBreakSelection() {
        let textView = TapTextView()
        textView.text = "#c++ and #sea"

        textView.processTappedWord(tappedWord: "c++")

        XCTAssertEqual(textView.selectedTags, ["c++"])
    }

    func testHighlight_marksEveryOccurrenceIncludingPunctuationTags() {
        let textView = TapTextView()
        textView.text = "#c++ and #c++ but not #c++plus"

        textView.processTappedWord(tappedWord: "c++")

        // Both standalone "#c++" are highlighted; "#c++plus" is not.
        let highlighted = highlightRanges(in: textView.attributedText,
                                          color: textView.configuration.tagHighlightColor)
        XCTAssertEqual(highlighted.count, 2)
    }

    func testHighlight_preservesCallerSuppliedAttributes() {
        let textView = TapTextView()
        let styled = NSMutableAttributedString(string: "#sun shines")
        styled.addAttribute(.link, value: "https://example.com",
                            range: NSRange(location: 5, length: 6)) // "shines"
        textView.attributedText = styled

        textView.processTappedWord(tappedWord: "sun")

        var foundLink = false
        textView.attributedText.enumerateAttribute(
            .link, in: NSRange(location: 0, length: textView.attributedText.length)) { value, _, _ in
            if value != nil { foundLink = true }
        }
        XCTAssertTrue(foundLink, "Highlighting must not discard existing attributes")
    }

    func testHighlight_restoresPerCharacterColorsOnDeselect() {
        let textView = TapTextView()
        let styled = NSMutableAttributedString(string: "#swift here")
        styled.addAttribute(.foregroundColor, value: UIColor.gray,
                            range: NSRange(location: 0, length: 1))   // the "#"
        styled.addAttribute(.foregroundColor, value: UIColor.blue,
                            range: NSRange(location: 1, length: 5))   // "swift"
        textView.attributedText = styled

        textView.selectTag("swift")
        textView.deselectTag("swift")

        let colorAtHash = textView.attributedText.attribute(
            .foregroundColor, at: 0, effectiveRange: nil) as? UIColor
        let colorAtWord = textView.attributedText.attribute(
            .foregroundColor, at: 1, effectiveRange: nil) as? UIColor
        XCTAssertEqual(colorAtHash, .gray)
        XCTAssertEqual(colorAtWord, .blue,
                       "a tag's per-character colors must survive select then deselect")
    }

    func testCleanAttributedText_returnsCleanTextDuringAnActiveSession() {
        let textView = TapTextView()
        let styled = NSMutableAttributedString(string: "#swift here")
        styled.addAttribute(.foregroundColor, value: UIColor.blue,
                            range: NSRange(location: 0, length: 6))   // "#swift"
        textView.attributedText = styled

        textView.beginSelection()
        textView.selectTag("swift")   // session active, the tag is tinted

        // The displayed text carries the highlight overlay during the session...
        XCTAssertNotNil(
            textView.attributedText.attribute(.backgroundColor, at: 0, effectiveRange: nil),
            "the live text should be tinted while a session is active")

        // ...but cleanAttributedText hands back the caller's original text.
        let clean = textView.cleanAttributedText
        XCTAssertNil(clean.attribute(.backgroundColor, at: 0, effectiveRange: nil),
                     "cleanAttributedText must drop the highlight background")
        XCTAssertNil(
            clean.attribute(NSAttributedString.Key("TapTagKit.highlight"), at: 0,
                            effectiveRange: nil),
            "cleanAttributedText must not leak the private highlight marker")
        let color = clean.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
        XCTAssertEqual(color, .blue,
                       "cleanAttributedText restores the caller's original colors")
    }

    func testSelectingATagFromCode_keepsTheCaretInPlace() {
        let textView = TapTextView()
        textView.text = "Try #swift and #swiftui"
        textView.beginSelection()
        // Put the caret after "Try " (offset 4), as if the user were editing there.
        textView.selectedRange = NSRange(location: 4, length: 0)

        textView.selectTag("swift")   // highlights the tag, which rewrites attributedText

        XCTAssertEqual(textView.selectedRange, NSRange(location: 4, length: 0),
                       "selecting a tag from code must not move the caret")
    }

    func testHashtagWord_capturesTheWholeTokenIncludingPunctuation() {
        let textView = TapTextView()
        textView.text = "#c++ and #sea"

        // Index 1 sits inside "#c++"; the whole token is returned, not just "c".
        XCTAssertEqual(textView.hashtagWord(at: 1), "c++")
        // Index 10 sits inside "#sea".
        XCTAssertEqual(textView.hashtagWord(at: 10), "sea")
        // Index 6 sits inside the plain word "and" — not a hashtag.
        XCTAssertNil(textView.hashtagWord(at: 6))
    }

    func testGroup_repeatedGroupingKeepsTagsSeparated() {
        let textView = TapTextView()
        textView.text = "a #x b #y c"

        textView.processTappedWord(tappedWord: "x")
        textView.groupSelectedTags()                 // "#x\n\na b #y c"
        textView.processTappedWord(tappedWord: "x")  // deselect, leaving #x at the top
        textView.processTappedWord(tappedWord: "y")
        textView.groupSelectedTags()                 // #y must land above #x, not fuse

        XCTAssertTrue(textView.text.hasPrefix("#y #x"),
                      "Repeated grouping must not fuse tags, got: \(textView.text ?? "")")
        XCTAssertFalse(textView.text.contains("#y#x"))
    }

    func testGroup_movesSelectedTagsToTopInTapOrder() {
        let textView = TapTextView()
        textView.text = "alpha #one mid #two end #three"

        textView.processTappedWord(tappedWord: "two")
        textView.processTappedWord(tappedWord: "one")
        textView.groupSelectedTags()

        XCTAssertTrue(textView.text.hasPrefix("#two #one"),
                      "Grouped tags should appear at the top in tap order, got: \(textView.text ?? "")")
        XCTAssertEqual(textView.selectedTags, ["one", "two"])
    }

    func testGroup_doesNotConjureASelectedTagThatIsNotInTheText() {
        let textView = TapTextView()
        textView.text = "hello"

        textView.selectTag("ghost")   // selected but absent from the text
        textView.groupSelectedTags()

        // A tag that isn't in the text must not be inserted at the top.
        XCTAssertEqual(textView.text, "hello")
    }

    func testDelete_doesNotLeaveDoubleSpaces() {
        let textView = TapTextView()
        textView.text = "#sun and #sea today"
        textView.processTappedWord(tappedWord: "sun")

        textView.deleteSelectedTags()

        XCTAssertFalse(textView.text.contains("  "), "Deleting a tag should not leave a double space")
        XCTAssertTrue(textView.text.contains("#sea"))
    }

    func testDelete_preservesCallerSuppliedAttributesOnRemainingText() {
        let textView = TapTextView()
        let styled = NSMutableAttributedString(string: "#sun shines")
        styled.addAttribute(.link, value: "https://example.com",
                            range: NSRange(location: 5, length: 6)) // "shines"
        textView.attributedText = styled
        textView.processTappedWord(tappedWord: "sun")

        textView.deleteSelectedTags()

        XCTAssertEqual(textView.text, "shines")
        var foundLink = false
        textView.attributedText.enumerateAttribute(
            .link, in: NSRange(location: 0, length: textView.attributedText.length)) { value, _, _ in
            if value != nil { foundLink = true }
        }
        XCTAssertTrue(foundLink, "Deleting a tag must keep the surviving text's attributes")
    }
}
