import XCTest
@testable import KeyPaletteCore

final class FieldTraitsTests: XCTestCase {
    func testKinds() {
        XCTAssertEqual(FieldTraits(keyboardType: 0).kind, .text)
        XCTAssertEqual(FieldTraits(keyboardType: 3).kind, .url)
        XCTAssertEqual(FieldTraits(keyboardType: 7).kind, .email)
        XCTAssertEqual(FieldTraits(keyboardType: 4).kind, .number)
        XCTAssertEqual(FieldTraits(keyboardType: 11).kind, .number)
        XCTAssertEqual(FieldTraits(keyboardType: 8).kind, .decimal)
        XCTAssertEqual(FieldTraits(keyboardType: 5).kind, .phone)
        XCTAssertEqual(FieldTraits(keyboardType: 10).kind, .text, "web search is ordinary text")
        XCTAssertTrue(FieldTraits(keyboardType: 2).startsOnNumbers)
    }

    func testWhatEachKindTurnsOn() {
        let text = FieldTraits(keyboardType: 0)
        XCTAssertTrue(text.autocorrect && text.autocapitalize && text.isLanguage && !text.usesPad)
        for t in [3, 7] {
            let f = FieldTraits(keyboardType: t)
            XCTAssertFalse(f.autocorrect || f.autocapitalize || f.isLanguage || f.usesPad, "\(t)")
        }
        for t in [4, 5, 8] { XCTAssertTrue(FieldTraits(keyboardType: t).usesPad, "\(t)") }
        XCTAssertFalse(FieldTraits(keyboardType: 0, noAutocapitalization: true).autocapitalize)
    }

    func testReturnKeyLabels() {
        XCTAssertEqual(FieldTraits(keyboardType: 0).returnLabel, "return")
        XCTAssertFalse(FieldTraits(keyboardType: 0).returnProminent)
        XCTAssertEqual(FieldTraits(keyboardType: 0, returnKeyType: 7).returnLabel, "send")
        XCTAssertEqual(FieldTraits(keyboardType: 0, returnKeyType: 6).returnLabel, "search")
        XCTAssertEqual(FieldTraits(keyboardType: 0, returnKeyType: 2).returnLabel, "search", "google")
        XCTAssertEqual(FieldTraits(keyboardType: 3, returnKeyType: 1).returnLabel, "go")
        XCTAssertEqual(FieldTraits(keyboardType: 0, returnKeyType: 9).returnLabel, "done")
        XCTAssertTrue(FieldTraits(keyboardType: 0, returnKeyType: 7).returnProminent)
        XCTAssertEqual(FieldTraits(keyboardType: 0, returnKeyType: 99).returnLabel, "return", "unknown future type")
    }

    func testURLAndEmailBottomRows() {
        let url = Layouts.rows(.letters, field: .url)[3]
        XCTAssertFalse(url.contains { $0.action == .space }, "no space bar in a web address")
        XCTAssertEqual(url.compactMap(\.char), [".", "/", ".com"])
        XCTAssertEqual(url.last?.action, .enter)
        let email = Layouts.rows(.letters, field: .email)[3]
        XCTAssertTrue(email.contains { $0.action == .space })
        XCTAssertEqual(email.compactMap(\.char), ["@", "."])
        // The letter rows themselves don't change, and other layers keep their bottom row
        XCTAssertEqual(Layouts.rows(.letters, field: .url)[0], Layouts.rows(.letters)[0])
        XCTAssertEqual(Layouts.rows(.numbers, field: .url), Layouts.rows(.numbers))
        XCTAssertEqual(Layouts.rows(.letters, field: .text), Layouts.rows(.letters))
    }

    func testNumberPads() {
        for kind in [FieldTraits.Kind.number, .decimal, .phone] {
            let pad = Layouts.rows(.pad, field: kind)
            XCTAssertEqual(pad.count, 4)
            XCTAssertEqual(pad[0].compactMap(\.char), ["1", "2", "3"])
            XCTAssertEqual(pad[3].last?.action, .backspace, "\(kind)")
            XCTAssertTrue(pad[3].contains { $0.char == "0" })
        }
        XCTAssertTrue(Layouts.pad(.decimal)[3].contains { $0.char == "." })
        XCTAssertTrue(Layouts.pad(.phone)[3].contains { $0.char == "+" })
        XCTAssertFalse(Layouts.pad(.number)[3].contains { $0.char == "." })
    }

    func testDotComTypesWhole() {
        // A multi-character key inserts its text as is, with no autocorrect or spacing
        let f = Field()
        f.text = "example"
        f.apply(f.session.character(".com", before: f.text))
        XCTAssertEqual(f.text, "example.com")
    }
}
