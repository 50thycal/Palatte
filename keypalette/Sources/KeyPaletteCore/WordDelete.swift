/// How much "delete a word" removes: the swipe-left gesture on the delete key, and
/// holding it down for a while.
public enum WordDelete {
    /// The number of characters before the caret that make up the last word, with the
    /// spaces after it. A run of punctuation counts as one word ("wait..." removes "...").
    public static func count(before: String) -> Int {
        let chars = Array(before)
        var i = chars.count
        while i > 0, chars[i - 1].isWhitespace { i -= 1 }
        guard i > 0 else { return chars.count }
        let word = isWordCharacter(chars[i - 1])
        while i > 0, !chars[i - 1].isWhitespace, isWordCharacter(chars[i - 1]) == word { i -= 1 }
        return chars.count - i
    }

    private static func isWordCharacter(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "'" || c == "\u{2019}"
    }
}
