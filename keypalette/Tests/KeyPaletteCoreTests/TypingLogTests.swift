import XCTest
@testable import KeyPaletteCore

final class TypingLogTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_900_000_000)

    func testRecordsTimesAndGaps() {
        let log = TypingLog(file: { var f = TypingLog.File(); f.started = t0; return f }())
        log.record(KeystrokeEvent(kind: .letter, typed: "h", key: "h", dx: 0.1, dy: -0.2), at: t0.addingTimeInterval(1))
        log.record(KeystrokeEvent(kind: .letter, typed: "i", key: "o", dx: -0.45, dy: 0), at: t0.addingTimeInterval(1.25))
        XCTAssertEqual(log.count, 2)
        XCTAssertEqual(log.events[0].t, 1)
        XCTAssertNil(log.events[0].dt)
        XCTAssertEqual(log.events[1].dt, 0.25)
        XCTAssertTrue(log.events[1].morphed, "the finger was on o, adaptive keys typed i")
        XCTAssertFalse(log.events[0].morphed)
    }

    func testJSONRoundTripAndFormatCheck() {
        let log = TypingLog()
        log.record(KeystrokeEvent(kind: .autocorrect, from: "teh", to: "the"))
        let copy = TypingLog(json: log.json())
        XCTAssertEqual(copy?.events, log.events)
        XCTAssertNil(TypingLog(json: Data("{\"format\":\"other\",\"version\":1,\"started\":\"2026-01-01T00:00:00Z\",\"events\":[]}".utf8)))
        XCTAssertNil(TypingLog(json: Data("nope".utf8)))
    }

    func testSummary() {
        let log = TypingLog(file: { var f = TypingLog.File(); f.started = t0; return f }())
        var t = t0
        func add(_ e: KeystrokeEvent, after s: Double) { t = t.addingTimeInterval(s); log.record(e, at: t) }
        for _ in 0..<25 {
            add(KeystrokeEvent(kind: .letter, typed: "a", key: "a", dx: 0.3, dy: 0.1), after: 0.2)
            add(KeystrokeEvent(kind: .letter, typed: "s", key: "s", dx: 0, dy: 0), after: 0.2)
            add(KeystrokeEvent(kind: .space), after: 3) // a long pause isn't counted
        }
        add(KeystrokeEvent(kind: .backspace), after: 0.3)
        add(KeystrokeEvent(kind: .autocorrect, from: "teh", to: "the"), after: 0.1)
        add(KeystrokeEvent(kind: .undoAutocorrect), after: 0.1)
        let s = log.summary()
        XCTAssertEqual(s.letters, 50)
        XCTAssertEqual(s.backspaces, 1)
        XCTAssertEqual(s.autocorrections, 1)
        XCTAssertEqual(s.autocorrectionsUndone, 1)
        XCTAssertEqual(s.medianLetterInterval, 0.2)
        XCTAssertEqual(s.wordsPerMinute ?? 0, 60, accuracy: 0.01)
        XCTAssertEqual(s.keys["a"]?.count, 25)
        XCTAssertEqual(s.keys["a"]?.dx ?? 0, 0.3, accuracy: 1e-9)
        XCTAssertEqual(s.furthestOffCentre(1).first?.key, "a")
        XCTAssertEqual(s.backspaceRate, 0.02, accuracy: 1e-9)
    }

    func testCapped() {
        let log = TypingLog()
        for _ in 0..<(TypingLog.maxEvents + 10) { log.record(KeystrokeEvent(kind: .space)) }
        XCTAssertEqual(log.count, TypingLog.maxEvents)
    }

    func testStoreAndSetting() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TypingLogStore(url: dir.appendingPathComponent("log.json"))
        XCTAssertEqual(store.load().count, 0)
        let log = TypingLog()
        log.record(KeystrokeEvent(kind: .letter, typed: "x", key: "x"))
        XCTAssertTrue(store.save(log.json()))
        XCTAssertEqual(store.load().count, 1)
        store.delete()
        XCTAssertEqual(store.load().count, 0)

        let defaults = UserDefaults(suiteName: "kp-log-\(UUID().uuidString)")!
        let ps = ProfileStore(directory: dir.appendingPathComponent("p"), defaults: defaults)
        XCTAssertFalse(ps.typingLogIsOn(), "off by default")
        ps.typingLogUntil = Date().addingTimeInterval(7 * 86400)
        XCTAssertTrue(ps.typingLogIsOn())
        XCTAssertFalse(ps.typingLogIsOn(now: Date().addingTimeInterval(8 * 86400)), "stops by itself")
    }
}
