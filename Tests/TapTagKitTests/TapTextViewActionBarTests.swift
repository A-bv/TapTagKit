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

    /// At an accessibility text size the bar wraps onto several rows and grows far
    /// taller than one row. The text inset must reserve that real height, or the
    /// taller bar covers the last lines of text. Fails on the pre-layout inset,
    /// which measured one row because the bar's width was still zero.
    func testActionBarInset_reservesTheWrappedBarHeight_atAccessibilitySizes() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 680))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let textView = TapTextView(frame: host.view.bounds)
        textView.text = "weather #sun and #rain"
        host.view.addSubview(textView)
        textView.beginSelection()

        let bar = try XCTUnwrap(textView.activeBar, "a selection should present the bar")
        bar.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        window.layoutIfNeeded()

        XCTAssertGreaterThan(bar.bounds.height, 150, "the bar must wrap taller than one row")
        XCTAssertGreaterThanOrEqual(
            textView.contentInset.bottom, bar.bounds.height,
            "the text inset must cover the wrapped bar height, not the one-row height")
    }

    /// Growing the text size while the bar is open re-wraps it taller. The inset
    /// must grow with it, so a rotation or Dynamic Type change mid-session never
    /// leaves the bar covering text. Fails when the inset is set once at present.
    func testActionBarInset_growsWhenTextSizeIncreasesDuringSelection() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 680))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let textView = TapTextView(frame: host.view.bounds)
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // Short captions so the bar is one row at the default size and has clear room
        // to grow: the point here is that the inset tracks the bar as it wraps taller.
        textView.configuration = Self.shortLabelConfiguration()
        textView.text = "weather #sun and #rain"
        host.view.addSubview(textView)
        textView.beginSelection()

        let bar = try XCTUnwrap(textView.activeBar)
        // Pin a normal baseline so the test is independent of the simulator's global
        // text size, which a screenshot run may have left large.
        bar.traitOverrides.preferredContentSizeCategory = .large
        window.layoutIfNeeded()
        let insetAtDefaultSize = textView.contentInset.bottom

        bar.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        window.layoutIfNeeded()
        XCTAssertGreaterThan(bar.bounds.height, 150, "the bar must wrap taller than one row")

        let insetAtLargeSize = textView.contentInset.bottom
        XCTAssertGreaterThan(
            insetAtLargeSize, insetAtDefaultSize,
            "a larger text size grows the bar, so the inset must grow with it")
        XCTAssertGreaterThanOrEqual(
            insetAtLargeSize, bar.bounds.height, "the inset must still cover the taller bar")
    }

    /// At the largest text size on a narrow screen the captions wrap to a single
    /// column and would grow taller than the screen. The bar must cap its height and
    /// scroll instead, so it stays inside its host and leaves part of the text
    /// visible — otherwise it covers everything and no hashtag can be tapped.
    func testActionBar_atLargestTextSize_staysOnScreenAndLeavesTextVisible() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 680))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let textView = TapTextView(frame: host.view.bounds)
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.text = "weather #sun and #rain today and tomorrow"
        host.view.addSubview(textView)
        textView.beginSelection()

        let bar = try XCTUnwrap(textView.activeBar)
        bar.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        window.layoutIfNeeded()

        XCTAssertGreaterThanOrEqual(
            bar.frame.minY, host.view.bounds.minY, "the bar's top must stay inside the host")
        XCTAssertLessThanOrEqual(
            bar.frame.maxY, host.view.bounds.maxY + 0.5, "the bar must stay within the host")
        XCTAssertLessThan(
            bar.bounds.height, host.view.bounds.height, "the capped bar must be shorter than the screen")
        XCTAssertLessThan(
            textView.contentInset.bottom, textView.bounds.height,
            "the inset must leave part of the text visible so hashtags stay reachable")
    }

    func testActionBar_atLargestTextSize_inLandscape_staysOnScreenAndCaps() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }
        let host = UIViewController()
        // A short, wide host like a phone in landscape: the cap is a share of the
        // small height, so the bar must stay inside it rather than run off the top.
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 680, height: 320))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let textView = TapTextView(frame: host.view.bounds)
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.text = "weather #sun and #rain today and tomorrow"
        host.view.addSubview(textView)
        textView.beginSelection()

        let bar = try XCTUnwrap(textView.activeBar)
        bar.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        window.layoutIfNeeded()

        XCTAssertGreaterThanOrEqual(
            bar.frame.minY, host.view.bounds.minY, "the bar's top must stay inside the short host")
        XCTAssertLessThanOrEqual(
            bar.frame.maxY, host.view.bounds.maxY + 0.5, "the bar must stay within the short host")
        XCTAssertLessThan(
            bar.bounds.height, host.view.bounds.height,
            "the capped bar must be shorter than the landscape height, scrolling its captions")
    }

    func testDefaultTint_inDarkMode_clearsNonTextContrastOnTheBar() {
        let darkTint = TapTextView.Configuration.defaultHighlightColor
            .legibleOnDarkBar()
            .resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        // The bar is a translucent dark panel; measured, its background sits near this.
        let barBackground = UIColor(red: 31 / 255, green: 31 / 255, blue: 31 / 255, alpha: 1)
        XCTAssertGreaterThanOrEqual(
            contrastRatio(darkTint, barBackground), 3.0,
            "the dark-mode icon color must clear the 3:1 non-text contrast ratio")
    }

    func testDefaultTint_inLightMode_keepsTheConfiguredColor() {
        let light = UITraitCollection(userInterfaceStyle: .light)
        let original = components(
            TapTextView.Configuration.defaultHighlightColor.resolvedColor(with: light))
        let adjusted = components(
            TapTextView.Configuration.defaultHighlightColor.legibleOnDarkBar().resolvedColor(with: light))
        for channel in 0..<3 {
            XCTAssertEqual(original[channel], adjusted[channel], accuracy: 0.001,
                           "light mode must keep the configured color")
        }
    }

    // MARK: - Contrast helpers

    /// Red, green, blue, alpha in 0...1.
    private func components(_ color: UIColor) -> [CGFloat] {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return [red, green, blue, alpha]
    }

    private func relativeLuminance(_ color: UIColor) -> CGFloat {
        let channels = components(color)
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(channels[0]) + 0.7152 * linear(channels[1]) + 0.0722 * linear(channels[2])
    }

    private func contrastRatio(_ first: UIColor, _ second: UIColor) -> CGFloat {
        let one = relativeLuminance(first), two = relativeLuminance(second)
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }

    /// Short captions, so a test isn't at the mercy of whether the bundle's localized
    /// strings load: long fallback keys would wrap the bar even at the default size.
    private static func shortLabelConfiguration() -> TapTextView.Configuration {
        var config = TapTextView.Configuration()
        config.accessibility.copyLabel = "Copy"
        config.accessibility.cutLabel = "Cut"
        config.accessibility.groupLabel = "Group"
        config.accessibility.deselectLabel = "Clear"
        config.accessibility.deleteLabel = "Del"
        config.accessibility.doneLabel = "Done"
        return config
    }
}
