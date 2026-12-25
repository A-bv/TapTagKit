# TapTagKit

Hashtags you can actually tap. `TapTextView` is a `UITextView` subclass: an ordinary text view that also recognizes the hashtags inside it and lets you act on them from a toolbar.

[![CI](https://github.com/A-bv/TapTagKit/actions/workflows/ci.yml/badge.svg)](https://github.com/A-bv/TapTagKit/actions/workflows/ci.yml)
![Swift 6.0](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)
![iOS 15+](https://img.shields.io/badge/iOS-15%2B-007AFF?logo=apple&logoColor=white)
![SPM](https://img.shields.io/badge/SPM-compatible-success)
[![License: MIT](https://img.shields.io/badge/License-MIT-lightgrey)](LICENSE)

Start a selection session, from a bar button or in code, then tap the hashtags you want. A toolbar appears where you can copy, cut, group at the top, delete, or deselect them, and it disappears when the session ends. Every action is available programmatically too.

<p align="center">
  <img src=".github/demo.gif" alt="Selecting hashtags in a text view, then grouping them at the top" width="380">
</p>

## Install

TapTagKit needs iOS 15 or later and Xcode 16 or later (Swift 6).

With Swift Package Manager: In Xcode, **File ▸ Add Package Dependencies…** and paste the URL:

```
https://github.com/A-bv/TapTagKit
```

## Usage

You get a text view that edits normally. A **selection session** is the mode where editing pauses, a toolbar appears, and you tap hashtags to act on them. Below is a complete screen in each framework.

### UIKit

`TapTextView` is a `UITextView` subclass, so you add it and set its text like any text view. `makeTapTextViewButton()` gives you a bar button that starts a session; the toolbar's Done button ends it.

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

Tap the button to start a session: editing pauses and the toolbar appears. Tap hashtags to select them, use the toolbar, then tap Done to finish. If you have no navigation bar, call `textView.beginSelection()` and `textView.endSelection()` from any button of your own.

### SwiftUI

`TapTagView` is driven by two values you own. `text` is the string being edited. `isSelecting` turns the session on or off: set it to `true` and the toolbar appears, set it back to `false` to finish. The `$` in front of each hands them to the view so it can update them for you.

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

Tapping the button flips `isSelecting`, which starts or ends the session. While it is on, tap hashtags to select them and use the toolbar; `text` always holds the current text.

To read which tags are selected, pass `onSelectionChange`. It runs whenever the selection changes, with the selected tag words (without `#`) in the order they were selected:

```swift
TapTagView(text: $text, isSelecting: $isSelecting) { selectedTags in
    print(selectedTags)   // e.g. ["swift", "swiftui"]
}
```

### In code

Every toolbar action is also a method on the `TapTextView` instance: `beginSelection()`, `endSelection()`, `selectTag(_:)`, `deselectTag(_:)`, `clearSelection()`, `copySelectedTags()`, `cutSelectedTags()`, `groupSelectedTags()`, `deleteSelectedTags()`, and `cleanUpHashtags()`. These are UIKit methods; in SwiftUI you drive the session through the `isSelecting` binding and read the current selection through the `onSelectionChange` closure shown above. Set `tagDelegate` to a `TapTextViewDelegate` to observe when a session starts or finishes, when the text changes (whether you type or the library edits it), and when each tag is selected or deselected.

While a session is active the displayed text carries the selection highlight, so read `cleanAttributedText` to get the current text without that highlight at any time, without ending the session.

## Customization

```swift
var config = TapTextView.Configuration()
config.tagHighlightColor = .systemIndigo
config.selectedTagTextColor = .white
textView.configuration = config
```

Set the tag highlight and selected-text colors through `Configuration`. In SwiftUI, pass one when you build the view: `TapTagView(text: $text, isSelecting: $isSelecting, configuration: config)`.

## Behavior

- **Tap a hashtag to select every copy of it.** Capitalization doesn't matter, so `#Sun` and `#sun` count as one tag.
- **A hashtag runs to the next space.** Any punctuation stays part of it, so `#swift`, `#swift,`, and `#swift.` are three different tags.
- **Your text's formatting is kept.** Fonts, colors, and links stay exactly as they were through every action.
- **The text stays put** when you tap; it won't scroll to the top.
- **Clean-up is optional.** Call `cleanUpHashtags()` to remove duplicate and invalid hashtags; TapTagKit never changes your text unless you ask. In SwiftUI, clean a string with `TapTextView.cleanedHashtags(in:)`.

## Accessibility

- While a selection session is active, each hashtag is exposed as its own VoiceOver element; activating it toggles that tag, exactly like a tap. Outside a session the text view reads as one element, like any text view.
- Selecting or deselecting a single tag is announced to VoiceOver.

## Localization

The built-in labels, captions, and VoiceOver strings ship in English and French. Override any of them through `Configuration`:

```swift
config.accessibility.copyLabel = "Kopieren"
```

## Architecture

The library is a text view for UIKit and SwiftUI: it has no app, no storage, no networking and no dependencies. The code has four parts:

- **View** shows the text and handles the taps: `TapTextView`, a `UITextView` subclass, runs the selection session, tints the selected tags and, during a session, gives each hashtag a VoiceOver element. `TapTagView` wraps it for SwiftUI.
- **Logic** is the work behind the view: its ViewModel holds the selected tags and the tag and text rules. A ViewModel has no UI code, so tests run it directly.
  - e.g. which hashtag a tap lands on, how the selected tags are grouped, how duplicate and invalid hashtags are removed.
- **Toolbar** shows the actions of a session: a SwiftUI view, hosted in UIKit through a `UIHostingController`. The View shows it during a session.
  - e.g. Copy, Cut, Group, Deselect, Delete, Done.
- **Services** reach the device: `TapTextViewServices` plays the haptics and sends the VoiceOver announcements. It is a protocol, so tests use fakes and, in UIKit, you can set your own.

Design choices:

- **Highlighting:** a highlight is a reversible overlay, and the library keeps no second copy of your text. Each tinted range stores its original colors, so `cleanAttributedText` returns your text without the highlight at any time, during a session too.
- **Concurrency:** the code builds in the Swift 6 language mode, which checks concurrency completely.

## Tests

Run the test suite from the command line with:

```bash
xcodebuild test -scheme TapTagKit -destination 'platform=iOS Simulator,name=iPhone 16'
```

CI runs on every push and pull request: it builds and tests on an iOS simulator, lints with SwiftLint in strict mode, and builds the DocC documentation with warnings treated as errors.

## License

MIT. See [LICENSE](LICENSE).
