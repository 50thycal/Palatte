import XCTest
@testable import KeyPaletteCore

final class SelectionTests: XCTestCase {
    /// Apply edits to a field with a caret: (before, after) -> (before, after).
    func apply(_ edits: [Edit], _ before: String, _ after: String) -> (String, String) {
        var b = before, a = after
        for e in edits {
            // the host applies delete, insert, then caret moves
            b = String(b.dropLast(e.delete)) + e.insert
            if e.cursorBack > 0 { a = String(b.suffix(e.cursorBack)) + a; b = String(b.dropLast(e.cursorBack)) }
            if e.cursorForward > 0 { b += String(a.prefix(e.cursorForward)); a = String(a.dropFirst(e.cursorForward)) }
        }
        return (b, a)
    }

    func testWordScope() {
        XCTAssertEqual(Selector.select(.word, before: "send the sh", after: "ip now").text, "ship", "inside a word")
        XCTAssertEqual(Selector.select(.word, before: "send the ship ", after: "").text, "ship ", "just after a word")
        XCTAssertEqual(Selector.select(.word, before: "", after: "  hello there").text, "  hello", "at the start")
        XCTAssertEqual(Selector.select(.word, before: "it's don", after: "'t").text, "don't")
    }

    func testSentenceScope() {
        let s = Selector.select(.sentence, before: "First one. Second sen", after: "tence here! Third.")
        XCTAssertEqual(s.text, "Second sentence here!")
        XCTAssertEqual(s.back, "Second sen".count)
        XCTAssertEqual(Selector.select(.sentence, before: "No end yet", after: "").text, "No end yet")
        XCTAssertEqual(Selector.select(.sentence, before: "Q? \"Quoted", after: ".\" More").text, "\"Quoted.\"")
    }

    func testParagraphAndAll() {
        XCTAssertEqual(Selector.select(.paragraph, before: "line one\nline tw", after: "o\nline three").text, "line two")
        XCTAssertEqual(Selector.select(.all, before: "abc ", after: "def").text, "abc def")
    }

    func testDraggingGrowsAndShrinksByWords() {
        let before = "one two three four", after = " five six"
        var s = Selector.select(.word, before: before, after: after)
        XCTAssertEqual(s.text, "four")
        s = Selector.adjust(s, edge: .start, words: 2, before: before, after: after)
        XCTAssertEqual(s.text, "two three four")
        s = Selector.adjust(s, edge: .start, words: -1, before: before, after: after)
        XCTAssertEqual(s.text, "three four")
        s = Selector.adjust(s, edge: .end, words: 1, before: before, after: after)
        XCTAssertEqual(s.text, "three four five")
        // Never shrinks past the caret
        s = Selector.adjust(s, edge: .start, words: -9, before: before, after: after)
        s = Selector.adjust(s, edge: .end, words: -9, before: before, after: after)
        XCTAssertEqual(s.text, "")
    }

    func testReplaceAcrossTheCaret() {
        let s = Selector.select(.word, before: "send the sh", after: "ip now")
        let (b, a) = apply(Selector.replace(s, with: "boat"), "send the sh", "ip now")
        XCTAssertEqual(b + "|" + a, "send the boat| now")
        let (b2, a2) = apply(Selector.replace(s, with: ""), "send the sh", "ip now")
        XCTAssertEqual(b2 + "|" + a2, "send the | now")
    }

    func testSystemSelectionIsReplacedByTheField() {
        XCTAssertEqual(Selector.replace(.system("hello"), with: "HELLO"), [Edit(insert: "HELLO")])
        XCTAssertEqual(Selector.replace(.system("hello"), with: ""), [Edit(delete: 1)])
    }

    func testSessionActions() {
        let fixer = Fixer(engine: Fixtures.engine())
        let s = SelectSession(before: "I think teh shi", after: "p sails.")
        s.setScope(.sentence)
        XCTAssertEqual(s.selection.text, "I think teh ship sails.")
        let copy = s.perform(.copy, fixer: fixer)
        XCTAssertEqual(copy.copied, "I think teh ship sails.")
        XCTAssertTrue(copy.edits.isEmpty)
        let fix = s.perform(.fix, fixer: fixer)
        let (b, a) = apply(fix.edits, "I think teh shi", "p sails.")
        XCTAssertEqual(b + "|" + a, "I think the ship sails.|")
        let cut = SelectSession(before: "keep this", after: "").perform(.cut, fixer: fixer)
        XCTAssertEqual(cut.copied, "this")
        XCTAssertEqual(apply(cut.edits, "keep this", "").0, "keep ")
    }

    func testChangeCaseCyclesAndStaysOpen() {
        let fixer = Fixer(engine: Fixtures.engine())
        var b = "say hello", a = ""
        let s = SelectSession(before: b, after: a)
        var r = s.perform(.changeCase, fixer: fixer)
        XCTAssertTrue(r.staysOpen)
        (b, a) = apply(r.edits, b, a)
        XCTAssertEqual(b, "say Hello")
        XCTAssertEqual(s.selection.text, "Hello")
        r = s.perform(.changeCase, fixer: fixer)
        (b, a) = apply(r.edits, b, a)
        XCTAssertEqual(b, "say HELLO")
    }

    func testStartsOnTheSystemSelection() {
        let s = SelectSession(before: "", after: "", systemSelection: "picked text")
        XCTAssertTrue(s.selection.isSystem)
        XCTAssertEqual(s.perform(.copy, fixer: Fixer(engine: Fixtures.engine())).copied, "picked text")
    }

    func testClipStore() {
        var c = ClipStore()
        c.add("one"); c.add("two"); c.add("one"); c.add("   ")
        XCTAssertEqual(c.clips, ["one", "two"])
        for i in 0..<30 { c.add("clip \(i)") }
        XCTAssertEqual(c.clips.count, ClipStore.max)
        c.add(String(repeating: "x", count: 9000))
        XCTAssertEqual(c.clips.first?.count, ClipStore.maxLength)
        XCTAssertEqual(ClipStore.preview("a long line of text\nthat goes on and on", length: 12), "a long line…")
        let data = try! JSONEncoder().encode(c)
        XCTAssertEqual(try! JSONDecoder().decode(ClipStore.self, from: data), c)
    }
}

final class SelectionPreviewTests: XCTestCase {
    func testPreviewShowsTheSelectionInItsPlace() {
        let s = SelectSession(before: "we sail at dawn and the sh", after: "ip leaves port today")
        let p = s.preview()
        XCTAssertEqual(p.selected, "ship")
        XCTAssertEqual(p.before, "we sail at dawn and the ")
        XCTAssertEqual(p.after, " leaves port today")
    }

    func testLongContextIsCutAtAWord() {
        let s = SelectSession(before: String(repeating: "alpha beta ", count: 10) + "word", after: " " + String(repeating: "gamma delta ", count: 10))
        let p = s.preview(around: 20)
        XCTAssertTrue(p.before.hasPrefix("…"))
        XCTAssertTrue(p.after.hasSuffix("…"))
        XCTAssertFalse(p.before.dropFirst().hasPrefix(" "))
        XCTAssertLessThanOrEqual(p.before.count, 21)
        XCTAssertEqual(p.selected, "word")
    }

    func testSystemSelectionHasNoContext() {
        let p = SelectSession(before: "x", after: "y", systemSelection: "picked").preview()
        XCTAssertEqual(p.before + "|" + p.selected + "|" + p.after, "|picked|")
    }
}
