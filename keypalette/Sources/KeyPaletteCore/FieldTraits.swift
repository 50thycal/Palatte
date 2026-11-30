import Foundation

/// What kind of text field the keyboard is typing into, read from the field's input
/// traits (`keyboardType`, `returnKeyType`, `autocapitalizationType`) and turned into
/// what the keyboard should do: which layout, what the return key says, and whether to
/// autocorrect and capitalise. Pure values, so it is tested on Linux; the extension
/// passes the traits' raw values in.
public struct FieldTraits: Equatable, Sendable {
    public enum Kind: String, Sendable, CaseIterable {
        /// Ordinary text: everything on.
        case text
        /// Web addresses: no space bar, a ".com" key, no autocorrect.
        case url
        /// Email addresses: "@" and "." beside a short space bar, no autocorrect.
        case email
        /// Digits only, on a number pad.
        case number
        /// Digits and a decimal point, on a number pad.
        case decimal
        /// A phone number pad (+ * #).
        case phone
    }

    public var kind: Kind = .text
    /// Open on the numbers layer (a numbers-and-punctuation field).
    public var startsOnNumbers = false
    /// What the return key says ("return", "send", "search", "go"...).
    public var returnLabel = "return"
    /// Shown in the accent colour, as the system keyboard does for anything but "return".
    public var returnProminent = false
    /// Capitalise sentences (off when the field asks for no capitals: usernames, codes).
    public var autocapitalize = true

    public init() {}

    /// Ordinary text, where autocorrect, suggestions, key morph and learning all apply.
    public var isLanguage: Bool { kind == .text }
    public var autocorrect: Bool { kind == .text }
    /// Number, decimal and phone fields use the number pad.
    public var usesPad: Bool { kind == .number || kind == .decimal || kind == .phone }

    /// `UIKeyboardType` raw values: default 0, asciiCapable 1, numbersAndPunctuation 2,
    /// URL 3, numberPad 4, phonePad 5, namePhonePad 6, emailAddress 7, decimalPad 8,
    /// twitter 9, webSearch 10, asciiCapableNumberPad 11.
    /// `UIReturnKeyType` raw values: default 0, go 1, google 2, join 3, next 4, route 5,
    /// search 6, send 7, yahoo 8, done 9, emergencyCall 10, continue 11.
    public init(keyboardType: Int, returnKeyType: Int = 0, noAutocapitalization: Bool = false) {
        switch keyboardType {
        case 2: startsOnNumbers = true
        case 3: kind = .url
        case 4, 11: kind = .number
        case 5: kind = .phone
        case 7: kind = .email
        case 8: kind = .decimal
        default: kind = .text // default, asciiCapable, namePhonePad, twitter, webSearch
        }
        let labels = [1: "go", 2: "search", 3: "join", 4: "next", 5: "route", 6: "search",
                      7: "send", 8: "search", 9: "done", 10: "call", 11: "continue"]
        returnLabel = labels[returnKeyType] ?? "return"
        returnProminent = labels[returnKeyType] != nil
        // URL and email fields never capitalise; other fields follow their trait
        autocapitalize = !noAutocapitalization && kind == .text
    }
}
