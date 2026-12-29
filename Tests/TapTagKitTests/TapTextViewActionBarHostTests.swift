import SwiftUI
import UIKit
import XCTest
@testable import TapTagKit

/// The action bar's host-facing surface: the Cancel-highlight opt-in, the footprint it
/// reports so a host can lay its own text out above it (without feeding back), and the
/// VoiceOver section heading the Headings rotor jumps to.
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

    /// The bar's footprint is exposed and pushed to the delegate: on layout it is positive,
    /// and on dismiss it returns to zero — so a host that lays its own text frame out above
    /// the bar knows exactly how much room to leave, and when the room is free again.
    func testActionBarHeight_isExposedAndReportedToTheDelegate() {
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 600))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let textView = TapTextView(frame: host.view.bounds)
        textView.text = "weather #sun and #rain"
        host.view.addSubview(textView)
        let recorder = ActionBarHeightRecorder()
        textView.tagDelegate = recorder

        XCTAssertEqual(textView.actionBarHeight, 0, "no bar means no footprint")

        textView.beginSelection()
        window.layoutIfNeeded()
        XCTAssertGreaterThan(textView.actionBarHeight, 0, "a shown bar has a footprint")
        XCTAssertEqual(recorder.last, textView.actionBarHeight,
                       "the delegate hears the same footprint the property exposes")

        textView.endSelection()
        XCTAssertEqual(textView.actionBarHeight, 0, "dismissing the bar frees the room")
        XCTAssertEqual(recorder.last, 0, "the delegate hears the room is free again")
    }

    /// The captions-vs-menu budget must ignore a host's own inset for the bar: measuring it
    /// adds back the room the host reclaimed, so a host that ends its text above the bar
    /// can't shrink the budget, flip the layout, change the height, and feed back — a loop.
    func testVisibleHeightForBar_isInvariantToAHostInsettingForTheBar() {
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 600))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let textView = TapTextView(frame: host.view.bounds)   // fills the host, under the bar
        textView.text = "weather #sun and #rain"
        host.view.addSubview(textView)
        textView.beginSelection()
        window.layoutIfNeeded()

        let budgetBefore = textView.visibleHeightForBar()
        let footprint = textView.actionBarHeight
        XCTAssertGreaterThan(footprint, 0)

        // The host now lays its text out to end exactly above the bar.
        textView.frame = CGRect(x: 0, y: 0, width: 320, height: 600 - footprint)
        let budgetAfter = textView.visibleHeightForBar()

        XCTAssertEqual(budgetAfter, budgetBefore, accuracy: 1,
                       "the bar's budget must not change when the host insets its text for the bar")
    }

    /// Freeze guard: the captions budget is fixed by the text's top and the host's safe-area
    /// bottom — never the bar's own height, nor where the text's frame ends. So a text frame
    /// that lands a layout pass late (a container sizing it) can't nudge the budget a point,
    /// set the bar re-measuring, and hang — the loop the largest text size could trigger.
    func testVisibleHeightForBar_isFixedRegardlessOfWhereTheTextEnds() {
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 600))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let textView = TapTextView(frame: host.view.bounds)
        textView.text = "weather #sun and #rain"
        host.view.addSubview(textView)
        textView.beginSelection()
        window.layoutIfNeeded()

        let safeBottom = host.view.bounds.maxY - host.view.safeAreaInsets.bottom
        // The text's top stays at the host top; only its bottom moves, as a late frame would.
        for height in [600, 599, 400, 200] as [CGFloat] {
            textView.frame = CGRect(x: 0, y: 0, width: 320, height: height)
            XCTAssertEqual(textView.visibleHeightForBar(), safeBottom, accuracy: 0.5,
                           "the budget must not move with the text's bottom, or the bar loops")
        }
    }

    /// The same invariance holds on a device with a bottom safe area (home indicator): the bar
    /// floats above it, so neither the visible height nor the overlap counts that strip, and a
    /// host insetting its text for the bar can't shift the budget by the safe-area inset.
    func testVisibleHeightForBar_isInvariantToAHostInset_withBottomSafeArea() {
        let host = UIViewController()
        host.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 0, bottom: 34, right: 0)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 600))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let textView = TapTextView(frame: host.view.bounds)   // full-bleed, under the home indicator
        textView.text = "weather #sun and #rain"
        host.view.addSubview(textView)
        textView.beginSelection()
        window.layoutIfNeeded()
        XCTAssertEqual(host.view.safeAreaInsets.bottom, 34, accuracy: 0.5,
                       "the host reports a bottom safe area, so the notched path is exercised")

        let budgetBefore = textView.visibleHeightForBar()
        let footprint = textView.actionBarHeight
        XCTAssertGreaterThan(footprint, 0)

        // The host lays its text out to end above the bar, inset by the reported footprint.
        textView.frame = CGRect(x: 0, y: 0, width: 320, height: host.view.bounds.height - footprint)
        let budgetAfter = textView.visibleHeightForBar()

        XCTAssertEqual(budgetAfter, budgetBefore, accuracy: 1,
                       "the budget must not shift by the safe-area inset when the host clears the bar")
    }

    /// The VoiceOver section heading is a configurable string that reaches the bar as a
    /// header element, so the Headings rotor can jump to the actions past every tag.
    func testActionsSectionLabel_isConfigurableAndReachesTheHeading() {
        XCTAssertEqual(TapTextView.Configuration().accessibility.actionsSectionLabel, L.actions,
                       "the section heading defaults to the localized Actions")

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 400))
        let textView = TapTextView(frame: window.bounds)
        var config = textView.configuration
        config.accessibility.actionsSectionLabel = "Aktionen"
        textView.configuration = config
        textView.text = "#swift"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.beginSelection()

        let bar = textView.activeBar
        XCTAssertEqual(bar?.sectionTitle, "Aktionen", "the configured section label reaches the bar")
        XCTAssertEqual(bar?.headingView.accessibilityLabel, "Aktionen",
                       "the heading element carries the section label")
        XCTAssertTrue(bar?.headingView.accessibilityTraits.contains(.header) ?? false,
                      "the heading element is a header, so the Headings rotor finds it")

        var changed = textView.configuration
        changed.accessibility.actionsSectionLabel = "Mehr"
        textView.configuration = changed
        XCTAssertEqual(textView.activeBar?.sectionTitle, "Mehr", "changing the section label rebuilds the bar")
    }

    /// In menu mode the single "Actions" button is the heading, so the separate strip stands
    /// down and VoiceOver doesn't read "Actions" twice; in captions mode the strip is the heading.
    func testSectionHeading_standsDownInMenuMode_soActionsIsNotReadTwice() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }

        // Menu mode: a short text area at the largest text size collapses the bar to the menu.
        let menuHost = UIViewController()
        let menuWindow = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 680))
        menuWindow.rootViewController = menuHost
        menuWindow.makeKeyAndVisible()
        let menuText = TapTextView(frame: CGRect(x: 0, y: 388, width: 320, height: 292))
        menuText.text = "weather #sun and #rain today and tomorrow"
        menuHost.view.addSubview(menuText)
        menuText.beginSelection()
        let menuBar = try XCTUnwrap(menuText.activeBar)
        menuBar.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        menuWindow.layoutIfNeeded()
        XCTAssertEqual(menuBar.layout, .menu, "the largest text on a short area collapses to the menu")
        XCTAssertFalse(menuBar.headingView.isAccessibilityElement,
                       "the strip stands down in menu mode, so the Actions button is the only heading")

        // Captions mode: a full-height text area keeps the captions, where the strip is the heading.
        let capHost = UIViewController()
        let capWindow = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        capWindow.rootViewController = capHost
        capWindow.makeKeyAndVisible()
        let capText = TapTextView(frame: capHost.view.bounds)
        capText.text = "weather #sun and #rain"
        capHost.view.addSubview(capText)
        capText.beginSelection()
        let capBar = try XCTUnwrap(capText.activeBar)
        capBar.traitOverrides.preferredContentSizeCategory = .large
        capWindow.layoutIfNeeded()
        XCTAssertEqual(capBar.layout, .captions, "a full text area keeps the captions")
        XCTAssertTrue(capBar.headingView.isAccessibilityElement,
                      "in captions mode the strip is the heading the rotor reaches")
    }
}

/// Records the action-bar footprint the delegate is told about, for the exposure test.
@MainActor
private final class ActionBarHeightRecorder: TapTextViewDelegate {
    var last: CGFloat?
    func tapTextView(_ textView: TapTextView, didChangeActionBarHeight height: CGFloat) {
        last = height
    }
}
