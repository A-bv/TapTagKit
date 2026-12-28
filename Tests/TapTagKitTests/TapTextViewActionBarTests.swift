import SwiftUI
import UIKit
import XCTest
@testable import TapTagKit

@MainActor
final class TapTextViewActionBarTests: XCTestCase {
    func testConfigurationChange_duringSelection_refreshesTheBarOnlyWhenItChanges() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 400))
        let textView = TapTextView(frame: window.bounds)
        textView.text = "#swift"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.beginSelection()

        let firstBar = textView.activeBar
        XCTAssertNotNil(firstBar, "a selection should present the bar")

        // Re-applying an unchanged configuration must not rebuild the bar.
        let unchanged = textView.configuration
        textView.configuration = unchanged
        XCTAssertTrue(textView.activeBar === firstBar, "an unchanged configuration must keep the same bar")

        // Changing a caption rebuilds the bar with the new label.
        var config = textView.configuration
        config.accessibility.copyLabel = "Copie"
        textView.configuration = config
        XCTAssertFalse(textView.activeBar === firstBar, "changing a label must rebuild the bar")
        XCTAssertEqual(textView.activeBar?.items.contains { $0.title == "Copie" }, true)
    }
}
