import SwiftUI
import UIKit
import XCTest
@testable import TapTagKit

// MARK: - Shared helpers for the action-bar tests

extension TapTextViewActionBarTests {
    /// Red, green, blue, alpha in 0...1.
    func components(_ color: UIColor) -> [CGFloat] {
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

    func contrastRatio(_ first: UIColor, _ second: UIColor) -> CGFloat {
        let one = relativeLuminance(first), two = relativeLuminance(second)
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }

    /// Short captions, so a test isn't at the mercy of whether the bundle's localized
    /// strings load: long fallback keys would wrap the bar even at the default size.
    static func shortLabelConfiguration() -> TapTextView.Configuration {
        var config = TapTextView.Configuration()
        config.accessibility.copyLabel = "Copy"
        config.accessibility.cutLabel = "Cut"
        config.accessibility.groupLabel = "Group"
        config.accessibility.deselectLabel = "Clear"
        config.accessibility.deleteLabel = "Del"
        config.accessibility.doneLabel = "Done"
        return config
    }

    /// Explicit English and French captions, so the grid test is deterministic and not
    /// swayed by which localization the test bundle loads. The French set matches the
    /// app's real short captions, so its wider labels stress the layout like production.
    static func englishLabels() -> TapTextView.Configuration {
        var config = TapTextView.Configuration()
        config.accessibility.copyLabel = "Copy"
        config.accessibility.cutLabel = "Cut"
        config.accessibility.groupLabel = "Group"
        config.accessibility.deselectLabel = "Deselect"
        config.accessibility.deleteLabel = "Delete"
        config.accessibility.doneLabel = "Done"
        return config
    }

    static func frenchLabels() -> TapTextView.Configuration {
        var config = TapTextView.Configuration()
        config.accessibility.copyLabel = "Copier"
        config.accessibility.cutLabel = "Couper"
        config.accessibility.groupLabel = "Grouper"
        config.accessibility.deselectLabel = "Désélect."
        config.accessibility.deleteLabel = "Suppr."
        config.accessibility.doneLabel = "Terminé"
        return config
    }
}
