import XCTest
@testable import KeyPaletteCore

final class EmojiTests: XCTestCase {
    static let index: EmojiIndex = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Data/emoji-en.tsv")
        let i = EmojiIndex.load(url)!
        i.commonWords = Set(Fixtures.words.prefix(300))
        return i
    }()

    func testCategoriesInTheSystemOrder() {
        let names = Self.index.categories.map(\.name)
        XCTAssertEqual(names.first, "Smileys & Emotion")
        XCTAssertEqual(names.last, "Flags")
        XCTAssertEqual(names.count, 9)
        XCTAssertGreaterThan(Self.index.entries.count, 1800)
        XCTAssertEqual(Self.index.categories.map(\.emoji.count).reduce(0, +), Self.index.entries.count)
    }

    func testWordsFindTheirEmoji() {
        let i = Self.index
        XCTAssertEqual(i.emoji(for: "pizza"), "🍕")
        XCTAssertEqual(i.emoji(for: "Pizza"), "🍕")
        XCTAssertEqual(i.emoji(for: "rocket"), "🚀")
        XCTAssertEqual(i.emoji(for: "cats"), "🐱", "plural")
        XCTAssertEqual(i.emoji(for: "love"), "❤️")
        XCTAssertEqual(i.emoji(for: "thanks"), "🙏")
    }

    func testCommonWordsDontPickNoise() {
        let i = Self.index
        for w in ["you", "the", "and", "with", "not", "out", "see", "way", "one", "two", "times", "heard"] {
            XCTAssertNil(i.emoji(for: w), w)
        }
    }

    func testRecentsAreNewestFirstAndCapped() {
        var r = EmojiRecents()
        r.use("🍕"); r.use("🚀"); r.use("🍕")
        XCTAssertEqual(r.list, ["🍕", "🚀"])
        for n in 0..<40 { r.use(String(UnicodeScalar(0x1F600 + n)!)) }
        XCTAssertEqual(r.list.count, EmojiRecents.max)
        XCTAssertEqual(r.list.first, String(UnicodeScalar(0x1F600 + 39)!))
        let data = try! JSONEncoder().encode(r)
        XCTAssertEqual(try! JSONDecoder().decode(EmojiRecents.self, from: data), r)
    }

    func field() -> Field {
        let f = Field()
        f.session.emoji = Self.index
        return f
    }

    func testTheBarOffersTheEmojiForTheWordBeingTyped() {
        let f = field()
        f.type("I want pizza")
        let s = f.session.suggestions(before: f.text)
        XCTAssertEqual(s.last?.kind, .emoji)
        XCTAssertEqual(s.last?.value, "🍕")
        XCTAssertLessThanOrEqual(s.count, 3)
        // Tapping it replaces the word, as the system keyboard does
        f.apply(f.session.accept(s.last!, before: f.text))
        XCTAssertEqual(f.text, "I want 🍕 ")
    }

    func testAfterTheSpaceItGoesAfterTheWord() {
        let f = field()
        f.type("pizza ")
        let s = f.session.suggestions(before: f.text)
        let e = s.first { $0.kind == .emoji }
        XCTAssertEqual(e?.value, "🍕")
        f.apply(f.session.accept(e!, before: f.text))
        XCTAssertEqual(f.text, "pizza 🍕 ")
    }

    func testNoEmojiForOrdinaryWordsOrWithoutTheIndex() {
        let f = field()
        f.type("with")
        XCTAssertFalse(f.session.suggestions(before: f.text).contains { $0.kind == .emoji })
        let plain = Field()
        plain.type("pizza")
        XCTAssertFalse(plain.session.suggestions(before: plain.text).contains { $0.kind == .emoji })
    }
}
