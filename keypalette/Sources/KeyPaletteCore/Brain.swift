import Foundation

/// Everything the keyboard needs, wired together: the language engine, the
/// typing session and the Fix key, for the active profile. Switching profile
/// swaps the vocabulary, phrases, starters, shortcuts and fixes at once.
public final class Brain {
    public let engine: LanguageEngine
    public let session: TypingSession
    public private(set) var profile: Profile
    public private(set) var fixer: Fixer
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
        applyShortcuts()
        session.reset()
        fixer = Fixer(engine: engine, profile: profile)
    }

    /// The person's own text replacements from iOS. A profile's shortcut with the same
    /// trigger wins over one of these.
    public private(set) var systemShortcuts: [ShortcutEntry] = []

    public func setSystemShortcuts(_ list: [ShortcutEntry]) {
        systemShortcuts = list
        applyShortcuts()
    }

    /// Everything iOS shares with a keyboard (`requestSupplementaryLexicon`): the Text
    /// Replacements become shortcuts, and the entries whose two sides match (usually
    /// contact names) become words that are never corrected.
    public func setSystemLexicon(_ pairs: [(userInput: String, documentText: String)]) {
        var names = Set<String>()
        for p in pairs where p.userInput.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(p.documentText.trimmingCharacters(in: .whitespaces)) == .orderedSame {
            // A name may be several words ("Mary Ann"): each is known
            for w in p.userInput.split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "-" }) {
                names.insert(w.lowercased())
            }
        }
        engine.learned.subtract(contactNames.subtracting(names))
        contactNames = names
        engine.learned.formUnion(names)
        setSystemShortcuts(SystemShortcuts.entries(from: pairs))
    }

    private func applyShortcuts() {
        // Later entries replace earlier ones with the same trigger
        session.shortcuts = ShortcutTable(systemShortcuts + (profile.shortcuts.isEmpty ? ShortcutTable.defaults : profile.shortcuts))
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
