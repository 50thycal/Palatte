/// The accented letters offered when a letter key is held down.
public enum Accents {
    private static let table: [Character: [String]] = [
        "a": ["à", "á", "â", "ä", "æ", "ã", "å", "ā"],
        "c": ["ç", "ć", "č"],
        "e": ["è", "é", "ê", "ë", "ē", "ė", "ę"],
        "i": ["î", "ï", "í", "ī", "į", "ì"],
        "l": ["ł"],
        "n": ["ñ", "ń"],
        "o": ["ô", "ö", "ò", "ó", "œ", "ø", "ō", "õ"],
        "s": ["ß", "ś", "š"],
        "u": ["û", "ü", "ù", "ú", "ū"],
        "y": ["ÿ", "ý"],
        "z": ["ž", "ź", "ż"],
    ]

    /// The variants of a letter, in the order shown (empty when it has none).
    public static func variants(for letter: String, uppercase: Bool = false) -> [String] {
        guard letter.count == 1, let c = letter.lowercased().first, let list = table[c] else { return [] }
        guard uppercase else { return list }
        // "ß".uppercased() is "SS": use the capital sharp s instead
        return list.map { $0 == "ß" ? "ẞ" : $0.uppercased() }
    }
}
