import SwiftUI
import UIKit
import XCTest
@testable import TapTagKit

@MainActor
final class TapTextViewTapTests: XCTestCase {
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
        let firstTag = rect(location: 0, length: 3)   // #aa
        let secondTag = rect(location: 4, length: 3)  // #bb
        let midY = firstTag.midY
        let gap = secondTag.minX - firstTag.maxX

        // A point in the gap, nearer #aa, picks it; nearer #bb picks that.
        XCTAssertEqual(textView.hashtagWord(atPoint: CGPoint(x: firstTag.maxX + gap * 0.25, y: midY)), "aa")
        XCTAssertEqual(textView.hashtagWord(atPoint: CGPoint(x: firstTag.maxX + gap * 0.75, y: midY)), "bb")
    }
}
