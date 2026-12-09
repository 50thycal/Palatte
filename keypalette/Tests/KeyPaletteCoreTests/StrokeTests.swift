import XCTest
@testable import KeyPaletteCore

final class StrokeTests: XCTestCase {
    func testShortMovesStayTaps() {
        // A fast, sloppy tap drifts a few points; a flick on one key is under a key's width
        XCTAssertNil(Stroke.classify(dx: 6, dy: 9, keyWidth: 36))
        XCTAssertNil(Stroke.classify(dx: 0, dy: 30, keyWidth: 36), "a short flick down is the capital, not space")
        XCTAssertNil(Stroke.classify(dx: 0, dy: -30, keyWidth: 36), "a short flick up is the key's symbol")
        // A flick that runs well past its key (a long reach for "(" on H) is still a flick
        XCTAssertNil(Stroke.classify(dx: 0, dy: -70, keyWidth: 36))
        XCTAssertNil(Stroke.classify(dx: 4, dy: 75, keyWidth: 36))
        XCTAssertNil(Stroke.classify(dx: 70, dy: 0, keyWidth: 36))
        XCTAssertNil(Stroke.classify(dx: -20, dy: 3, keyWidth: 36), "a small sideways drift is still a tap")
    }

    func testLongStrokes() {
        XCTAssertEqual(Stroke.classify(dx: 5, dy: 120, keyWidth: 36), .down)
        XCTAssertEqual(Stroke.classify(dx: -110, dy: 10, keyWidth: 36), .wordLeft, "a long swipe left deletes the word")
        XCTAssertEqual(Stroke.classify(dx: -50, dy: 5, keyWidth: 36), .left, "a short swipe left deletes a letter")
        XCTAssertEqual(Stroke.classify(dx: 110, dy: -20, keyWidth: 36), .right)
        XCTAssertEqual(Stroke.classify(dx: 10, dy: -100, keyWidth: 36), .up)
        XCTAssertEqual(Stroke.down.text, " ")
        XCTAssertEqual(Stroke.right.text, ".")
        XCTAssertNil(Stroke.left.text, "left deletes")
    }

    func testThresholdGrowsWithBigKeys() {
        XCTAssertEqual(Stroke.threshold(keyWidth: 30), 90)
        XCTAssertEqual(Stroke.threshold(keyWidth: 40), 100)
    }

    func testUpTwiceQuicklyIsExclamation() {
        var p = PunctuationStrokes()
        let t = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(p.up(at: t, before: "really"), .type("?"))
        XCTAssertEqual(p.up(at: t.addingTimeInterval(0.4), before: "really?"), .replace(delete: 1, insert: "!"))
        // A third stroke starts a new "?"
        XCTAssertEqual(p.up(at: t.addingTimeInterval(0.6), before: "really!"), .type("?"))
    }

    func testAfterASuggestionTheSpaceIsKept() {
        var p = PunctuationStrokes()
        let t = Date(timeIntervalSince1970: 1000)
        _ = p.up(at: t, before: "really ")
        XCTAssertEqual(p.up(at: t.addingTimeInterval(0.3), before: "really? "), .replace(delete: 2, insert: "! "))
    }

    func testSlowSecondUpIsAnotherQuestionMark() {
        var p = PunctuationStrokes()
        let t = Date(timeIntervalSince1970: 1000)
        _ = p.up(at: t, before: "what")
        XCTAssertEqual(p.up(at: t.addingTimeInterval(1.5), before: "what?"), .type("?"))
    }

    func testOnlyReplacesAQuestionMarkStillThere() {
        var p = PunctuationStrokes()
        let t = Date(timeIntervalSince1970: 1000)
        _ = p.up(at: t, before: "what")
        // The "?" was deleted in between
        XCTAssertEqual(p.up(at: t.addingTimeInterval(0.3), before: "what"), .type("?"))
        p.reset()
        XCTAssertEqual(p.up(at: t.addingTimeInterval(0.5), before: "what?"), .type("?"))
    }

    func testScrollingBarGetsMoreSuggestions() {
        let s = TypingSession(engine: Fixtures.engine())
        XCTAssertLessThanOrEqual(s.suggestions(before: "I want to ").count, 3)
        let next = s.suggestions(before: "I want to ", limit: 8)
        XCTAssertGreaterThan(next.count, 3)
        XCTAssertLessThanOrEqual(next.count, 8)
        XCTAssertEqual(next.first?.primary, true, "most likely first in a scrolling bar")
        let typing = s.suggestions(before: "I want to th", limit: 8)
        XCTAssertGreaterThan(typing.count, 3)
        XCTAssertEqual(typing.first?.value, "th", "the typed letters first")
    }

    func testDownTwiceQuicklyIsReturn() {
        var p = PunctuationStrokes()
        let t = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(p.down(at: t, before: "see you"), .space)
        XCTAssertEqual(p.down(at: t.addingTimeInterval(0.4), before: "see you "), .returnReplacingSpace)
        // A third starts over
        XCTAssertEqual(p.down(at: t.addingTimeInterval(0.6), before: "see you\n"), .space)
    }

    func testSlowOrGoneSpaceIsJustAnotherSpace() {
        var p = PunctuationStrokes()
        let t = Date(timeIntervalSince1970: 1000)
        _ = p.down(at: t, before: "hi")
        XCTAssertEqual(p.down(at: t.addingTimeInterval(1.2), before: "hi "), .space, "too slow")
        _ = p.down(at: t.addingTimeInterval(2), before: "hi")
        XCTAssertEqual(p.down(at: t.addingTimeInterval(2.3), before: "hi"), .space, "the space was deleted in between")
    }

    func testGestureLettersHaveNoSpaceBar() {
        let rows = Layouts.gestureLetters()
        XCTAssertEqual(rows.count, 4)
        XCTAssertFalse(rows.joined().contains { $0.action == .space })
        // The letter rows hold only letters; the actions share the short row below
        XCTAssertEqual(rows[0...2].map { $0.compactMap { $0.char }.joined() }, ["qwertyuiop", "asdfghjkl", "zxcvbnm"])
        XCTAssertTrue(rows[0...2].joined().allSatisfy { $0.action == nil })
        // Delete is wide at the bottom right; no return key (swipe down twice)
        XCTAssertEqual(rows[3].map { $0.action }, [.shift, .layer, .backspace])
        XCTAssertEqual(rows[3].last?.width, 2)
        XCTAssertFalse(rows.joined().contains { $0.action == .enter })
        XCTAssertEqual(rows[2].last?.alt, ",", "flick up on M types a comma")
    }
}
