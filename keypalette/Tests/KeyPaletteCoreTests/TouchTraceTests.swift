import XCTest
@testable import KeyPaletteCore

/// Touch-aware autocorrect: where the finger landed decides which substitution is cheap.
final class TouchTraceTests: XCTestCase {
    let engine = Fixtures.engine()
    let keys = KeyMorphControllerTests.keys

    func rect(_ c: Character) -> KTRect { keys.first { $0.char == c }!.rect }

    /// A trace with each letter tapped dead centre, except where `at` says otherwise.
    func trace(_ word: String, at: [Int: (Double, Double)] = [:]) -> TouchTrace {
        var t = TouchTrace(keys: keys)
        for (i, c) in word.enumerated() {
            let r = rect(c)
            let p = at[i] ?? (r.midX, r.midY)
            t.append(TouchTrace.Point(char: c, x: p.0, y: p.1))
        }
        return t
    }

    func testWithoutATraceNothingChanges() {
        for typo in ["ths", "teh", "becuase", "recieve", "wnat", "helo", "abck", "fone"] {
            let plain = engine.correct(typo)
            XCTAssertEqual(engine.correct(typo, touches: nil), plain, typo)
            // A trace without touch points (letters from swipes or accents) is no evidence either
            var empty = TouchTrace(keys: keys)
            for c in typo { empty.append(TouchTrace.Point(char: c)) }
            XCTAssertEqual(engine.correct(typo, touches: empty), plain, typo)
            // A trace for another word is ignored
            XCTAssertEqual(engine.correct(typo, touches: trace("zzz")), plain, typo)
        }
    }

    func testWhereTheFingerLandedDecides() {
        // "ths": "the" if the "s" tap was really aimed at "e" (it landed on their border),
        // "this" (a missed "i") if the "s" was hit dead centre
        let s = rect("s"), e = rect("e")
        let border = ((s.x + s.w + e.x) / 2 + 4, s.y - 2) // top right of "s", towards "e"
        XCTAssertEqual(engine.correct("ths", touches: trace("ths", at: [2: border])), "the")
        XCTAssertEqual(engine.correct("ths", touches: trace("ths")), "this")
    }

    func testACentredTapMakesANeighbourExpensive() {
        let centred = trace("ths")
        let rows = centred.substitutionRows(base: EditDistance.sub, neighbour: EditDistance.isNeighbour)!
        let s = Int(Character("s").asciiValue!), ee = Int(Character("e").asciiValue!)
        XCTAssertEqual(EditDistance.sub[s * 128 + ee], 0.55, "fixed neighbour cost")
        XCTAssertGreaterThan(rows[2 * 128 + ee], 0.9, "the tap was dead centre on s")
        XCTAssertEqual(rows[2 * 128 + s], 0, "the typed letter itself is free")
    }

    func testTheSessionKeepsTheTraceInStep() {
        let f = Field()
        let session = f.session
        func tap(_ c: Character) {
            let r = rect(c)
            session.noteTouch(x: r.midX, y: r.midY, keys: keys)
            f.apply(session.character(String(c), before: f.text))
        }
        tap("t"); tap("h"); tap("s")
        XCTAssertTrue(session.touches.matches("ths"))
        XCTAssertNotNil(session.touches.points.last?.x)
        f.backspace()
        XCTAssertTrue(session.touches.matches("th"), "backspace trims the trace")
        f.type("e")
        XCTAssertTrue(session.touches.matches("the"), "a letter without a tap still keeps it in step")
        XCTAssertNil(session.touches.points.last?.x)
        f.type(" ")
        XCTAssertTrue(session.touches.isEmpty, "a new word starts a new trace")
        tap("a")
        XCTAssertTrue(session.touches.matches("a"))
    }

    func testTheSessionUsesTheTraceOnSpace() {
        let f = Field()
        let session = f.session
        let s = rect("s"), e = rect("e")
        for (c, p) in [("t", (rect("t").midX, rect("t").midY)), ("h", (rect("h").midX, rect("h").midY)),
                       ("s", ((s.x + s.w + e.x) / 2 + 4, s.y - 2))] {
            session.noteTouch(x: p.0, y: p.1, keys: keys)
            f.apply(session.character(c, before: f.text))
            _ = session.suggestions(before: f.text)
        }
        f.type(" ")
        XCTAssertEqual(f.text, "the ")
    }
}
