/// The person's own Text Replacement list (Settings > General > Keyboard > Text
/// Replacement), which iOS hands every keyboard without Full Access. It also lists
/// contact names (trigger and phrase are the same word): those aren't shortcuts.
public enum SystemShortcuts {
    public static func entries(from pairs: [(userInput: String, documentText: String)]) -> [ShortcutEntry] {
        var out: [ShortcutEntry] = []
        for p in pairs {
            let trigger = p.userInput.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = p.documentText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trigger.count >= 2, !text.isEmpty, !trigger.contains(where: \.isWhitespace),
                  trigger.lowercased() != text.lowercased() else { continue }
            out.append(ShortcutEntry(trigger: trigger, expansion: text))
        }
        return out
    }
}
