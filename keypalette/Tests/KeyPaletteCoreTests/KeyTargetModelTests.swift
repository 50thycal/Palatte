import XCTest
@testable import KeyPaletteCore

/// Letter keys laid out like an iPhone in portrait: 32x42 pt keys on a 37x54 pitch,
/// rows offset by half a key and a key and a half.
private let keys: [KeyTarget] = {
    let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
    let offsets = [0.0, 0.5, 1.5]
    var out: [KeyTarget] = []
    for (r, row) in rows.enumerated() {
        for (c, ch) in row.enumerated() {
            let x = (Double(c) + offsets[r]) * 37 + 2.5
            out.append(KeyTarget(char: ch, rect: KTRect(x: x, y: Double(r) * 54 + 6, w: 32, h: 42)))
        }
    }
    return out
}()

private func key(_ c: Character) -> KeyTarget { keys.first { $0.char == c }! }

private struct StubPhrases: PhraseModel {
    var table: [String: [WeightedWord]]
    func next(after context: [String]) -> (bigrams: [WeightedWord], trigrams: [WeightedWord]) {
        (table[context.last ?? ""] ?? [], [])
    }
}

final class KeyTargetModelTests: XCTestCase {
    let engine = Fixtures.engine()

    func resolve(_ x: Double, _ y: Double, after before: String, _ p: KeyMorphParameters = .default) -> KeyResolution {
        let prior = LetterPrior.compute(engine: engine, before: before)
        return KeyTargetModel.resolve(x: x, y: y, keys: keys, prior: prior.probs, wordStart: prior.wordStart, parameters: p)!
    }

    func testAfterQTheEdgeOfINeighbourTypesU() {
        let i = key("i").rect
        // Left edge of "i", 3 pt in: outside its anchor, within u's reach
        let r = resolve(i.x + 3, i.midY, after: "q")
        XCTAssertEqual(r.char, "u")
        XCTAssertEqual(r.geometric, "i")
        XCTAssertTrue(r.overridden)
        // Same tap with no bias types "i"
        XCTAssertEqual(resolve(i.x + 3, i.midY, after: "q", { var p = KeyMorphParameters(); p.enabled = false; return p }()).char, "i")
    }

    func testTheMiddleOfEveryKeyAlwaysTypesThatKey() {
        // Gunawardana et al.: every key reachable in every context
        for before in ["q", "th", "", "I like th", "qu", "xylo", "Hello wor"] {
            for k in keys {
                XCTAssertEqual(resolve(k.rect.midX, k.rect.midY, after: before).char, k.char, "\(k.char) after '\(before)'")
            }
        }
    }

    func testReachIsCapped() {
        // "o" is two keys from "u": far beyond its reach (0.2 x 32 = 6.4 pt past the boundary)
        let o = key("o").rect
        XCTAssertEqual(resolve(o.x + 3, o.midY, after: "q").char, "o")
        let i = key("i").rect
        XCTAssertEqual(resolve(i.x + 3, i.midY, after: "q").char, "u")
    }

    func testGapsGoToTheNearestKey() {
        let q = key("q").rect, w = key("w").rect
        let gapX = (q.x + q.w + w.x) / 2 + 1 // just right of centre of the gap
        let r = KeyTargetModel.resolve(x: gapX, y: q.midY, keys: keys, prior: [:])!
        XCTAssertEqual(r.char, "w")
        // Between rows too
        let a = key("a").rect
        XCTAssertNotNil(KeyTargetModel.resolve(x: a.midX, y: a.y - 4, keys: keys, prior: [:]))
    }

    func testNoPriorOrAFlatPriorChangesNothing() {
        let i = key("i").rect
        XCTAssertFalse(KeyTargetModel.resolve(x: i.x + 3, y: i.midY, keys: keys, prior: [:])!.overridden)
        // A misspelt prefix has no continuations, so no bias
        XCTAssertTrue(LetterPrior.compute(engine: engine, before: "xqzv").probs.isEmpty)
        XCTAssertFalse(resolve(i.x + 3, i.midY, after: "xqzv").overridden)
    }

    func testPriorAfterQIsMostlyU() {
        let p = LetterPrior.compute(engine: engine, before: "so q")
        XCTAssertFalse(p.wordStart)
        XCTAssertGreaterThan(p.probs["u"] ?? 0, 0.8)
        XCTAssertEqual(p.probs.values.reduce(0, +), 1, accuracy: 1e-9)
    }

    func testWordStartIsFlaggedAndWeaker() {
        let p = LetterPrior.compute(engine: engine, before: "Hello ")
        XCTAssertTrue(p.wordStart)
        XCTAssertFalse(p.probs.isEmpty)
        XCTAssertLessThan(p.probs.values.max()!, 0.5)
    }

    func testPhraseModelSharpensThePrior() {
        let without = LetterPrior.compute(engine: engine, before: "good o").probs["v"] ?? 0
        engine.phraseModel = StubPhrases(table: ["good": [WeightedWord(word: "overall", count: 13)]])
        defer { engine.phraseModel = nil }
        let with = LetterPrior.compute(engine: engine, before: "good o").probs["v"] ?? 0
        XCTAssertGreaterThan(with, without + 0.2)
        // And at the first letter of the next word
        XCTAssertGreaterThan(LetterPrior.compute(engine: engine, before: "good ").probs["o"] ?? 0, 0.4)
    }

    func testOffsetsLearnAndClamp() {
        var o = TouchOffsets()
        let t = key("t")
        for _ in 0..<40 { o.record(t, x: t.rect.midX + 0.2 * t.rect.w, y: t.rect.midY + 0.6 * t.rect.h) }
        XCTAssertEqual(o.offset(for: "t").dx, 0.2, accuracy: 0.01)
        XCTAssertEqual(o.offset(for: "t").dy, 0.3, accuracy: 1e-9) // clamped
        XCTAssertEqual(o.offset(for: "e").dx, 0) // untouched keys
        var fresh = TouchOffsets()
        fresh.record(t, x: t.rect.midX + 5, y: t.rect.midY)
        XCTAssertEqual(fresh.offset(for: "t").dx, 0) // not used until minCount taps
    }

    func testStatsCountRegret() {
        var s = KeyMorphStats()
        s.letter(KeyResolution(char: "u", geometric: "i"))
        s.backspace()
        s.letter(KeyResolution(char: "a", geometric: "a"))
        s.other()
        s.backspace()
        XCTAssertEqual(s.letterTaps, 2)
        XCTAssertEqual(s.overrides, 1)
        XCTAssertEqual(s.overrideRegret, 1)
        XCTAssertEqual(s.mistapRate, 0.5)
    }

    func testResolveIsFast() {
        let prior = LetterPrior.compute(engine: engine, before: "q").probs
        let start = Date()
        var n = 0
        for i in 0..<10_000 {
            let k = keys[i % keys.count].rect
            if KeyTargetModel.resolve(x: k.x + 2, y: k.y + 2, keys: keys, prior: prior)!.overridden { n += 1 }
        }
        // 10k touches; the budget for one is ~1 ms, so this is very loose
        XCTAssertLessThan(Date().timeIntervalSince(start), 2.0)
        _ = n
    }

    func testPriorPerKeystrokeIsCheap() {
        _ = LetterPrior.compute(engine: engine, before: "") // warm the word-start cache
        let start = Date()
        for w in ["t", "th", "the", "ther", "there", "q", "qu", "qui", "quic", "quick"] {
            _ = LetterPrior.compute(engine: engine, before: "I think \(w)")
        }
        XCTAssertLessThan(Date().timeIntervalSince(start) / 10, 0.05) // debug build, Linux
    }
}

/// Offline check of the defaults: type common words with Gaussian finger noise and
/// count wrong letters with the model on and off. A seeded RNG keeps it repeatable.
final class KeyMorphSimulationTests: XCTestCase {
    struct RNG { var s: UInt64
        mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
        mutating func gauss() -> Double { sqrt(-2 * log(max(next(), 1e-12))) * cos(2 * .pi * next()) }
    }

    static func simulate(noiseX: Double, noiseY: Double, _ p: KeyMorphParameters) -> (errors: Int, letters: Int) {
        let engine = Fixtures.engine()
        var rng = RNG(s: 42)
        var errors = 0, letters = 0
        let words = Fixtures.words.prefix(3000).filter { $0.allSatisfy { $0.isASCII && $0.isLetter } }
        for w in words.prefix(1500) {
            var typed = ""
            for ch in w.lowercased() {
                let k = key(ch).rect
                let x = k.midX + rng.gauss() * noiseX * k.w
                let y = k.midY + rng.gauss() * noiseY * k.h
                let prior = LetterPrior.compute(engine: engine, before: "the " + typed)
                let r = KeyTargetModel.resolve(x: x, y: y, keys: keys, prior: prior.probs, wordStart: prior.wordStart, parameters: p)!
                letters += 1
                if r.char != ch { errors += 1 }
                typed.append(ch) // the person corrects as they go, so the context stays right
            }
        }
        return (errors, letters)
    }

    func testTheModelCutsMistapsForAFastSloppyTypist() {
        var off = KeyMorphParameters(); off.enabled = false
        let base = Self.simulate(noiseX: 0.38, noiseY: 0.30, off)
        let on = Self.simulate(noiseX: 0.38, noiseY: 0.30, .default)
        print("key morph simulation: off \(base.errors)/\(base.letters), on \(on.errors)/\(on.letters)")
        XCTAssertLessThan(Double(on.errors), Double(base.errors) * 0.8)
    }

    func testTheModelDoesNotHurtAPreciseTypist() {
        var off = KeyMorphParameters(); off.enabled = false
        let base = Self.simulate(noiseX: 0.15, noiseY: 0.12, off)
        let on = Self.simulate(noiseX: 0.15, noiseY: 0.12, .default)
        print("key morph simulation (precise): off \(base.errors)/\(base.letters), on \(on.errors)/\(on.letters)")
        XCTAssertLessThanOrEqual(on.errors, base.errors + 2)
    }
}
