import XCTest
@testable import KeyPaletteCore

final class KeyMorphControllerTests: XCTestCase {
    /// Letter keys at iPhone portrait pitch (as in KeyTargetModelTests).
    static let keys: [KeyTarget] = {
        let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        let offsets = [0.0, 0.5, 1.5]
        var out: [KeyTarget] = []
        for (r, row) in rows.enumerated() {
            for (c, ch) in row.enumerated() {
                out.append(KeyTarget(char: ch, rect: KTRect(x: (Double(c) + offsets[r]) * 37 + 2.5, y: Double(r) * 54 + 6, w: 32, h: 42)))
            }
        }
        return out
    }()

    static let engine = Fixtures.engine()

    func controller(_ before: String) -> KeyMorphController {
        let c = KeyMorphController(engine: Self.engine)
        c.setKeys(Self.keys)
        c.textChanged(before: before)
        return c
    }

    /// Left edge of "i": types "u" after "q" when the model is active.
    var edgeOfI: (Double, Double) {
        let i = Self.keys.first { $0.char == "i" }!.rect
        return (i.x + 3, i.midY)
    }

    func testResolvesWithThePriorForTheCurrentText() {
        let c = controller("so q")
        XCTAssertEqual(c.resolve(x: edgeOfI.0, y: edgeOfI.1)?.char, "u")
        c.textChanged(before: "so ")
        XCTAssertEqual(c.resolve(x: edgeOfI.0, y: edgeOfI.1)?.char, "i")
    }

    func testOffRules() {
        let c = controller("so q")
        c.lettersLayer = false
        XCTAssertNil(c.resolve(x: edgeOfI.0, y: edgeOfI.1))
        c.lettersLayer = true
        c.textIsLanguage = false
        XCTAssertNil(c.resolve(x: edgeOfI.0, y: edgeOfI.1))
        c.textIsLanguage = true
        c.setting = .off
        XCTAssertNil(c.resolve(x: edgeOfI.0, y: edgeOfI.1))
        c.setting = .gentle // takes effect without waiting for an edit
        XCTAssertEqual(c.resolve(x: edgeOfI.0, y: edgeOfI.1)?.char, "u")
    }

    func testTheTapAfterABackspaceIsTakenLiterally() {
        let c = controller("so qi")
        c.didBackspace(before: "so q")
        XCTAssertNil(c.resolve(x: edgeOfI.0, y: edgeOfI.1), "re-aiming after a delete: trust the finger")
        c.refresh(before: "so q") // textDidChange echoing our own delete keeps the rule
        XCTAssertNil(c.resolve(x: edgeOfI.0, y: edgeOfI.1))
        c.letterTyped(before: "so qu")
        XCTAssertNotNil(c.resolve(x: edgeOfI.0, y: edgeOfI.1))
    }

    func testRolloverUsesTheLetterStillHeldDown() {
        // "q" is pressed but not lifted yet when the next finger lands
        let c = controller("so ")
        c.letterDown("q")
        XCTAssertEqual(c.resolve(x: edgeOfI.0, y: edgeOfI.1)?.char, "u")
        // "q" lifts and types; "u" (pressed meanwhile) is still held
        c.letterDown("u")
        c.letterTyped(before: "so q")
        let e = Self.keys.first { $0.char == "e" }!.rect
        // after "qu" the next letter is very likely a vowel; at least the model sees "qu"
        XCTAssertNotNil(c.resolve(x: e.midX, y: e.midY))
        // An unrelated text change drops the held keys
        c.textChanged(before: "so ")
        XCTAssertEqual(c.resolve(x: edgeOfI.0, y: edgeOfI.1)?.char, "i")
    }

    func testStrongReachesFurther() {
        XCTAssertGreaterThan(KeyMorphSetting.strong.parameters.maxReachX, KeyMorphSetting.gentle.parameters.maxReachX)
        XCTAssertFalse(KeyMorphSetting.off.parameters.enabled)
        XCTAssertEqual(KeyMorphSetting.default, .strong)
        XCTAssertGreaterThan(KeyMorphSetting.max.parameters.maxReachX, KeyMorphSetting.strong.parameters.maxReachX)
        XCTAssertGreaterThan(KeyMorphSetting.max.aimShift, KeyMorphSetting.strong.aimShift)
        XCTAssertEqual(KeyMorphSetting.off.aimShift, 0)
        XCTAssertEqual(KeyMorphSetting.max.next, .off, "the button cycles round")
        XCTAssertEqual(KeyMorphSetting.off.next, .gentle)
    }

    func testTheSettingIsStored() {
        let defaults = UserDefaults(suiteName: "kp-morph-\(UUID().uuidString)")!
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfileStore(directory: dir, defaults: defaults)
        XCTAssertEqual(store.keyMorph, .strong)
        store.keyMorph = .max
        XCTAssertEqual(ProfileStore(directory: dir, defaults: defaults).keyMorph, .max)
    }
}

final class KeyMorphControllerPrimingTests: XCTestCase {
    func testTheFirstRefreshComputesThePriorEvenForEmptyText() {
        let c = KeyMorphController(engine: KeyMorphControllerTests.engine)
        c.setKeys(KeyMorphControllerTests.keys)
        // A keyboard opening on an empty field: the text is "" and unchanged
        c.refresh(before: "")
        let i = KeyMorphControllerTests.keys.first { $0.char == "i" }!.rect
        // the word-start prior is weak, but it exists: the model is primed
        XCTAssertNotNil(c.resolve(x: i.x + 3, y: i.midY))
        c.refresh(before: "q")
        XCTAssertEqual(c.resolve(x: i.x + 3, y: i.midY)?.char, "u")
    }
}
