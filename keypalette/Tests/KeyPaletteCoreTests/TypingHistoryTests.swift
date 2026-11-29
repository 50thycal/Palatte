import XCTest
@testable import KeyPaletteCore

final class TypingHistoryTests: XCTestCase {
    func type(_ text: String, into f: Field) { f.type(text) }

    func field() -> Field {
        let f = Field()
        f.brain.engine.history = TypingHistory()
        return f
    }

    func testRecordsOneWordLate() {
        let h = TypingHistory()
        h.recordCommit(textBefore: "hello ")
        XCTAssertTrue(h.isEmpty, "the word just finished isn't recorded yet: it may still be deleted")
        h.recordCommit(textBefore: "hello world ")
        XCTAssertEqual(h.data.words["hello"], 1)
        XCTAssertNil(h.data.words["world"])
        h.recordCommit(textBefore: "hello world again ")
        XCTAssertEqual(h.data.bigrams["hello"]?["world"], 1)
    }

    func testNoPairsAcrossSentences() {
        let h = TypingHistory()
        h.recordCommit(textBefore: "Done. Next one ")
        h.recordCommit(textBefore: "Done. Next one two ")
        XCTAssertEqual(h.data.words["next"], 1)
        XCTAssertNil(h.data.bigrams["done"], "no pair across a full stop")
        XCTAssertEqual(h.data.bigrams["next"]?["one"], 1)
    }

    func testSkipsNumbersAndLinks() {
        XCTAssertFalse(TypingHistory.isLearnable("abc123"))
        XCTAssertFalse(TypingHistory.isLearnable(String(repeating: "x", count: 30)))
        XCTAssertFalse(TypingHistory.isLearnable("q"))
        XCTAssertTrue(TypingHistory.isLearnable("I"))
        XCTAssertTrue(TypingHistory.isLearnable("don't"))
    }

    func testHistoryFixesAnAmbiguousSlipInContext() {
        let f = field()
        // Without history, "wnat" becomes "what"
        XCTAssertEqual(f.brain.engine.correct("wnat"), "what")
        for _ in 0..<4 { type("I want it. ", into: f) }
        f.text = ""
        f.session.reset()
        type("I wnat ", into: f)
        XCTAssertEqual(f.text, "I want ")
    }

    func testPredictsTheNextWordFromHistory() {
        let f = field()
        for _ in 0..<3 { type("see you tomorrow at noon. ", into: f) }
        f.text = ""
        type("see you ", into: f)
        XCTAssertEqual(f.session.suggestions(before: f.text).first(where: \.primary)?.value, "tomorrow")
    }

    func testAWordTypedThreeTimesIsLearned() {
        let f = field()
        // "zorbify" isn't a word and has no close correction: it's left alone, and learned
        XCTAssertNil(f.brain.engine.correct("zorbify"))
        XCTAssertFalse(f.brain.engine.isKnown("zorbify"))
        for _ in 0..<3 { type("we zorbify it ", into: f) }
        XCTAssertTrue(f.brain.engine.isKnown("zorbify"))
    }

    func testLearningCanBeTurnedOff() {
        let f = field()
        f.session.learning = false
        type("one two three four ", into: f)
        XCTAssertTrue(f.brain.engine.history!.isEmpty)
    }

    func testPruningKeepsItBoundedAndKeepsLearnedWords() {
        let h = TypingHistory()
        h.maxEntries = 300
        for _ in 0..<5 { h.recordCommit(textBefore: "keep me ") ; h.recordCommit(textBefore: "keep me now ") }
        var text = ""
        for i in 0..<2000 {
            text += "w\(String(UnicodeScalar(97 + i % 26)!))\(String(UnicodeScalar(97 + (i / 26) % 26)!)) "
            h.recordCommit(textBefore: String(text.suffix(200)))
        }
        let entries = h.data.words.count + h.data.bigrams.values.reduce(0) { $0 + $1.count }
            + h.data.trigrams.values.reduce(0) { $0 + $1.count }
        XCTAssertLessThan(entries, 2 * h.maxEntries)
        XCTAssertTrue(h.isLearned("me"), "learned words survive pruning")
    }

    func testSavesAndLoads() {
        let h = TypingHistory()
        h.recordCommit(textBefore: "good morning team ")
        h.recordCommit(textBefore: "good morning team today ")
        let copy = TypingHistory(json: h.json())
        XCTAssertEqual(copy?.data, h.data)
        XCTAssertNil(TypingHistory(json: Data("nope".utf8)))
    }
}

final class SystemLexiconTests: XCTestCase {
    func testContactNamesAreNeverCorrected() {
        let f = Field()
        XCTAssertNotNil(f.brain.engine.correct("zandra"), "corrected before the contacts arrive")
        f.brain.setSystemLexicon([("Zandra", "Zandra"), ("Mary Ann", "Mary Ann")])
        XCTAssertNil(f.brain.engine.correct("zandra"))
        XCTAssertTrue(f.brain.engine.isKnown("mary"))
    }

    func testTextReplacementsExpand() {
        let f = Field()
        f.brain.setSystemLexicon([("omw", "On my way!")])
        f.type("omw ")
        XCTAssertEqual(f.text, "On my way! ")
    }

    func testAProfileShortcutWinsAClash() {
        let p = Profile(id: "p", name: "P", shortcuts: [ShortcutEntry(trigger: "omw", expansion: "on my way to the ship")])
        let f = Field(profile: p)
        f.brain.setSystemLexicon([("omw", "On my way!")])
        f.type("omw ")
        XCTAssertEqual(f.text, "on my way to the ship ")
    }
}

final class TypingHistoryStoreTests: XCTestCase {
    func testRoundTripAndReset() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TypingHistoryStore(url: dir.appendingPathComponent("h.json"))
        XCTAssertTrue(store.load().isEmpty, "nothing saved yet")
        let h = TypingHistory()
        h.recordCommit(textBefore: "fair winds ")
        h.recordCommit(textBefore: "fair winds ahead ")
        store.save(h.json())
        XCTAssertEqual(store.load().data, h.data)
        store.delete()
        XCTAssertTrue(store.load().isEmpty)
    }

    func testSettings() {
        let defaults = UserDefaults(suiteName: "kp-hist-\(UUID().uuidString)")!
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(directory: dir, defaults: defaults)
        XCTAssertTrue(store.learnTyping, "on by default")
        store.learnTyping = false
        XCTAssertFalse(store.learnTyping)
        XCTAssertNil(store.typingHistoryResetAt)
        let t = Date(timeIntervalSince1970: 1_900_000_000)
        store.requestTypingHistoryReset(at: t)
        XCTAssertEqual(store.typingHistoryResetAt, t)
    }
}
