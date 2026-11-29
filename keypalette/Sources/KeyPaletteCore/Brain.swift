import Foundation

/// Everything the keyboard needs, wired together: the language engine, the
/// typing session and the Fix key, for the active profile. Switching profile
/// swaps the vocabulary, phrases, starters, shortcuts and fixes at once.
public final class Brain {
    public let engine: LanguageEngine
    public let session: TypingSession
    public private(set) var profile: Profile
    public private(set) var fixer: Fixer
    /// The person's iOS Text Replacements (from the system's supplementary lexicon).
    public private(set) var systemReplacements: [ShortcutEntry] = []
    /// Names from their contacts: never corrected.
    public private(set) var contactNames: Set<String> = []

    public init(words: [String], lexicon: Lexicon? = nil, profile: Profile = .plain, now: @escaping () -> Date = Date.init) {
        engine = LanguageEngine(words: words)
        engine.lexicon = lexicon
        session = TypingSession(engine: engine, now: now)
        self.profile = profile
        fixer = Fixer(engine: engine, profile: profile)
        activate(profile)
    }

    public func activate(_ profile: Profile) {
        self.profile = profile
        engine.personal = profile.words
        engine.phraseModel = profile.bigrams.isEmpty && profile.trigrams.isEmpty ? nil : ProfilePhraseModel(profile)
        engine.setStarters(profile.starters)
        // The person's iOS Text Replacements first, so a profile's own shortcut wins a clash
        session.shortcuts = ShortcutTable(systemReplacements + (profile.shortcuts.isEmpty ? ShortcutTable.defaults : profile.shortcuts))
        session.reset()
        fixer = Fixer(engine: engine, profile: profile)
    }

    /// What iOS shares with a keyboard (`requestSupplementaryLexicon`): pairs of what the
    /// person types and what it means. A pair whose two sides differ is a Text Replacement
    /// ("omw" -> "On my way!"); one whose sides match is a word to know, usually a
    /// contact's name.
    public func setSystemLexicon(_ pairs: [(userInput: String, documentText: String)]) {
        var names = Set<String>()
        var replacements: [ShortcutEntry] = []
        for p in pairs {
            let input = p.userInput.trimmingCharacters(in: .whitespaces)
            if input.caseInsensitiveCompare(p.documentText) == .orderedSame {
                // A name may be several words ("Mary Ann"): each is known
                for w in input.split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "-" }) {
                    names.insert(w.lowercased())
                }
            } else if ShortcutTable.validate(ShortcutEntry(trigger: input, expansion: p.documentText)) == nil {
                replacements.append(ShortcutEntry(trigger: input, expansion: p.documentText))
            }
        }
        engine.learned.subtract(contactNames)
        contactNames = names
        engine.learned.formUnion(names)
        systemReplacements = replacements
        activate(profile)
    }

    /// Run a hotkey's built-in action over the text before the caret.
    public func run(action: String, before: String) -> Edit {
        switch action {
        case "fix":
            let fixed = fixer.fix(before)
            return fixed == before ? .none : Edit(delete: before.count, insert: fixed)
        default:
            return .none
        }
    }
}
