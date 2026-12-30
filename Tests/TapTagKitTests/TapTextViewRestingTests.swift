import UIKit
import XCTest
@testable import TapTagKit

/// With a resting summary, VoiceOver finds the text as one block until it is edited.
@MainActor
final class TapTextViewRestingTests: XCTestCase {
    private var window: UIWindow?

    private func makeTextView(summary: Bool = true) -> TapTextView {
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = host
        window.makeKeyAndVisible()
        self.window = window
        let textView = TapTextView(frame: CGRect(x: 10, y: 60, width: 300, height: 100))
        textView.text = "#sun and #rain"
        textView.accessibilityLabel = "Hashtags"
        if summary { textView.configuration.accessibility.restingSummary = { "\($0) hashtags" } }
        host.view.addSubview(textView)
        return textView
    }

    private func block(in textView: TapTextView) -> RestingAccessibilityElement? {
        let elements = textView.accessibilityElements ?? []
        return elements.count == 1 ? elements.first as? RestingAccessibilityElement : nil
    }

    func testAtRest_theTextIsOneBlock_thatADoubleTapEdits() throws {
        let textView = makeTextView()
        XCTAssertFalse(textView.isAccessibilityElement, "the text view would expose its lines")
        let block = try XCTUnwrap(block(in: textView))
        XCTAssertTrue(block === self.block(in: textView), "the block stays alive across reads")
        XCTAssertTrue(block.isAccessibilityElement)
        XCTAssertEqual(block.accessibilityLabel, "Hashtags")
        XCTAssertEqual(block.accessibilityValue, "2 hashtags")
        XCTAssertEqual(block.accessibilityHint, L.editHint)

        XCTAssertTrue(block.accessibilityActivate())
        XCTAssertTrue(textView.isFirstResponder, "a double tap starts editing")
        XCTAssertNil(self.block(in: textView), "the real text field is back while editing")
        XCTAssertFalse(textView.isResting)
        textView.insertText(" #sea")
        XCTAssertEqual(textView.text, "#sun and #rain #sea")

        XCTAssertTrue(textView.accessibilityPerformEscape())
        XCTAssertFalse(textView.isAccessibilityElement)
        XCTAssertEqual(self.block(in: textView)?.accessibilityValue, "3 hashtags",
                       "after editing, one block again with the new count")
    }

    func testBlock_followsTheLabelAndTheVisibleText() throws {
        let textView = makeTextView()
        let block = try XCTUnwrap(block(in: textView))
        textView.accessibilityLabel = nil
        XCTAssertNil(block.accessibilityLabel)
        textView.accessibilityLabel = "Tags"
        XCTAssertEqual(block.accessibilityLabel, "Tags")

        textView.text = String(repeating: "#sun #rain ", count: 200)
        textView.layoutIfNeeded()
        let onScreen = CGRect(x: 10, y: 60, width: 300, height: 100)
        XCTAssertEqual(block.accessibilityFrame, onScreen)
        textView.contentOffset.y = 150
        XCTAssertEqual(block.accessibilityFrame, onScreen, "scrolling must not move the block")
    }

    func testSelection_replacesTheBlockWithTheHashtags_thenBringsItBack() {
        let textView = makeTextView()
        textView.beginSelection()
        let tags = (textView.accessibilityElements ?? []).compactMap { $0 as? TagAccessibilityElement }
        XCTAssertEqual(tags.count, 2)
        XCTAssertNil(block(in: textView))
        textView.endSelection()
        XCTAssertNotNil(block(in: textView))
    }

    func testReadOnlyText_hasNoEditHint() {
        let textView = makeTextView()
        textView.isEditable = false
        XCTAssertNil(block(in: textView)?.accessibilityHint)
    }

    func testWithoutASummary_theTextViewIsUnchanged() {
        let textView = makeTextView(summary: false)
        XCTAssertFalse(textView.isResting)
        XCTAssertNil(block(in: textView))
    }
}
