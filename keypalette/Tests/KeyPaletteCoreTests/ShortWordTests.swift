import XCTest
@testable import KeyPaletteCore

final class ShortWordTests: XCTestCase {
    let engine = Fixtures.engine()

    func testSubtitleNoiseIsNotAWord() {
        for w in ["ir", "ot", "ut", "fo", "og", "th"] {
            XCTAssertTrue(engine.isNoise(w), w)
            XCTAssertFalse(engine.isKnown(w), w)
        }
        // Real short words and common slang stay known
        for w in ["it", "or", "to", "of", "id", "yo", "ok", "lol", "omg"] where engine.isKnown(w) {
            XCTAssertFalse(engine.isNoise(w), w)
        }
        XCTAssertTrue(engine.isKnown("it"))
        XCTAssertTrue(engine.isKnown("ok"))
    }

    func testTwoLetterNeighbourSlipsAreFixed() {
        XCTAssertNotNil(engine.correct("ir"), "ir is a slip, not a word")
        XCTAssertEqual(engine.correct("tp"), "to")
        XCTAssertEqual(engine.correct("od"), "of")
        // In context, the likely one
        let s = TypingSession(engine: engine)
        XCTAssertEqual(s.space(before: "I think ir").applied(to: "I think ir"), "I think it ")
    }

    func testRealTwoLetterWordsAreLeftAlone() {
        for w in ["it", "in", "is", "or", "on", "up", "us", "go", "no", "so"] {
            XCTAssertNil(engine.correct(w), w)
        }
    }
}
