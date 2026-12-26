import SwiftUI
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
