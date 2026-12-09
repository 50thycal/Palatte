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

final class FeedbackMoveTests: XCTestCase {
    func testStrandedNotesMoveToTheSharedStoreOnce() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kp-mv-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let local = FeedbackStore(url: dir.appendingPathComponent("local/feedback.json"))
        let shared = FeedbackStore(url: dir.appendingPathComponent("shared/feedback.json"))
        var old = FeedbackNote(text: "already shared")
        old.date = Date(timeIntervalSince1970: 1)
        shared.add(old)
        local.add(FeedbackNote(text: "stranded 1"))
        local.add(FeedbackNote(text: "stranded 2"))
        XCTAssertEqual(local.moveAll(to: shared), 2)
        XCTAssertEqual(shared.load().map { $0.text }, ["already shared", "stranded 1", "stranded 2"])
        XCTAssertTrue(local.load().isEmpty, "moved, not copied")
        XCTAssertEqual(local.moveAll(to: shared), 0)
    }

    func testKeyboardStatusRoundTrips() {
        let defaults = UserDefaults(suiteName: "kp-st-\(UUID().uuidString)")!
        let ps = ProfileStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("kp-st"), defaults: defaults)
        XCTAssertNil(ps.keyboardStatus)
        let s = ProfileStore.KeyboardStatus(seen: Date(timeIntervalSince1970: 100), fullAccess: true, logSaveFailed: false)
        ps.keyboardStatus = s
        XCTAssertEqual(ps.keyboardStatus, s)
    }
}

final class LearnedWordsMoveTests: XCTestCase {
    func testLearnedWordsMoveIntoTheSharedSettingsOnce() {
        let shared = UserDefaults(suiteName: "kp-lw-s-\(UUID().uuidString)")!
        let own = UserDefaults(suiteName: "kp-lw-o-\(UUID().uuidString)")!
        let ps = ProfileStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("kp-lw"), defaults: shared)
        ps.addLearned("zandra")
        own.set(["kalani", "zandra"], forKey: "learnedWords")
        XCTAssertEqual(ps.takeLearnedWords(from: own), 2)
        XCTAssertEqual(ps.learnedWords(), ["zandra", "kalani"])
        XCTAssertNil(own.stringArray(forKey: "learnedWords"))
        XCTAssertEqual(ps.takeLearnedWords(from: own), 0)
        XCTAssertEqual(ps.takeLearnedWords(from: shared), 0, "never from itself")
    }
}
