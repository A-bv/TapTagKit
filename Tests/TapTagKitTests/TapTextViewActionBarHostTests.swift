import SwiftUI
import UIKit
import XCTest
@testable import TapTagKit

/// The options an app sets on the action bar.
@MainActor
final class TapTextViewActionBarHostTests: XCTestCase {

    /// An app can emphasize the Delete confirmation's Cancel button so the alert has one
    /// highlighted (safe) button; it is off by default, reaches the bar, and rebuilds it.
    func testHighlightsCancelInConfirmation_isConfigurableAndRebuildsTheBar() {
        XCTAssertFalse(TapTextView.Configuration().highlightsCancelInConfirmation,
                       "emphasizing Cancel is off by default")

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 400))
        let textView = TapTextView(frame: window.bounds)
        textView.text = "#swift"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.beginSelection()

        let firstBar = textView.activeBar
        XCTAssertEqual(firstBar?.highlightsCancel, false, "the bar does not emphasize Cancel by default")

        var config = textView.configuration
        config.highlightsCancelInConfirmation = true
        textView.configuration = config
        XCTAssertFalse(textView.activeBar === firstBar, "the opt-in must rebuild the bar")
        XCTAssertEqual(textView.activeBar?.highlightsCancel, true, "the rebuilt bar must carry the opt-in")
    }
}
