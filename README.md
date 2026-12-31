# TapTagKit

**Hashtags you can actually tap: a text view that selects every copy of a tapped hashtag and lets you act on them from a toolbar.**

[![CI](https://github.com/A-bv/TapTagKit/actions/workflows/ci.yml/badge.svg)](https://github.com/A-bv/TapTagKit/actions/workflows/ci.yml)
![Swift 6.0](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)
![iOS 15+](https://img.shields.io/badge/iOS-15%2B-007AFF?logo=apple&logoColor=white)
![SPM](https://img.shields.io/badge/SPM-compatible-success)
[![License: MIT](https://img.shields.io/badge/License-MIT-lightgrey)](LICENSE)

From the toolbar, the user can copy, cut, group at the top, deselect or delete the selected hashtags.

<p align="center">
  <img src=".github/demo.gif" alt="Selecting hashtags in a text view, then grouping them at the top" width="380">
</p>

## Install

In Xcode, **File ▸ Add Package Dependencies…** and paste:

```
https://github.com/A-bv/TapTagKit
```

## Usage

The text view edits normally until a **selection session** starts. Editing then pauses, the toolbar appears, and the user taps hashtags. Done ends the session.

### UIKit

`TapTextView` is a `UITextView`, with a bar button that starts a session:

```swift
import UIKit
import TapTagKit

final class EditorViewController: UIViewController {
    private let textView = TapTextView()

    override func viewDidLoad() {
        super.viewDidLoad()

        textView.text = "Try #swift and #swiftui"
        textView.frame = view.bounds
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(textView)

        // Put the selection button in the navigation bar.
        navigationItem.rightBarButtonItem = textView.makeTapTextViewButton()
    }
}
```

Without a navigation bar, call `beginSelection()` and `endSelection()` from your own button.

### SwiftUI

`TapTagView` takes the text, and a value that starts and ends the session:

```swift
import SwiftUI
import TapTagKit

struct EditorView: View {
    @State private var text = "Try #swift and #swiftui"
    @State private var isSelecting = false

    var body: some View {
        VStack {
            // Keep your own controls clear of the bottom, where the
            // selection toolbar floats during a session.
            Button(isSelecting ? "Done" : "Select hashtags") {
                isSelecting.toggle()
            }

            TapTagView(text: $text, isSelecting: $isSelecting)
        }
    }
}
```

To know which hashtags are selected:

```swift
TapTagView(text: $text, isSelecting: $isSelecting) { selectedTags in
    print(selectedTags)   // e.g. ["swift", "swiftui"]
}
```

### In code

In UIKit, every toolbar action is also a method:

```swift
textView.selectTag("swift")
textView.groupSelectedTags()    // also copy, cut, delete and clear
textView.cleanUpHashtags()      // removes duplicate and invalid hashtags
```

- **Events:** set `tagDelegate` to know when a session, the text or the selection changes.
- **Reading the text:** use `cleanAttributedText` during a session, since the text shown carries the highlight.

## Customization

```swift
var config = TapTextView.Configuration()
config.tagHighlightColor = .systemIndigo
config.selectedTagTextColor = .white
textView.configuration = config
```

In SwiftUI, pass it when you build the view: `TapTagView(text: $text, isSelecting: $isSelecting, configuration: config)`.

`config.accessibility.restingSummary = { "\($0) hashtags" }` makes VoiceOver say one short line instead of reading every hashtag. A double tap then edits the text.

`config.highlightsCancelInConfirmation = true` makes Cancel stand out when deleting hashtags, on iOS 26 and later. It takes the app's own alert color, which must be dark enough for white text (4.5:1). The Esc key and VoiceOver's two-finger Z then no longer close the alert.

## Behavior

- **Same hashtag:** upper and lower case don't matter, so `#Sun` and `#sun` are selected together.
- **End of a hashtag:** the next space. Punctuation is part of it, so `#swift` and `#swift,` are different.
- **Formatting:** fonts, colors and links are kept.
- **Clean-up:** only when you ask. In SwiftUI, use `TapTextView.cleanedHashtags(in:)`.
- **Larger text:** the toolbar grows to keep its captions. When they no longer fit, it shows two buttons: **Done**, and **Actions**, a menu with the others.
- **Room for the toolbar:** it floats at the bottom of the screen or sheet, so keep your own controls clear of it. It never covers the last line. An app that places the text itself can read `actionBarHeight`, updated through `tagDelegate`.
- **VoiceOver:** during a selection, it can also reach the text around the hashtags, and the Headings rotor jumps straight to the toolbar.
- **Two-finger Z:** with VoiceOver, it closes the keyboard, then ends the selection, then asks the app to close the screen through `tagDelegate`.

## Accessibility

Meets every [WCAG 2.1 AA](https://www.w3.org/WAI/WCAG21/quickref/) criterion, self-assessed on December 29, 2026.

## Localization

In English and French. You can replace any text:

```swift
config.accessibility.copyLabel = "Kopieren"
```

iOS shows French only if your app supports French, or sets `CFBundleAllowMixedLocalizations`.

Set `config.accessibility.language`, e.g. to `"en"`, so VoiceOver reads the hashtags with the right accent.

## Architecture

The library is one UIKit text view, with a thin wrapper for SwiftUI:

- **View:** shows the text and highlights the selected hashtags. On a tap, it tells the ViewModel which hashtag was touched.
- **ViewModel:** finds the hashtags in the text, remembers which ones are selected, and works out the new text when they are grouped or deleted. It has no UI code, so tests run it directly.
- **Toolbar:** shows the actions while the user selects hashtags.

Highlighting a hashtag changes only its colors, never its characters. The original colors are stored with it, so the library can remove the highlight at any time without keeping a second copy of the text.

## Tests

```bash
xcodebuild test -scheme TapTagKit -destination 'platform=iOS Simulator,name=iPhone 17'
```

The tests cover the selection rules, the highlight, the SwiftUI view and what VoiceOver reads.

## License

MIT. See [LICENSE](LICENSE).
