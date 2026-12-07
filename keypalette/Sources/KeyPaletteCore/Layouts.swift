import Foundation

/// What a key does when it isn't a plain character.
public enum KeyAction: String, Codable, Sendable {
    case shift, backspace, space, enter, layer, globe, profile
    /// Opens the emoji keyboard.
    case emoji
}

public enum LayerName: String, Codable, Sendable {
    case letters, numbers, symbols
    /// The number pad, for number, decimal and phone fields.
    case pad
    /// The emoji keyboard (a panel, not key rows).
    case emoji
}

/// One key on the typing layers. A character key may carry a swipe-up alternate.
public struct KeyDef: Equatable, Sendable {
    public var char: String?
    public var alt: String?
    public var action: KeyAction?
    public var label: String?
    public var layer: LayerName?
    /// Width in key units (a letter is 1).
    public var width: Double

    public init(char: String? = nil, alt: String? = nil, action: KeyAction? = nil,
                label: String? = nil, layer: LayerName? = nil, width: Double = 1) {
        self.char = char
        self.alt = alt
        self.action = action
        self.label = label
        self.layer = layer
        self.width = width
    }

    public static func key(_ c: Character, alt: Character? = nil) -> KeyDef {
        KeyDef(char: String(c), alt: alt.map(String.init))
    }
}

/// The typing layers, ported from Palate Keys (layouts.js).
public enum Layouts {
    private static func letterRow(_ chars: String, _ alts: String) -> [KeyDef] {
        zip(chars, alts).map { KeyDef.key($0, alt: $1) }
    }

    private static func bottomRow(layerKey: KeyDef) -> [KeyDef] {
        [
            layerKey,
            // The comma and period are gestures on the space bar (swipe up, then left or
            // right), so the space bar takes their room
            KeyDef(action: .space, width: 6.6),
            KeyDef(action: .enter, width: 2),
        ]
    }

    /// The rows for a layer in a kind of field: web address and email fields get their own
    /// bottom row on the letters layer, and number fields get the pad.
    public static func rows(_ layer: LayerName, field: FieldTraits.Kind) -> [[KeyDef]] {
        if layer == .pad { return pad(field) }
        var r = rows(layer)
        guard layer == .letters else { return r }
        let layerKey = r[3][0]
        switch field {
        case .url:
            // No space in a web address: "." "/" and ".com" instead (swipe up for .org, :)
            r[3] = [layerKey, KeyDef(char: ".", alt: ":"), KeyDef(char: "/", alt: "-"),
                    KeyDef(char: ".com", alt: ".org", width: 2.6), KeyDef(action: .enter, width: 2)]
        case .email:
            r[3] = [layerKey, KeyDef(action: .space, width: 3.4), KeyDef(char: "@", alt: "_", width: 1.2),
                    KeyDef(char: ".", alt: "-"), KeyDef(action: .enter, width: 2)]
        default:
            break
        }
        return r
    }

    /// The letters without a space bar ("Gestures": strokes type space and punctuation,
    /// see `Stroke`). Delete is a tall, narrow key at the right edge, beside the A-L and
    /// Z-M rows (it ends row 1; the view stretches it over row 2 too). Shift, 123 and a
    /// wide return share a short row below (`gestureActionRowScale` of a letter row).
    public static func gestureLetters() -> [[KeyDef]] {
        let r = rows(.letters)
        return [
            r[0],
            r[1] + [KeyDef(action: .backspace)],
            // No stroke types a comma, so a flick up on M does (in place of the colon)
            letterRow("zxcvbnm", "%-+=/;,"),
            [KeyDef(action: .shift), KeyDef(action: .layer, label: "123", layer: .numbers),
             KeyDef(action: .enter, width: 2)],
        ]
    }

    /// The Gestures layout's action row is this much of a letter row's height.
    public static let gestureActionRowScale = 0.55

    /// The number pad: 1-9, then 0 with a decimal point, phone symbols or nothing.
    public static func pad(_ field: FieldTraits.Kind) -> [[KeyDef]] {
        let digits = ["123", "456", "789"].map { $0.map { KeyDef.key($0) } }
        var last: [KeyDef]
        switch field {
        case .decimal: last = [KeyDef(char: "."), KeyDef(char: "0")]
        case .phone: last = [KeyDef(char: "+", alt: "*"), KeyDef(char: "0", alt: "#")]
        default: last = [KeyDef(char: "0", width: 2)]
        }
        last.append(KeyDef(action: .backspace))
        return digits + [last]
    }

    public static func rows(_ layer: LayerName) -> [[KeyDef]] {
        switch layer {
        case .pad:
            return pad(.number)
        case .emoji:
            return []
        case .letters:
            return [
                letterRow("qwertyuiop", "1234567890"),
                letterRow("asdfghjkl", "@#$&*()'\""),
                [KeyDef(action: .shift, width: 1.4)] + letterRow("zxcvbnm", "%-+=/;:") + [KeyDef(action: .backspace, width: 1.4)],
                bottomRow(layerKey: KeyDef(action: .layer, label: "123", layer: .numbers, width: 1.4)),
            ]
        case .numbers:
            return [
                "1234567890".map { KeyDef.key($0) },
                "-/:;()$&@\"".map { KeyDef.key($0) },
                [KeyDef(action: .layer, label: "#+=", layer: .symbols, width: 1.4)]
                    + ".,?!'".map { KeyDef.key($0) }
                    + [KeyDef(action: .backspace, width: 1.4)],
                bottomRow(layerKey: KeyDef(action: .layer, label: "ABC", layer: .letters, width: 1.4)),
            ]
        case .symbols:
            return [
                "[]{}#%^*+=".map { KeyDef.key($0) },
                "_\\|~<>€£¥•".map { KeyDef.key($0) },
                [KeyDef(action: .layer, label: "123", layer: .numbers, width: 1.4)]
                    + ".,?!'".map { KeyDef.key($0) }
                    + [KeyDef(action: .backspace, width: 1.4)],
                bottomRow(layerKey: KeyDef(action: .layer, label: "ABC", layer: .letters, width: 1.4)),
            ]
        }
    }

    /// Long-press alternates.
    public static let accents: [String: [String]] = [
        "a": ["à", "á", "â", "ä", "æ", "ã", "å"],
        "e": ["è", "é", "ê", "ë", "ē"],
        "i": ["ì", "í", "î", "ï"],
        "o": ["ò", "ó", "ô", "ö", "õ", "ø", "œ"],
        "u": ["ù", "ú", "û", "ü"],
        "n": ["ñ"], "c": ["ç"], "s": ["ß"], "y": ["ÿ"],
        ".": ["…", "•", "·"],
        ",": [";", ":"],
        "-": ["–", "—", "_"],
        "'": ["’", "‘", "`"],
        "\"": ["“", "”", "«", "»"],
        "?": ["¿"], "!": ["¡"],
        "$": ["€", "£", "¥", "¢"],
        "/": ["\\", "|"],
        "0": ["°"],
    ]

    /// Physical neighbours on QWERTY, used by autocorrect's error model.
    public static let neighbours: [Character: Set<Character>] = {
        let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        let offsets: [Double] = [0, 0.5, 1.5]
        var pos: [Character: (Double, Double)] = [:]
        for (r, row) in rows.enumerated() {
            for (c, ch) in row.enumerated() { pos[ch] = (Double(c) + offsets[r], Double(r)) }
        }
        var map: [Character: Set<Character>] = [:]
        for (a, pa) in pos {
            var set = Set<Character>()
            for (b, pb) in pos where a != b {
                let dx = pa.0 - pb.0
                let dy = pa.1 - pb.1
                if abs(dy) <= 1 && abs(dx) <= 1.01 { set.insert(b) }
            }
            map[a] = set
        }
        return map
    }()
}
