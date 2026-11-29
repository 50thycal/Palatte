import XCTest
@testable import KeyPaletteCore

final class WordDeleteTests: XCTestCase {
    func testDeletesTheLastWord() {
        XCTAssertEqual(WordDelete.count(before: "hello world"), 5)
    }

    func testDeletesTheSpacesAfterTheWordToo() {
        XCTAssertEqual(WordDelete.count(before: "hello world  "), 7)
    }

    func testPunctuationRunIsOneWord() {
        XCTAssertEqual(WordDelete.count(before: "wait..."), 3)
        XCTAssertEqual(WordDelete.count(before: "wait... "), 4)
    }

    func testApostropheStaysInsideAWord() {
        XCTAssertEqual(WordDelete.count(before: "I said don't"), 5)
        XCTAssertEqual(WordDelete.count(before: "it\u{2019}s"), 4)
    }

    func testEmptyAndOnlySpaces() {
        XCTAssertEqual(WordDelete.count(before: ""), 0)
        XCTAssertEqual(WordDelete.count(before: "   "), 3)
    }

    func testAppliedToTheText() {
        let before = "send the ship"
        XCTAssertEqual(Edit(delete: WordDelete.count(before: before)).applied(to: before), "send the ")
    }
}

final class AccentsTests: XCTestCase {
    func testVariants() {
        XCTAssertTrue(Accents.variants(for: "e").contains("é"))
        XCTAssertTrue(Accents.variants(for: "n").contains("ñ"))
        XCTAssertEqual(Accents.variants(for: "q"), [])
        XCTAssertEqual(Accents.variants(for: "ab"), [])
    }

    func testUppercaseVariants() {
        XCTAssertTrue(Accents.variants(for: "e", uppercase: true).contains("É"))
        XCTAssertTrue(Accents.variants(for: "S", uppercase: true).contains("ẞ"), "not SS")
        XCTAssertFalse(Accents.variants(for: "s", uppercase: true).contains("SS"))
    }

    func testUppercaseLetterStillFindsVariants() {
        XCTAssertFalse(Accents.variants(for: "E").isEmpty)
    }
}
