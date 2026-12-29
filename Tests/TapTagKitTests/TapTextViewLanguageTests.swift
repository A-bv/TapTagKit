import UIKit
import XCTest
@testable import TapTagKit

/// The content language carried by the text itself, which VoiceOver uses to pick the voice
/// for a line read with the finger.
@MainActor
final class TapTextViewLanguageTests: XCTestCase {
    private func makeTextView(language: String?) -> TapTextView {
        let textView = TapTextView(frame: CGRect(x: 0, y: 0, width: 320, height: 240))
        textView.configuration.accessibility.language = language
        return textView
    }

    /// The language of each run of `text`, in order; "none" where it has none.
    private func languages(of text: NSAttributedString) -> [String] {
        var found: [String] = []
        text.enumerateAttribute(
            .accessibilitySpeechLanguage, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            found.append(value as? String ?? "none")
        }
        return found
    }

    func testLanguage_coversTheTextHoweverItArrives() {
        let textView = makeTextView(language: "en")

        textView.text = "#sun and #rain"
        XCTAssertEqual(languages(of: textView.attributedText), ["en"], "text assigned as a string")

        textView.attributedText = NSAttributedString(string: "#sea #sky")
        XCTAssertEqual(languages(of: textView.attributedText), ["en"], "text assigned with attributes")

        textView.selectedRange = NSRange(location: 4, length: 0)
        textView.insertText(" #new")
        XCTAssertEqual(textView.text, "#sea #new #sky")
        XCTAssertEqual(languages(of: textView.attributedText), ["en"], "typed text")
        XCTAssertEqual(textView.selectedRange, NSRange(location: 9, length: 0), "the caret follows the typing")
    }

    func testLanguage_followsTheConfiguration_andIsOffByDefault() {
        let textView = makeTextView(language: nil)
        textView.text = "#sun and #rain"
        XCTAssertEqual(languages(of: textView.attributedText), ["none"], "the text is untouched by default")

        textView.configuration.accessibility.language = "en"
        XCTAssertEqual(languages(of: textView.attributedText), ["en"])
        textView.configuration.accessibility.language = "fr"
        XCTAssertEqual(languages(of: textView.attributedText), ["fr"])
        textView.configuration.accessibility.language = nil
        XCTAssertEqual(languages(of: textView.attributedText), ["none"])
    }

    func testLanguage_survivesASelection_andLeavesTheColorsAlone() {
        let textView = makeTextView(language: "en")
        textView.text = "#sun and #rain"
        textView.beginSelection()
        textView.selectTag("sun")

        XCTAssertEqual(languages(of: textView.attributedText), ["en"])
        XCTAssertEqual(
            textView.attributedText.attribute(.backgroundColor, at: 0, effectiveRange: nil) as? UIColor,
            textView.configuration.tagHighlightColor, "the selected tag keeps its highlight")

        textView.groupSelectedTags()
        XCTAssertEqual(languages(of: textView.attributedText), ["en"], "rewritten text is covered too")
        textView.endSelection()
        XCTAssertEqual(languages(of: textView.attributedText), ["en"])
    }

    func testLanguage_neverReachesTheCleanText_andKeepsTheAppsOwn() {
        let textView = makeTextView(language: "en")
        let own = NSMutableAttributedString(string: "#sol #sun")
        own.addAttribute(.accessibilitySpeechLanguage, value: "es", range: NSRange(location: 0, length: 4))
        textView.attributedText = own

        XCTAssertEqual(languages(of: textView.attributedText), ["es", "en"], "the app's own language wins")
        XCTAssertEqual(languages(of: textView.cleanAttributedText), ["es", "none"],
                       "the app gets back only what it set")
    }

    /// The characters of `text` that are spoken as "hashtag".
    private func charactersSpokenAsHashtag(in text: NSAttributedString) -> [String] {
        var found: [String] = []
        text.enumerateAttribute(
            .accessibilitySpeechIPANotation, in: NSRange(location: 0, length: text.length)) { value, run, _ in
            guard value as? String == TapTextView.spokenHash else { return }
            found.append((text.string as NSString).substring(with: run))
        }
        return found
    }

    func testHash_isSpokenAsHashtagInEnglish_andTheTextKeepsItsSymbol() {
        let textView = makeTextView(language: "en-US")
        textView.text = "#sun and #rain"
        XCTAssertEqual(charactersSpokenAsHashtag(in: textView.attributedText), ["#", "#"])
        XCTAssertEqual(textView.text, "#sun and #rain", "the visible text is unchanged")
        XCTAssertEqual(charactersSpokenAsHashtag(in: textView.cleanAttributedText), [],
                       "the app gets its text back without the pronunciation")

        textView.beginSelection()
        textView.selectTag("rain")
        textView.groupSelectedTags()
        textView.endSelection()
        XCTAssertEqual(charactersSpokenAsHashtag(in: textView.attributedText), ["#", "#"],
                       "a rewrite keeps one pronunciation per symbol")
    }

    /// A letter typed after a `#` inherits its attributes; it must still be spoken as itself.
    func testHash_doesNotSpreadToTheLettersTypedAfterIt() {
        let textView = makeTextView(language: "en")
        for character in ["#", "s", "u", "n", " ", "#", "a"] { textView.insertText(character) }

        XCTAssertEqual(textView.text, "#sun #a")
        XCTAssertEqual(charactersSpokenAsHashtag(in: textView.attributedText), ["#", "#"])
        XCTAssertEqual(languages(of: textView.cleanAttributedText), ["none"],
                       "typed text leaves no language mark in the clean text")
        XCTAssertEqual(charactersSpokenAsHashtag(in: textView.cleanAttributedText), [])
    }

    func testHash_isLeftAlone_outsideEnglishOrWithTheAppsOwnWord() {
        for language in [nil, "fr"] as [String?] {
            let textView = makeTextView(language: language)
            textView.text = "#sun"
            XCTAssertEqual(charactersSpokenAsHashtag(in: textView.attributedText), [])
        }
        let textView = makeTextView(language: "en")
        textView.text = "#sun"
        textView.configuration.accessibility.spokenHashtagWord = "tag"
        XCTAssertEqual(charactersSpokenAsHashtag(in: textView.attributedText), [])
    }

    func testLanguage_doesNotBreakUndo() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 240))
        let textView = makeTextView(language: "en")
        textView.text = "#sun"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        XCTAssertTrue(textView.becomeFirstResponder())
        textView.selectedRange = NSRange(location: 4, length: 0)
        textView.insertText(" #new")
        let undoManager = try XCTUnwrap(textView.undoManager)
        XCTAssertTrue(undoManager.canUndo)

        undoManager.undo()
        XCTAssertEqual(textView.text, "#sun", "undo takes the typing back")
        undoManager.redo()
        XCTAssertEqual(textView.text, "#sun #new")
        XCTAssertEqual(languages(of: textView.attributedText), ["en"])
    }
}
