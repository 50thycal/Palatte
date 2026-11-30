import XCTest
@testable import KeyPaletteCore

/// Typos that are themselves words ("jut" for "just", "form" for "from"): fixed only on
/// evidence of how the person writes, never on frequency alone.
final class RealWordTypoTests: XCTestCase {
    func field(trained sentence: String, times: Int) -> Field {
        let f = Field()
        f.brain.engine.history = TypingHistory()
        for _ in 0..<times { f.type(sentence + " ") }
        f.text = ""
        f.session.reset()
        return f
    }

    func testARareWordTypoIsFixedFromHistory() {
        let f = field(trained: "I just want it.", times: 4)
        f.type("I jut ")
        XCTAssertEqual(f.text, "I just ")
    }

    func testACommonWordTypoIsFixedFromHistory() {
        let f = field(trained: "a message from the ship.", times: 4)
        f.type("a message form ")
        XCTAssertEqual(f.text, "a message from ")
    }

    func testNothingChangesWithoutHistory() {
        let f = Field()
        f.type("I jut out. a message form ")
        XCTAssertEqual(f.text, "I jut out. a message form ")
    }

    func testOneSightingIsNotEnough() {
        let f = field(trained: "a message from the ship.", times: 1)
        f.type("a message form ")
        XCTAssertEqual(f.text, "a message form ")
    }

    func testAWordUsedInThisPlaceIsLeftAlone() {
        let f = Field()
        f.brain.engine.history = TypingHistory()
        for _ in 0..<4 { f.type("fill the form now. fill the from field. ") }
        f.text = ""
        f.session.reset()
        f.type("fill the form ")
        XCTAssertEqual(f.text, "fill the form ", "the person writes 'the form': it's not a typo here")
    }

    func testTheirOwnWordsAreNeverTouched() {
        let f = field(trained: "I just want it.", times: 4)
        f.brain.engine.learned.insert("jut")
        f.type("I jut ")
        XCTAssertEqual(f.text, "I jut ")
    }

    func testBackspaceUndoesItAndKeepsTheWord() {
        let f = field(trained: "I just want it.", times: 4)
        f.type("I jut ")
        XCTAssertEqual(f.text, "I just ")
        // Backspace right after undoes it, and the host keeps the word (as the keyboard does)
        let undo = f.session.backspace(before: f.text)
        f.apply(undo)
        if let w = undo.learned { f.brain.engine.learned.insert(w.lowercased()) }
        XCTAssertEqual(f.text, "I jut")
        f.type(" ")
        XCTAssertEqual(f.text, "I jut ", "after an undo the word is theirs")
    }
}
