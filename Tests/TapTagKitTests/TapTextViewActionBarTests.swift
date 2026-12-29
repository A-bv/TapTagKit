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

    /// The "Actions" word is a configurable label like the others, so a localized app can
    /// replace it (a German app showing "Aktionen"), and changing it rebuilds the bar.
    func testActionsLabel_isConfigurableAndRebuildsTheBar() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 400))
        let textView = TapTextView(frame: window.bounds)
        var config = textView.configuration
        config.accessibility.actionsLabel = "Aktionen"
        textView.configuration = config
        textView.text = "#swift"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.beginSelection()

        let firstBar = textView.activeBar
        XCTAssertEqual(firstBar?.actionsTitle, "Aktionen", "the configured actions label must reach the bar")

        var changed = textView.configuration
        changed.accessibility.actionsLabel = "Mehr"
        textView.configuration = changed
        XCTAssertFalse(textView.activeBar === firstBar, "changing the actions label must rebuild the bar")
        XCTAssertEqual(textView.activeBar?.actionsTitle, "Mehr", "the rebuilt bar must carry the new label")
    }

    /// The bar's height isn't known until it lays out at its real width: before layout its
    /// width is zero and it measures as one row. The text inset must be updated to the real
    /// height once the bar lays out, or the taller bar covers the last lines of text. This
    /// checks the inset covers whatever height the bar settles at, at an accessibility size.
    func testActionBarInset_reservesTheRealBarHeight_atAccessibilitySizes() throws {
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

        XCTAssertGreaterThanOrEqual(
            textView.contentInset.bottom, bar.bounds.height,
            "the text inset must cover the bar's real, laid-out height")
        XCTAssertLessThan(
            textView.contentInset.bottom, textView.bounds.height,
            "the inset must still leave part of the text visible")
    }

    /// Changing the text size while the bar is open re-measures it, so the inset must
    /// re-track the new height rather than stay at the height it had when first presented.
    /// Fails when the inset is set once at present and never updated.
    func testActionBarInset_tracksTheBarHeightWhenTextSizeChanges() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 680))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let textView = TapTextView(frame: host.view.bounds)
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.text = "weather #sun and #rain"
        host.view.addSubview(textView)
        textView.beginSelection()

        let bar = try XCTUnwrap(textView.activeBar)
        // Pin a normal baseline so the test is independent of the simulator's global
        // text size, which a screenshot run may have left large.
        bar.traitOverrides.preferredContentSizeCategory = .large
        window.layoutIfNeeded()
        let heightAtDefault = bar.bounds.height
        XCTAssertGreaterThanOrEqual(
            textView.contentInset.bottom, heightAtDefault, "the inset must cover the bar at the default size")

        bar.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        window.layoutIfNeeded()
        XCTAssertNotEqual(
            bar.bounds.height, heightAtDefault, "a larger text size must re-measure the bar")
        XCTAssertGreaterThanOrEqual(
            textView.contentInset.bottom, bar.bounds.height,
            "the inset must re-track the bar's new height, not stay at the first one")
    }

    /// At the largest text size the bar must stay inside its host and leave part of the
    /// text visible — never run past the screen and cover everything so no hashtag can
    /// be tapped. Holds whether the bar wraps its captions or collapses to the menu.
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
            bar.bounds.height, host.view.bounds.height, "the bar must be shorter than the screen")
        XCTAssertLessThan(
            textView.contentInset.bottom, textView.bounds.height,
            "the inset must leave part of the text visible so hashtags stay reachable")
    }

    func testActionBar_atLargestTextSize_inLandscape_staysOnScreenAndCaps() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }
        let host = UIViewController()
        // A short, wide host like a phone in landscape: the budget follows the small
        // height, so the bar must stay inside it rather than run off the top.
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
            "the bar must be shorter than the short landscape height, staying on screen")
    }

    /// Regression (5.3.3): under a tall header the text view is far shorter than the
    /// view controller's view, but the bar is hosted on that whole view, so capping its
    /// height to a share of the view let it cover nearly the entire short text view and
    /// push Done out of reach. With the menu, the wrapped captions here would take far more
    /// than a third of the short text, so the bar collapses to the compact "Actions" + Done
    /// bar — short enough to leave text visible, with Done beside Actions and on screen.
    func testActionBar_underTallHeader_collapsesToTheMenu() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 680))
        window.rootViewController = host
        window.makeKeyAndVisible()

        // A tall header takes most of the screen; the text view gets only the short
        // strip beneath it — the PackTags layout, on an iPhone SE, that exposed the bug.
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 388))
        host.view.addSubview(header)
        let textView = TapTextView(frame: CGRect(x: 0, y: 388, width: 320, height: 292))
        textView.text = "weather #sun and #rain today and tomorrow"
        host.view.addSubview(textView)
        textView.beginSelection()

        let bar = try XCTUnwrap(textView.activeBar)
        bar.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        window.layoutIfNeeded()

        // Before 5.3.4 the bar capped to ~half the 680pt host view (~340pt), taller than
        // the 292pt text view it floats over, burying it. Now it collapses to the menu…
        XCTAssertEqual(
            bar.layout, .menu,
            "captions that would take more than a third of the short text must collapse to the menu")
        // …which is short enough to stay well inside the text view…
        XCTAssertLessThan(
            bar.bounds.height, textView.bounds.height,
            "the menu bar must be far shorter than the text view it floats over")
        // …leaving part of the short text view visible…
        XCTAssertLessThan(
            textView.contentInset.bottom, textView.bounds.height,
            "the reserved inset must leave part of the short text view visible")
        // …and the whole bar — so Done, beside Actions — stays on screen.
        XCTAssertLessThanOrEqual(
            bar.frame.maxY, host.view.bounds.maxY + 0.5,
            "the whole bar, so the Done button, must stay on screen")
    }

    /// At an ordinary text size on a full-height text view the captions fit easily, so the
    /// bar shows the full labelled buttons rather than collapsing to the menu. Guards the
    /// core behaviour that the full actions appear whenever there is room for them.
    func testActionBar_whenCaptionsFit_showsCaptions() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let textView = TapTextView(frame: host.view.bounds)
        textView.text = "weather #sun and #rain"
        host.view.addSubview(textView)
        textView.beginSelection()

        let bar = try XCTUnwrap(textView.activeBar)
        bar.traitOverrides.preferredContentSizeCategory = .large
        window.layoutIfNeeded()

        XCTAssertEqual(
            bar.layout, .captions,
            "the full captioned buttons must show when they fit the text view")
    }

    /// Pro Max, English, the largest text size, on the app's real text area: the wrapped
    /// captions take far more than a third of the text, so the bar must collapse to the
    /// menu — the case PackTags found the old row covering half the text. (Le Chef's
    /// required case: this size on this width must be the menu, not two rows of words.)
    func testActionBar_onProMaxEnglishLargest_collapsesToTheMenu() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }
        let host = UIViewController()
        // iPhone 17 Pro Max point size, with the app's header above a ~505pt text area.
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 440, height: 451))
        host.view.addSubview(header)
        let textView = TapTextView(frame: CGRect(x: 0, y: 451, width: 440, height: 505))
        textView.configuration = Self.englishLabels()
        textView.text = "weather #sun and #rain today and tomorrow and later this week"
        host.view.addSubview(textView)
        textView.beginSelection()

        let bar = try XCTUnwrap(textView.activeBar)
        bar.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        window.layoutIfNeeded()

        XCTAssertEqual(
            bar.layout, .menu,
            "Pro Max English at the largest size must show the menu, not rows of words over the text")
        XCTAssertLessThanOrEqual(
            bar.frame.maxY, host.view.bounds.maxY + 0.5, "the bar must stay on screen")
    }

    /// Only when even the compact menu bar is taller than the text view — a strip far
    /// shorter than a line of large text — is there nothing more to collapse. The bar
    /// still collapses to the menu, keeping every action one tap from "Actions".
    func testActionBar_onATinyBox_collapsesToTheMenu() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 680))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 610))
        host.view.addSubview(header)
        let textView = TapTextView(frame: CGRect(x: 0, y: 610, width: 320, height: 70))
        textView.text = "weather #sun and #rain"
        host.view.addSubview(textView)
        textView.beginSelection()

        let bar = try XCTUnwrap(textView.activeBar)
        bar.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        window.layoutIfNeeded()

        XCTAssertEqual(
            bar.layout, .menu,
            "a box too short for even a third of the captions must collapse to the menu")
    }

    /// Landscape: PackTags on its side gives a wide, very short text box — about 195pt at
    /// the normal size and under 100pt at the large accessibility sizes. Even with almost
    /// no room for text, "Actions" and Done must stay fully on screen and tappable. Prints
    /// the numbers at the normal size and a large accessibility size so the trade-off is
    /// on record (on a 100pt box the bar can't leave a full line, by design).
    func testActionBar_inShortWideLandscapeBox_keepsActionsAndDoneOnScreen() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }
        for size in [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge] {
            let host = UIViewController()
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 667, height: 375))
            window.rootViewController = host
            window.makeKeyAndVisible()
            let header = UIView(frame: CGRect(x: 0, y: 0, width: 667, height: 275))
            host.view.addSubview(header)
            let textView = TapTextView(frame: CGRect(x: 0, y: 275, width: 667, height: 100))
            textView.configuration = Self.englishLabels()
            textView.text = "weather #sun and #rain today and tomorrow and later this week"
            host.view.addSubview(textView)
            textView.beginSelection()

            let bar = try XCTUnwrap(textView.activeBar)
            bar.traitOverrides.preferredContentSizeCategory = size
            window.layoutIfNeeded()

            let textLeft = textView.bounds.height - textView.contentInset.bottom
            print(String(
                format: "[landscape100] size=%@ layout=%@ bar=%.0f inset=%.0f textLeft=%.0f",
                size.rawValue, "\(bar.layout)", bar.bounds.height, textView.contentInset.bottom, textLeft))

            XCTAssertGreaterThanOrEqual(
                bar.frame.minY, host.view.bounds.minY - 0.5,
                "size \(size.rawValue): the bar's top, so Actions and Done, must stay on screen")
            XCTAssertLessThanOrEqual(
                bar.frame.maxY, host.view.bounds.maxY + 0.5,
                "size \(size.rawValue): the whole bar must stay on screen in the short landscape box")
            XCTAssertGreaterThanOrEqual(
                bar.bounds.height, 44, "size \(size.rawValue): the bar must stay at least a tappable height")
        }
    }

    /// The bar carries every action in a stable order with Done last and prominent: the
    /// order the menu then lists (iOS reverses it for its upward menu) and VoiceOver
    /// follows, with Done kept out of the menu as the always-reachable prominent button.
    func testActionBar_keepsEveryActionWithDoneLastAndProminent() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 400))
        let textView = TapTextView(frame: window.bounds)
        textView.configuration = Self.shortLabelConfiguration()
        textView.text = "#swift"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.beginSelection()

        let bar = textView.activeBar
        XCTAssertEqual(
            bar?.items.map(\.title), ["Copy", "Cut", "Group", "Clear", "Del", "Done"],
            "every action must be present in a sensible order for the menu and VoiceOver")
        XCTAssertEqual(
            bar?.items.last?.isProminent, true, "Done must be the prominent last item, kept out of the menu")
        XCTAssertEqual(
            bar?.items.filter(\.isProminent).count, 1, "only Done is prominent, so only it stays beside the menu")
    }

    /// Delete keeps a confirmation whatever layout shows it, so choosing Delete from the
    /// menu still asks before removing the tags rather than deleting on the first tap.
    func testActionBar_deleteKeepsItsConfirmation() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 400))
        let textView = TapTextView(frame: window.bounds)
        textView.configuration = Self.englishLabels()
        textView.text = "#swift"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.beginSelection()

        let confirming = textView.activeBar?.items.filter { $0.confirmationTitle != nil }
        XCTAssertEqual(confirming?.count, 1, "exactly one action confirms before acting")
        XCTAssertEqual(confirming?.first?.title, "Delete", "and that action is Delete")
    }

    /// Right-to-left: the layout decision is unchanged, so under a tall header the bar still
    /// collapses to the menu and stays on screen. `HStack` places Done at the reading-order
    /// end — the leading edge for a right-to-left user — which the screenshot confirms.
    func testActionBar_menuBar_survivesRightToLeft() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 680))
        window.semanticContentAttribute = .forceRightToLeft
        window.rootViewController = host
        window.makeKeyAndVisible()
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 388))
        host.view.addSubview(header)
        let textView = TapTextView(frame: CGRect(x: 0, y: 388, width: 320, height: 292))
        textView.semanticContentAttribute = .forceRightToLeft
        textView.text = "weather #sun and #rain today and tomorrow"
        host.view.addSubview(textView)
        textView.beginSelection()

        let bar = try XCTUnwrap(textView.activeBar)
        bar.semanticContentAttribute = .forceRightToLeft
        bar.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        window.layoutIfNeeded()

        XCTAssertEqual(bar.layout, .menu, "the menu bar must still be chosen in RTL")
        XCTAssertLessThanOrEqual(
            bar.frame.maxY, host.view.bounds.maxY + 0.5, "the bar must stay on screen in RTL")
    }

    /// Agent access's bar, measured against 5.3.3: in a 200-point-high box, at every text
    /// size up to AX2, on the widths that matter, in English and French, the bar must keep
    /// Done on screen without scrolling and leave at least one full line of text visible
    /// above it — whether it shows the full captions or collapses to the menu. Each case
    /// prints box/bar/lines and the layout, so any menu at a normal size is on record.
    func testActionBar_in200ptBox_keepsDoneAndALine_upToAX2() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("needs iOS 17 trait overrides") }
        let sizes: [UIContentSizeCategory] = [
            .large, .extraLarge, .extraExtraLarge, .extraExtraExtraLarge,
            .accessibilityMedium, .accessibilityLarge,
        ]
        let langs: [(String, TapTextView.Configuration)] =
            [("EN", Self.englishLabels()), ("FR", Self.frenchLabels())]
        let widths: [CGFloat] = [320, 375, 402, 874]
        for width in widths {
            for size in sizes {
                for (lang, config) in langs {
                    let host = UIViewController()
                    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 680))
                    window.rootViewController = host
                    window.makeKeyAndVisible()
                    let header = UIView(frame: CGRect(x: 0, y: 0, width: width, height: 480))
                    host.view.addSubview(header)
                    let textView = TapTextView(frame: CGRect(x: 0, y: 480, width: width, height: 200))
                    textView.configuration = config
                    // Size the text's own font to this category, so the line count below is
                    // measured at the same size as the bar.
                    textView.font = .preferredFont(
                        forTextStyle: .body,
                        compatibleWith: UITraitCollection(preferredContentSizeCategory: size))
                    textView.text = "weather #sun and #rain today and tomorrow and later this week"
                    host.view.addSubview(textView)
                    textView.beginSelection()

                    let bar = try XCTUnwrap(textView.activeBar)
                    bar.traitOverrides.preferredContentSizeCategory = size
                    window.layoutIfNeeded()

                    let lineHeight = (textView.font ?? .preferredFont(forTextStyle: .body)).lineHeight
                    let visibleText = textView.bounds.height - textView.contentInset.bottom
                    let linesLeft = visibleText / lineHeight
                    let label = "w=\(Int(width)) \(size.rawValue) \(lang)"
                    print(String(
                        format: "[200box] %@ layout=%@ bar=%.0f inset=%.0f lines=%.2f",
                        label, "\(bar.layout)", bar.bounds.height, textView.contentInset.bottom, linesLeft))

                    XCTAssertGreaterThanOrEqual(
                        bar.frame.minY, host.view.bounds.minY - 0.5, "\(label): the bar's top must stay on screen")
                    XCTAssertLessThanOrEqual(
                        bar.frame.maxY, host.view.bounds.maxY + 0.5, "\(label): the bar, so Done, stays on screen")
                    XCTAssertGreaterThanOrEqual(
                        visibleText, lineHeight - 0.5,
                        "\(label): at least one full line of text must stay visible (lines=\(linesLeft))")
                }
            }
        }
    }

}

// MARK: - Default-tint contrast

extension TapTextViewActionBarTests {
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
}
