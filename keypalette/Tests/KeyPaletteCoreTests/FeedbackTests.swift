import XCTest
@testable import KeyPaletteCore

final class FeedbackTests: XCTestCase {
    func testRecentKeystrokesAreTimedBeforeTheNote() {
        let t0 = Date(timeIntervalSince1970: 1_900_000_000)
        let log = TypingLog(file: { var f = TypingLog.File(); f.started = t0; return f }(), cap: 3)
        for (i, c) in ["h", "e", "d", "x"].enumerated() {
            log.record(KeystrokeEvent(kind: .letter, typed: c, key: c), at: t0.addingTimeInterval(Double(i)))
        }
        XCTAssertEqual(log.count, 3, "a small cap keeps only the last keystrokes")
        let recent = FeedbackNote.recent(from: log, last: 2, now: t0.addingTimeInterval(5))
        XCTAssertEqual(recent.map { $0.typed }, ["d", "x"])
        XCTAssertEqual(recent.map { $0.t }, [-3, -2])
    }

    func testStoreAddsLoadsAndDeletes() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kp-fb-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FeedbackStore(url: dir.appendingPathComponent("feedback.json"))
        XCTAssertTrue(store.load().isEmpty)
        let note = FeedbackNote(text: "it changed hed to he'd", before: "I think hed", field: "text", profile: "Plain",
                                recent: [KeystrokeEvent(kind: .autocorrect, from: "hed", to: "he'd")])
        XCTAssertTrue(store.add(note))
        XCTAssertTrue(store.add(FeedbackNote(text: "second")))
        let loaded = store.load()
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded[0].text, note.text)
        XCTAssertEqual(loaded[0].recent, note.recent)
        store.delete()
        XCTAssertTrue(store.load().isEmpty)
    }
}
