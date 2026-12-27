import XCTest
import AppKit
@testable import VOComeAgain

final class PhraseHistoryTests: XCTestCase {
    private func history(_ phrases: String..., limit: Int = 500) -> PhraseHistory {
        var history = PhraseHistory(limit: limit)
        phrases.forEach { history.note($0) }
        return history
    }

    func testNewestIsLast() {
        XCTAssertEqual(history("one", "two").document, "one\ntwo")
    }

    func testTypedLettersAreLeftOut() {
        XCTAssertEqual(history("c", "copy", "5").document, "copy\n5")
    }

    func testEachPhraseIsOneLine() {
        XCTAssertEqual(history("Save\nbutton\n").document, "Save button")
    }

    func testRepeatedReadsAddOnePhrase() {
        XCTAssertEqual(history("one", "one", "one").phrases.count, 1)
    }

    func testSamePhraseLaterIsKept() {
        XCTAssertEqual(history("one", "two", "one").phrases.count, 3)
    }

    func testBlankPhrasesAreIgnored() {
        XCTAssertTrue(history("", " \n").phrases.isEmpty)
    }

    func testOldestAreDroppedAtTheLimit() {
        XCTAssertEqual(history("one", "two", "three", limit: 2).phrases.map(\.text), ["two", "three"])
    }

    func testSpeechFromAPauseIsNotAdded() {
        var history = history("one")
        history.skip("private")
        history.note("private")
        history.note("two")
        XCTAssertEqual(history.phrases.map(\.text), ["one", "two"])
    }
}

final class VoiceOverScriptingTests: XCTestCase {
    func testReadsCodesFromADictionary() {
        let xml = """
        <dictionary><suite name="s" code="abcd">
        <class name="other" code="othr"><property name="content" code="nope" type="text"/></class>
        <class name="phrase object" code="phrs"><property name="content" code="pcnt" type="text"/></class>
        <class name="application" code="capp"><property name="last phrase" code="lstp" type="phrase object"/></class>
        </suite></dictionary>
        """
        let codes = LastPhraseCodes(dictionary: Data(xml.utf8))
        XCTAssertEqual(codes?.lastPhrase, fourCharCode("lstp"))
        XCTAssertEqual(codes?.content, fourCharCode("pcnt"))
    }

    func testDictionaryWithoutLastPhraseIsRefused() {
        XCTAssertNil(LastPhraseCodes(dictionary: Data("<dictionary/>".utf8)))
    }
}

final class ShortcutTests: XCTestCase {
    func testDefaultAvoidsVoiceOverKeys() {
        let flags = Shortcut.defaultShortcut.flags
        XCTAssertFalse(flags.contains(.control) && flags.contains(.option))
        XCTAssertEqual(Shortcut.defaultShortcut.spokenString, "Control Command Grave Accent")
    }
}

final class HistoryWindowTests: XCTestCase {
    private var controller: HistoryWindowController!
    private var text: HistoryTextView { controller.textView }
    private var savedClipboard: String?

    override func setUp() {
        savedClipboard = NSPasteboard.general.string(forType: .string)
        controller = HistoryWindowController()
        ["Trash button", "Inbox, 3 unread", "Send button"].forEach { controller.add($0, isNew: true) }
        controller.openAtNewest()
    }

    override func tearDown() {
        controller.window?.close()
        NSPasteboard.general.clearContents()
        if let savedClipboard { NSPasteboard.general.setString(savedClipboard, forType: .string) }
    }

    private var copied: String? {
        text.copy(nil as Any?)
        return NSPasteboard.general.string(forType: .string)
    }

    func testOpensOnTheNewestLineAndCopiesIt() {
        XCTAssertTrue(controller.window?.firstResponder === text)
        XCTAssertEqual(copied, "Send button")
    }

    func testUpArrowMovesOneLine() {
        text.doCommand(by: #selector(NSResponder.moveUp(_:)))
        XCTAssertEqual(copied, "Inbox, 3 unread")
    }

    func testSelectsLinesWordsAndCharacters() {
        text.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
        XCTAssertEqual(copied, "S")
        text.doCommand(by: #selector(NSResponder.moveWordRightAndModifySelection(_:)))
        XCTAssertEqual(copied, "Send")
        text.doCommand(by: #selector(NSResponder.moveToBeginningOfLine(_:)))
        text.doCommand(by: #selector(NSResponder.moveUp(_:)))
        text.doCommand(by: #selector(NSResponder.moveDownAndModifySelection(_:)))
        XCTAssertEqual(copied, "Inbox, 3 unread\n")
    }

    func testCannotBeChangedByTyping() {
        text.insertText("x", replacementRange: text.selectedRange())
        text.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        XCTAssertEqual(text.string, "Trash button\nInbox, 3 unread\nSend button")
    }

    func testNewSpeechDoesNotMoveTheCaret() {
        text.doCommand(by: #selector(NSResponder.moveUp(_:)))
        controller.add("Later", isNew: true)
        XCTAssertEqual(copied, "Inbox, 3 unread")
    }

    func testCaretStaysOnItsLineWhenTheOldestLinesGo() {
        for number in 0..<499 { controller.add("Line \(number)", isNew: true) }
        XCTAssertEqual(controller.history.phrases.count, 500)
        XCTAssertEqual(copied, "Send button")
    }

    /// Command Delete in the Find field deletes what was typed there.
    func testClearHistoryIsOffWhileTypingInFind() throws {
        let window = try XCTUnwrap(controller.window)
        let clear = NSMenuItem(title: "Clear History", action: #selector(HistoryWindowController.clearHistory(_:)), keyEquivalent: "")
        window.makeFirstResponder(text)
        XCTAssertTrue(controller.validateMenuItem(clear))

        let find = NSTextField(frame: NSRect(x: 0, y: 0, width: 100, height: 22))
        window.contentView?.addSubview(find)
        XCTAssertTrue(window.makeFirstResponder(find))
        XCTAssertFalse(controller.validateMenuItem(clear))

        window.makeFirstResponder(text)
        controller.clearHistory(nil)
        XCTAssertFalse(controller.validateMenuItem(clear), "There is nothing left to clear")
    }
}
