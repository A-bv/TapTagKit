# Changelog

All notable changes to TapTagKit are documented here.
This project adheres to [Semantic Versioning](https://semver.org).

## [5.5.0] — 2026-12-30

A minor release: text that clears the toolbar, a toolbar the Headings rotor reaches,
VoiceOver in your content's language, and an emphasized safe choice in the Delete confirmation.

### Added
- **`actionBarHeight` and `tapTextView(_:didChangeActionBarHeight:)`** report the room the
  toolbar takes, so a host can lay its own text out above it instead of behind it.
- **`accessibility.actionsSectionLabel`** names the toolbar as a VoiceOver section, so the
  Headings rotor jumps straight to it past every selected tag.
- **`accessibility.language`** sets the VoiceOver language for the tags and surrounding text,
  so your content is read in its own voice, not the device's accent. In English, `#` is read
  as "hashtag".
- **`accessibility.restingSummary`** makes VoiceOver say one short line, e.g. "42 hashtags",
  instead of the whole list. `accessibility.editHint` replaces the hint that follows it.
- **`tapTextViewPerformEscape(_:)`** lets an app close its screen with VoiceOver's two-finger
  Z, once the keyboard is closed and the selection has ended.
- **`highlightsCancelInConfirmation`** emphasizes Cancel, the safe choice, in the Delete
  confirmation on iOS 26, so the two-choice alert has one highlighted button.

## [5.4.0] — 2026-12-29

A minor release: a compact action bar when space is short, and a readable Delete.

### Fixed
- **The action bar leaves room for the text.** With large text, it covered most of a
  short text view; it now shows only Done and an Actions menu.
- **Delete is readable in the confirmation.** It was a pale red; it now uses the
  normal text color.

### Added
- **`accessibility.actionsLabel`** replaces the word "Actions".

## [5.3.3] — 2026-12-29

A patch release: a readable action bar at large text sizes and in dark mode, VoiceOver around tags, and typing color after a tag.

### Fixed
- **The action bar keeps its captions at large text sizes.** Larger text dropped
  the bar to icons only; the captions now wrap onto more rows and then scroll, so
  every action keeps its word and the hashtags stay visible.
- **The action bar icons are legible in dark mode.** The default magenta icons sat
  too dark on the bar's translucent background; they now use a lighter shade in
  dark mode, while light mode is unchanged.
- **VoiceOver reads the words around a hashtag during a selection.** It reached the
  tags but skipped the text between them; the surrounding words are now read in
  order between the hashtags.
- **Text typed after a selected tag keeps your text color.** New text could fall
  back to black when a tag was selected; it now keeps the app's own text color.

## [5.3.2] — 2026-12-28

A patch release: tap accuracy, VoiceOver reach, and live configuration updates.

### Fixed
- **A tap selects the tag under your finger.** The end of a tag could miss, and
  a tap on the empty space below the text could select a tag; a tap now lands on
  the tag it touches, and empty space selects nothing.
- **VoiceOver reaches a tag that wraps onto a second line.** Its accessibility
  frame covered only the first line; it now spans every line of the tag.
- **Color and label changes during a selection show in the action bar.** The bar
  kept the values it was built with; it now rebuilds when its tint or captions
  change.

### Changed
- **Re-applying an unchanged configuration skips the redraw**, so a SwiftUI
  update that changes nothing no longer reprocesses the whole text.

## [5.3.1] — 2026-12-27

A patch release: the French action bar keeps its labels at the default text size.

### Fixed
- **The French action bar keeps a word under every icon at the default text
  size.** "Désélectionner" and "Supprimer" were too wide, so the bar dropped all
  six captions to icons; they now show "Désélect." and "Suppr." while VoiceOver
  still reads the full word.

## [5.3.0] — 2026-12-26

A minor release: a SwiftUI selection callback, clearer VoiceOver speech, and fixes.

### Added
- **`TapTagView.onSelectionChange`** reports the selected tag words, in
  selection order, whenever the selection changes, so a SwiftUI host can read
  the selection.
- **`Configuration.accessibility.spokenHashtagWord`** sets the word VoiceOver
  speaks before a tag, or clears it; localized in English and French.

### Fixed
- **VoiceOver speaks tags as "hashtag sea", not "number sign sea".** The spoken
  label and the selection announcements use a word in place of the `#` symbol;
  the visible text keeps its `#`.
- **VoiceOver marks every case of a selected tag.** A selected `#sun` now reads
  its `#Sun` occurrence as selected too, matching the highlight.
- **The caret stays put when a tag is selected from code**, instead of jumping
  to the end when the text is redrawn.
- **Deselecting a tag reports its stored case** (`#Sun`, not the input `#sun`)
  to the delegate and the VoiceOver announcement.

### Changed
- **The SwiftUI `isSelecting` binding is written only when it changes**, so
  starting or ending a session no longer triggers a redundant update.

## [5.2.2] — 2026-12-23

A patch release with one action bar accessibility fix.

### Fixed
- **The delete icon meets the contrast guideline in light mode.** The delete
  action uses a deeper red in light mode, so its icon clears the 3:1 contrast
  ratio on the translucent bar; dark mode is unchanged.

## [5.2.1] — 2026-12-23

A patch release with two action bar accessibility fixes.

### Fixed
- **The action bar's buttons are easier to tap.** Each button is now at least
  44pt wide, meeting Apple's minimum touch-target size even in the icons-only
  layout.
- **The action bar's captions meet the contrast guideline.** The captions use a
  high-contrast color while the icons keep their tint, so a label like
  "Supprimer" stays legible on the translucent bar.

## [5.2.0] — 2026-12-22

A minor release: a public accessor for the clean text, and an action bar that
fits the screen at every Dynamic Type size.

### Added
- **`TapTextView.cleanAttributedText`** returns the caller's text with the
  selection highlight removed, readable at any time including mid-session.
  While a session is active the displayed `attributedText` carries the highlight
  overlay, so a host that persists text during a session reads this instead to
  avoid saving the tint and the package's internal marker.

### Fixed
- **The action bar fits the screen at every text size.** At the largest Dynamic
  Type sizes, and on narrow screens where long localized labels would not fit,
  the bar now shows its icons alone, keeping the labels for VoiceOver, instead of
  running past the screen edges or shrinking a caption until it is unreadable.
  Where the labels fit, they are shown in full.

## [5.1.0] — 2026-12-22

A minor release: correctness fixes from an architecture review, the action bar
regression fix first noted for 5.0.2, and two delegate behavior changes. No
public API was added or removed.

### Fixed
- **A highlight is always removed cleanly.** Highlighting is now a reversible
  overlay over the live text: each tinted range stores its original colors, so
  deselecting, clearing, or ending a session removes it even when the text
  changed while it was applied. It can no longer get baked permanently into the
  text, and text typed right after a tag no longer inherits its colors.
- **The live text is the single source of truth.** Typing into `TapTagView` is
  never reverted when the view re-applies its configuration, and
  `cleanUpHashtags()`, `groupSelectedTags()`, `deleteSelectedTags()`, and
  `cutSelectedTags()` all act on the current text, so tags typed since are kept
  rather than discarded.
- **A session can no longer get stuck without its toolbar.** Leaving and
  returning to the window mid-session re-presents the action bar instead of
  leaving the text non-editable with no Done button.
- **Ending a session restores the prior editing state**, so a read-only
  `TapTextView` stays read-only instead of becoming editable.
- **`endSelection()` is idempotent**, so calling it twice finishes the session
  once and `tapTextViewDidFinishSelection` is sent once.
- **A `#` inside a word or URL is not a tag.** `a#sun` and `example.com/#top`
  are left alone, so tapping near one does nothing and clean-up never drops a
  real hashtag as that fragment's "duplicate".
- **Grouping never conjures a tag that isn't in the text**, so a tag selected
  programmatically but absent from the text is skipped instead of inserted at
  the top.
- **Clean-up leaves no trailing space** when the removed tag is the last one.
- **`deleteSelectedTags()` is a no-op with an empty selection**, so it no longer
  fires a spurious text-change callback or scrolls to the top.
- **The action bar's captions no longer break a word across two lines.** They
  return to a single line that shrinks to fit, now using a Dynamic Type text
  style so they still scale with the reader's text size without ever splitting
  a label like "Désélectionner".

### Changed
- **`cutSelectedTags()` and `deleteSelectedTags()` report each removed tag**
  through the delegate's `didDeselect`, matching `clearSelection()` and Done.
- **`tapTextViewDidChangeText` also fires when the user types**, not only when
  the library edits the text, so it reflects every change to the text.

## [5.0.1] — 2026-12-19

A patch release with two accessibility fixes. No API changes.

### Fixed
- VoiceOver now reaches and can activate every hashtag in selection mode.
  The per-tag accessibility elements are kept alive instead of being rebuilt
  on every read, which previously left only the last hashtag reachable.
- The action bar's captions now scale with Dynamic Type and long labels wrap
  to two lines instead of shrinking to half size; the bar grows to match,
  capped at the largest accessibility text sizes, so the toolbar stays
  readable when system text is enlarged.

## [5.0.0] — 2026-07-01

A major release: hashtag clean-up is now decoupled from selection.

### Added
- `TapTextView.cleanedHashtags(in:)`, a static helper that returns a string with
  duplicate and invalid hashtags removed, so SwiftUI callers can tidy a bound
  value on demand.

### Changed
- **Clean-up is no longer automatic (breaking).** `beginSelection()` no longer
  removes duplicate or invalid hashtags, so entering selection mode never
  rewrites the text. Call `cleanUpHashtags()` explicitly when you want it. The
  `removesDuplicatesOnSelection` property and the matching `TapTagView`
  initializer parameter are removed.

## [4.0.0] — 2026-07-01

A major release. Two changes are breaking for consumers: the minimum toolchain
is now Swift 6.0 (Xcode 16+), and tag matching is case-insensitive. The runtime
deployment target remains iOS 15.

### Changed
- **Swift 6 language mode.** The package now builds under Swift 6 with complete
  strict concurrency; the UI-facing delegate and services protocols are annotated
  `@MainActor`. Building the package requires the Swift 6.0 toolchain (Xcode 16+);
  the iOS 15 deployment target is unchanged.
- **Tag matching is now case-insensitive everywhere.** Selecting and highlighting
  treat `#Sun` and `#sun` as the same tag, matching the case-insensitive dedupe
  the start-of-session clean-up already used. Previously selection/highlight were
  case-sensitive, which only diverged when clean-up was disabled.
- Selection-change VoiceOver announcements post at high priority on iOS 17+, so
  a quick run of tag toggles no longer drops announcements mid-utterance.

### Fixed
- **The action bar now tracks its presenting container.** It is hosted on the
  owning view controller's view instead of the window, so it sits correctly when
  the text view lives in a sheet, a split-view column, or a secondary scene
  rather than full screen.
- **Copy and cut no longer clear the pasteboard when nothing is selected.** Both
  are now no-ops with an empty selection, so they can't wipe the user's clipboard.

## [3.3.0] — 2026-06-29

### Changed
- The default haptic no longer skips when **Reduce Motion** is enabled — tactile
  feedback isn't motion. Callers who want it gated can still inject their own
  `TapTextViewServices`.

### Fixed
- **Edits preserve rich text:** grouping, deleting, and the start-of-session
  clean-up now operate on the attributed text, so caller-supplied fonts, colors,
  and links survive those actions (previously they were rebuilt as plain text).
- **Scroll no longer jumps:** tapping a tag in a long, scrolled text view keeps
  the scroll position instead of snapping to the top.
- Deleting a tag at the end of a line/string no longer leaves a dangling space.

### Performance
- The constant hashtag-token regex is compiled once and reused.

## [3.2.0] — 2026-06-25

### Added
- **Per-tag VoiceOver:** while a session is active, each hashtag is exposed as
  its own VoiceOver button whose value reflects selection; activating it toggles
  the tag like a tap. The core tap-to-select is now operable without sight.

## [3.1.0] — 2026-06-25

### Added
- **Injectable services:** haptics and VoiceOver announcements now go through
  an injectable `TapTextViewServices` (`textView.services`), defaulting to
  `LiveTapTextViewServices`. Lets callers silence/customize haptics and lets
  tests assert them with a fake.

### Changed
- The default haptic now respects **Reduce Motion** (skipped when enabled).

## [3.0.0] — 2026-06-25

### Added
- **Built-in localization (English + French):** all labels, captions, and
  VoiceOver strings ship localized via the package bundle; still overridable
  per instance through `Configuration`.

### Changed
- Captions shrink to fit longer locales (no truncation), and the text view is
  inset while the bar is shown so it never covers the last line.
- The bar's hosting controller is added to the view-controller tree so its
  confirmation alert presents reliably.

## [2.1.0] — 2026-06-25

### Added
- **SwiftUI adapter:** `TapTagView` (`UIViewRepresentable`) with `text` /
  `isSelecting` bindings, backed by the same UIKit engine.
- **Captioned action bar:** the bar is now a grouped, rounded card (`TagActionBar`,
  SwiftUI-hosted) whose buttons pair an icon with a small caption.
- **Delete confirmation:** tapping Delete asks for confirmation before removing
  the selected tags; Done finishes the session immediately.
- **Hashtag clean-up:** `cleanUpHashtags()` removes duplicate (case-insensitive)
  and invalid hashtags; runs automatically on `beginSelection()` unless
  `removesDuplicatesOnSelection` is set to `false`.

### Changed
- **Self-contained toolbar:** the view shows and hides the action bar itself.
  `addTagSelectorToolBar(viewController:)` is gone and the delegate is no longer
  needed to reveal the bar — just `makeTapTextViewButton()` (or
  `beginSelection()`). Destructive Delete is red, Done is prominent, and the
  highlight tint is applied.
- Action labels are short captions that double as VoiceOver labels (one string
  per action in `Configuration.accessibility`).
- Tightened the MVVM split: tag/text composition (grouping, the `#`-prefixed
  list) and the grouping session state now live in `TagSelectionViewModel`;
  the view only renders. Extracted view helpers and narrowed access control.

### Removed
- **Breaking:** the built-in placeholder, keyboard avoidance, and the info "?"
  button + alert — all the host app's concern. `Configuration` shrank to the
  highlight colors and accessibility strings.

## [2.0.0] — 2026-06-25

### Added
- Programmatic selection API: `selectTag(_:)`, `deselectTag(_:)`,
  `clearSelection()`, `selectedTagsInOrder`, and `isSelecting`.
- Programmatic action API: `copySelectedTags()`, `cutSelectedTags()`,
  `groupSelectedTags()`, `deleteSelectedTags()`.
- Programmatic session control: `beginSelection()` and `endSelection()`.
- `Configuration.selectedTagTextColor` for the highlighted text color.
- VoiceOver support: selection-change announcements and a selection hint.
- Public `makeToolbarItems()` so the actions can be placed anywhere.
- DocC catalog, a `CHANGELOG`, and a reproducible README demo GIF
  (`Scripts/record-gif.sh`).

### Changed
- **Breaking:** accessibility strings moved into `Configuration.accessibility`
  (e.g. `configuration.accessibility.selectButtonLabel`).
- Tapping captures the whole `#token` (e.g. `#c++`), not just the first word.
- Highlight and delete match tags as whole whitespace-delimited tokens.
- Compiled tag regexes are cached; the haptic generator is reused.

### Fixed
- Repeated grouping no longer fuses tags (`#y#x`).
- Caller-supplied text attributes (fonts, colors, links) survive highlighting.
- Keyboard-avoidance and placeholder observers are no longer duplicated.
- Tags ending in punctuation are highlighted and deleted correctly.

## [1.1.0]
- Built-in placeholder and keyboard avoidance.

## [1.0.0]
- Initial release: tappable hashtag selection for any `UITextView`.
