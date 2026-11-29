import Foundation

/// What this person actually types, learned as they go: which word follows which
/// (bigrams and trigrams), and how often they use each word. It feeds autocorrect and
/// next-word suggestions the same way a profile's phrase model does, so "I jut" becomes
/// "I just" once they have typed "I just" a few times. A word they type and keep three
/// times becomes theirs and is never corrected.
///
/// Words are recorded one word late (when the next word is finished), so a word deleted
/// straight away is never learned. It stays on the phone: the keyboard keeps it in its
/// own container, and it is capped in size, so old habits fade as new ones come in.
public final class TypingHistory: PhraseModel {
    public struct Data: Codable, Equatable, Sendable {
        public var bigrams: [String: [String: Double]] = [:]
        public var trigrams: [String: [String: Double]] = [:]
        public var words: [String: Double] = [:]
        public var created = Date()
        public init() {}
    }

    public private(set) var data: Data
    /// Uses before a word the dictionary doesn't know counts as the person's own.
    public static let learnAfter = 3.0
    /// Size cap: past this many entries, every count is halved and the smallest dropped.
    public var maxEntries = 30_000
    /// Words recorded since the last save.
    public private(set) var unsaved = 0
    private var recorded = 0

    public init(data: Data = Data()) {
        self.data = data
    }

    public convenience init?(json: Foundation.Data) {
        guard let d = try? JSONDecoder().decode(Data.self, from: json) else { return nil }
        self.init(data: d)
    }

    public func json() -> Foundation.Data {
        (try? JSONEncoder().encode(data)) ?? Foundation.Data()
    }

    public func markSaved() { unsaved = 0 }

    public func reset() {
        data = Data()
        unsaved = 0
    }

    public var isEmpty: Bool { data.words.isEmpty }

    /// A word the person has typed and kept often enough to be theirs.
    public func isLearned(_ word: String) -> Bool {
        (data.words[word] ?? 0) >= Self.learnAfter
    }

    // MARK: Recording

    /// Call after a word is finished (space, punctuation, return), with the text before
    /// the caret. It records the word *before* the one just finished, with its context.
    public func recordCommit(textBefore: String) {
        let tokens = Self.tokens(String(textBefore.suffix(240)))
        // tokens: (word, sentenceBreakBefore). The last one was just finished; record the one before it
        guard tokens.count >= 2 else { return }
        let i = tokens.count - 2
        let w = tokens[i].word
        guard Self.isLearnable(w) else { return }
        data.words[w, default: 0] += 1
        if i >= 1, !tokens[i].breakBefore {
            let a = tokens[i - 1].word
            data.bigrams[a, default: [:]][w, default: 0] += 1
            if i >= 2, !tokens[i - 1].breakBefore {
                data.trigrams["\(tokens[i - 2].word) \(a)", default: [:]][w, default: 0] += 1
            }
        }
        unsaved += 1
        pruneIfNeeded()
    }

    /// Words of the text, lowercase ("I" stays "I"), each marked if a sentence (or line)
    /// ended before it.
    static func tokens(_ text: String) -> [(word: String, breakBefore: Bool)] {
        var out: [(String, Bool)] = []
        var current = ""
        var sawBreak = true
        for c in text {
            if c.isLetter || c.isNumber || c == "'" || c == "\u{2019}" {
                current.append(c == "\u{2019}" ? "'" : c)
            } else {
                if !current.isEmpty {
                    out.append((normalise(current), sawBreak))
                    current = ""
                    sawBreak = false
                }
                if ".!?\n".contains(c) { sawBreak = true }
            }
        }
        if !current.isEmpty { out.append((normalise(current), sawBreak)) }
        return out
    }

    private static func normalise(_ w: String) -> String {
        let l = w.lowercased()
        return l == "i" || l.hasPrefix("i'") ? "I" + l.dropFirst() : l
    }

    /// Plain words only: no numbers, nothing very long (a pasted link), no single letters
    /// except "a" and "I".
    static func isLearnable(_ w: String) -> Bool {
        guard w.count <= 24, w.allSatisfy({ $0.isLetter || $0 == "'" }) else { return false }
        return w.count > 1 || w == "a" || w == "I"
    }

    private var entryCount: Int {
        data.words.count + data.bigrams.values.reduce(0) { $0 + $1.count } + data.trigrams.values.reduce(0) { $0 + $1.count }
    }

    private func pruneIfNeeded() {
        // Counting every entry is a full pass: only do it every 200 words
        recorded += 1
        guard recorded % 200 == 0, entryCount > maxEntries else { return }
        func halve(_ d: inout [String: Double]) {
            for (k, v) in d {
                let h = v / 2
                if h < 1 { d[k] = nil } else { d[k] = h }
            }
        }
        // Learned words keep their status through pruning (a floor of `learnAfter`)
        for (k, v) in data.words {
            data.words[k] = v >= Self.learnAfter ? max(Self.learnAfter, v / 2) : (v / 2 < 1 ? nil : v / 2)
        }
        for k in data.bigrams.keys {
            halve(&data.bigrams[k]!)
            if data.bigrams[k]!.isEmpty { data.bigrams[k] = nil }
        }
        for k in data.trigrams.keys {
            halve(&data.trigrams[k]!)
            if data.trigrams[k]!.isEmpty { data.trigrams[k] = nil }
        }
    }

    // MARK: PhraseModel

    public func next(after context: [String]) -> (bigrams: [WeightedWord], trigrams: [WeightedWord]) {
        guard let last = context.last.map(Self.normalise) else { return ([], []) }
        let bi = (data.bigrams[last] ?? [:]).map { WeightedWord(word: $0.key.lowercased(), count: $0.value) }
        var tri: [WeightedWord] = []
        if context.count >= 2 {
            let key = "\(Self.normalise(context[context.count - 2])) \(last)"
            tri = (data.trigrams[key] ?? [:]).map { WeightedWord(word: $0.key.lowercased(), count: $0.value) }
        }
        return (bi, tri)
    }
}

/// Where the keyboard keeps its typing history: a JSON file in its own container
/// (writable without Full Access, and never shared). The app can't read it; it can
/// only ask for a reset through `ProfileStore.requestTypingHistoryReset()`.
public struct TypingHistoryStore {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// The process's own Application Support folder.
    public static func local() -> TypingHistoryStore {
        let fm = FileManager.default
        let dir = (fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory)
            .appendingPathComponent("KeyPalette", isDirectory: true)
        return TypingHistoryStore(url: dir.appendingPathComponent("typing-history.json"))
    }

    public func load() -> TypingHistory {
        (try? Data(contentsOf: url)).flatMap(TypingHistory.init(json:)) ?? TypingHistory()
    }

    /// Write a snapshot (call `history.json()` on the main thread, write anywhere).
    public func save(_ json: Data) {
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? json.write(to: url, options: .atomic)
    }

    public func delete() {
        try? FileManager.default.removeItem(at: url)
    }
}
