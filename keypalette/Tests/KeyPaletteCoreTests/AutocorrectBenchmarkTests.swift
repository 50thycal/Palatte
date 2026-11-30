import XCTest
@testable import KeyPaletteCore

/// Autocorrect quality, measured. Release builds only (it corrects ~2,300 words;
/// CI runs it in the release step):
///   swift test -c release -Xswiftc -enable-testing --filter AutocorrectBenchmark
///
/// - `misspellings.tsv`: common misspellings, a poor speller's and a fast typist's.
///   Autocorrect v2 was tuned on this list.
/// - `misspellings-heldout.tsv`: written before tuning and never tuned on, so it
///   shows whether a change generalises.
/// - Slips: common words with one simulated fast-typing slip (seeded).
///
/// The floors sit just under v2's scores, so a regression fails. Raise them as it improves.
final class AutocorrectBenchmarkTests: XCTestCase {
    struct Score { var right = 0, wrongFix = 0, leftAlone = 0, total = 0; var fails: [String] = [] }

    static func misspellings(_ file: String, engine: LanguageEngine) throws -> Score {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(file)")
        var s = Score()
        var seen = Set<String>()
        for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") where !line.hasPrefix("#") {
            let f = line.split(separator: "\t").map(String.init)
            guard f.count == 3, seen.insert(f[0]).inserted else { continue }
            // "correct" and "variant" (UK spellings) must be left as typed
            let want = f[2] == "correct" || f[2] == "variant" ? f[0] : f[1]
            s.total += 1
            let got = engine.correct(f[0]) ?? f[0]
            if got.lowercased() == want.lowercased() { s.right += 1 } else {
                if got == f[0] { s.leftAlone += 1 } else { s.wrongFix += 1 }
                s.fails.append("\(f[0])→\(got == f[0] ? "(kept)" : got) want \(want)")
            }
        }
        return s
    }

    static func slips(engine: LanguageEngine, count: Int = 2000) -> Score {
        var seed: UInt64 = 99
        func r() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        func neighbour(_ c: Character) -> Character? {
            guard let set = Layouts.neighbours[c], !set.isEmpty else { return nil }
            let sorted = set.sorted()
            return sorted[Int(r() * Double(sorted.count))]
        }
        var s = Score()
        let words = Fixtures.words.prefix(5000).filter { $0.count >= 4 && $0.allSatisfy { $0.isASCII && $0.isLetter } }
        for (n, w) in words.prefix(count).enumerated() {
            var c = Array(w)
            let i = Int(r() * Double(c.count))
            switch n % 5 {
            case 0: if let x = neighbour(c[i]) { c[i] = x }           // hit a neighbour
            case 1: let j = min(i, c.count - 2); c.swapAt(j, j + 1)   // swapped two letters
            case 2: c.remove(at: i)                                  // missed a key
            case 3: c.insert(c[i], at: i)                            // doubled a key
            default: if let x = neighbour(c[i]) { c.insert(x, at: i) } // brushed a neighbour too
            }
            let typo = String(c)
            // A slip that makes another real word can't be caught word by word
            if typo == w || engine.isKnown(typo) { continue }
            s.total += 1
            let got = engine.correct(typo) ?? typo
            if got == w { s.right += 1 } else if got == typo { s.leftAlone += 1 } else {
                s.wrongFix += 1
                if s.fails.count < 30 { s.fails.append("\(typo)→\(got) want \(w)") }
            }
        }
        return s
    }

    func testAutocorrectQuality() throws {
        #if DEBUG
        throw XCTSkip("Release builds only: swift test -c release -Xswiftc -enable-testing --filter AutocorrectBenchmark")
        #else
        let engine = Fixtures.engine()
        let tuned = try Self.misspellings("misspellings.tsv", engine: engine)
        let held = try Self.misspellings("misspellings-heldout.tsv", engine: engine)
        let slips = Self.slips(engine: engine)
        for (name, s) in [("misspellings", tuned), ("held out", held), ("slips", slips)] {
            print("autocorrect \(name): \(s.right)/\(s.total) right, \(s.wrongFix) wrong fix, \(s.leftAlone) left alone")
            print("  misses: " + s.fails.prefix(30).joined(separator: ", "))
        }
        XCTAssertGreaterThanOrEqual(tuned.right, 200)
        XCTAssertGreaterThanOrEqual(held.right, 110)
        XCTAssertGreaterThanOrEqual(Double(slips.right) / Double(slips.total), 0.80)
        XCTAssertLessThanOrEqual(Double(slips.wrongFix) / Double(slips.total), 0.13)
        #endif
    }

    /// Touch slips: each letter of a common word tapped with Gaussian finger noise (a fast,
    /// sloppy typist: σ 0.38 key widths, 0.30 key heights) on the portrait key grid, the
    /// typed letter being the key under the finger. Corrected with and without the touch
    /// trace. Seeded, so the numbers are stable.
    static func touchSlips(engine: LanguageEngine, count: Int = 3000) -> (cases: Int, plain: Score, touch: Score) {
        let keys = KeyMorphControllerTests.keys
        var seed: UInt64 = 7
        func r() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        func g() -> Double { sqrt(-2 * log(max(r(), 1e-12))) * cos(2 * .pi * r()) }
        var plain = Score(), touch = Score()
        var cases = 0
        let words = Fixtures.words.prefix(5000).filter { $0.count >= 4 && $0.allSatisfy { $0.isASCII && $0.isLetter } }
        for w in words.prefix(count) {
            var trace = TouchTrace(keys: keys)
            var typo = ""
            for ch in w {
                let k = keys.first { $0.char == ch }!.rect
                let x = k.midX + g() * 0.38 * k.w, y = k.midY + g() * 0.30 * k.h
                let hit = KeyTargetModel.geometricKey(x: x, y: y, keys: keys)!.char
                typo.append(hit)
                trace.append(TouchTrace.Point(char: hit, x: x, y: y))
            }
            if typo == w || engine.isKnown(typo) { continue }
            cases += 1
            for (useTrace, i) in [(false, 0), (true, 1)] {
                let got = engine.correct(typo, touches: useTrace ? trace : nil) ?? typo
                var s = i == 0 ? plain : touch
                s.total += 1
                if got == w { s.right += 1 } else if got == typo { s.leftAlone += 1 } else {
                    s.wrongFix += 1
                    if s.fails.count < 20 { s.fails.append("\(typo)→\(got) want \(w)") }
                }
                if i == 0 { plain = s } else { touch = s }
            }
        }
        return (cases, plain, touch)
    }

    func testTouchAwareCorrection() throws {
        #if DEBUG
        throw XCTSkip("Release builds only: swift test -c release -Xswiftc -enable-testing --filter AutocorrectBenchmark")
        #else
        let r = Self.touchSlips(engine: Fixtures.engine())
        print("autocorrect touch slips (\(r.cases)): without touches \(r.plain.right) right, \(r.plain.wrongFix) wrong fix; with touches \(r.touch.right) right, \(r.touch.wrongFix) wrong fix")
        print("  misses with touches: " + r.touch.fails.joined(separator: ", "))
        XCTAssertGreaterThanOrEqual(Double(r.touch.right) / Double(r.cases), 0.90)
        XCTAssertLessThanOrEqual(Double(r.touch.wrongFix) / Double(r.cases), 0.08)
        XCTAssertGreaterThan(r.touch.right, r.plain.right)
        #endif
    }

    func testRealWordsOutsideTheRankedListAreLeftAlone() {
        // Valid English that isn't in the 30k ranked list: these were "corrected" before the lexicon
        let engine = Fixtures.engine()
        for w in ["feign", "revolted", "tracts", "commuting", "brightened", "reuse", "wanderers", "colours", "realised"] {
            XCTAssertNil(engine.correct(w), w)
        }
    }

    func testSoundAlikeSpellings() {
        let engine = Fixtures.engine()
        for (typed, want) in [("fone", "phone"), ("nite", "night"), ("enuf", "enough"), ("thanx", "thanks"), ("skool", "school"), ("pleez", "please")] {
            XCTAssertEqual(engine.correct(typed), want, typed)
        }
    }

    func testRunTogetherWordsAreSplit() {
        let engine = Fixtures.engine()
        XCTAssertEqual(engine.correct("alot"), "a lot")
        XCTAssertEqual(engine.correct("Eachother", sentenceStart: true), "Each other")
    }

    func testLexiconLookup() {
        let lex = Lexicon(words: ["zebra", "apple", "mango", "don't"])
        XCTAssertEqual(lex.count, 4)
        for w in ["apple", "mango", "zebra", "don't"] { XCTAssertTrue(lex.contains(w), w) }
        for w in ["appl", "apples", "", "zz", "a"] { XCTAssertFalse(lex.contains(w), w) }
        XCTAssertGreaterThan(Fixtures.lexicon.count, 100_000)
        XCTAssertTrue(Fixtures.lexicon.contains("commuting"))
        XCTAssertFalse(Fixtures.lexicon.contains("definately"))
    }
}
