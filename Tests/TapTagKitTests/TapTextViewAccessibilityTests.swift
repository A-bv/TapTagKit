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

        let first = textView.accessibilityElements as? [TagAccessibilityElement] ?? []
        let second = textView.accessibilityElements as? [TagAccessibilityElement] ?? []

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

    func testAccessibility_exposesEachHashtagAsAnActivatableButtonWhileSelecting() {
        let textView = TapTextView()
        textView.text = "#swift and #ios"

        // Not selecting: the text view is a single element, no children.
        XCTAssertNil(textView.accessibilityElements)

        textView.beginSelection()
        let elements = textView.accessibilityElements as? [UIAccessibilityElement] ?? []

        XCTAssertEqual(elements.map(\.accessibilityLabel), ["hashtag swift", "hashtag ios"])
        XCTAssertTrue(elements.allSatisfy { $0.accessibilityTraits.contains(.button) })

        // Activating the first element toggles that tag, like a tap.
        _ = elements.first?.accessibilityActivate()
        XCTAssertEqual(textView.selectedTags, ["swift"])
        // Its trait now reflects selection.
        let refreshed = textView.accessibilityElements as? [UIAccessibilityElement] ?? []
        XCTAssertTrue(refreshed.first?.accessibilityTraits.contains(.selected) == true)
    }

    func testAccessibility_marksEveryCaseVariantOfASelectedTag() {
        let textView = TapTextView()
        textView.text = "#Sun #sun"
        textView.beginSelection()
        textView.selectTag("sun")

        let elements = textView.accessibilityElements as? [UIAccessibilityElement] ?? []
        XCTAssertEqual(elements.map(\.accessibilityLabel), ["hashtag Sun", "hashtag sun"])
        XCTAssertTrue(
            elements.allSatisfy { $0.accessibilityTraits.contains(.selected) },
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
        try XCTSkipUnless(rects.count >= 2, "tag did not wrap in this environment")

        let element = textView.accessibilityElements?.first as? UIAccessibilityElement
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
        let defaultLabel = (textView.accessibilityElements?.first as? UIAccessibilityElement)?.accessibilityLabel
        XCTAssertEqual(defaultLabel, "hashtag sea")

        var config = TapTextView.Configuration()
        config.accessibility.spokenHashtagWord = "dièse"
        textView.configuration = config
        let customLabel = (textView.accessibilityElements?.first as? UIAccessibilityElement)?.accessibilityLabel
        XCTAssertEqual(customLabel, "dièse sea")

        config.accessibility.spokenHashtagWord = ""
        textView.configuration = config
        let bareLabel = (textView.accessibilityElements?.first as? UIAccessibilityElement)?.accessibilityLabel
        XCTAssertEqual(bareLabel, "sea", "an empty spoken word reads the bare tag")
    }
}
