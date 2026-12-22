import UIKit
import XCTest
@testable import TapTagKit

/// Records the haptics and VoiceOver announcements TapTextView would trigger,
/// so tests can assert on them without a device.
final class SpyServices: TapTextViewServices {
    var prepareCount = 0
    var hapticCount = 0
    var announcements: [String] = []
    func prepareHaptics() { prepareCount += 1 }
    func playSelectionHaptic() { hapticCount += 1 }
    func announce(_ message: String) { announcements.append(message) }
}

/// Records the delegate callbacks TapTextView sends.
final class SpyDelegate: TapTextViewDelegate {
    var startCount = 0
    var finishCount = 0
    var changeCount = 0
    var selected: [String] = []
    var deselected: [String] = []
    func tapTextViewDidStartSelection(_ textView: TapTextView) { startCount += 1 }
    func tapTextViewDidFinishSelection(_ textView: TapTextView) { finishCount += 1 }
    func tapTextViewDidChangeText(_ textView: TapTextView) { changeCount += 1 }
    func tapTextView(_ textView: TapTextView, didSelect tag: String) { selected.append(tag) }
    func tapTextView(_ textView: TapTextView, didDeselect tag: String) { deselected.append(tag) }
}

extension XCTestCase {
    /// The ranges carrying our highlight background color — the visible proof a
    /// tag is highlighted, read straight off the rendered attributed text.
    func highlightRanges(in attributed: NSAttributedString, color: UIColor) -> [NSRange] {
        var ranges = [NSRange]()
        attributed.enumerateAttribute(
            .backgroundColor, in: NSRange(location: 0, length: attributed.length)) { value, range, _ in
            if let used = value as? UIColor, used == color { ranges.append(range) }
        }
        return ranges
    }

    /// The first descendant of `view` of the given type, for finding the
    /// `TapTextView` SwiftUI builds inside a hosted `TapTagView`.
    func firstSubview<T: UIView>(ofType type: T.Type, in view: UIView) -> T? {
        for subview in view.subviews {
            if let match = subview as? T { return match }
            if let found = firstSubview(ofType: type, in: subview) { return found }
        }
        return nil
    }
}
