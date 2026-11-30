import Foundation

/// The emoji the keyboard offers: every emoji iOS 17 can draw, by category in the
/// system keyboard's order, with the words each one stands for. Data:
/// `Data/emoji-en.tsv`, from github/gemoji (MIT, see `Data/emoji-en.LICENSE.txt`).
public final class EmojiIndex {
    public struct Entry: Equatable, Sendable {
        public let emoji: String
        public let category: String
        /// Its names and tags ("pizza"; "heart", "love").
        public let names: [String]
    }

    public private(set) var entries: [Entry] = []
    /// Categories in order, each with its emoji in order.
    public private(set) var categories: [(name: String, emoji: [String])] = []
    /// word -> (score, order) of the emoji it can mean: 2 for the emoji's own name, 1 for a tag.
    private var byWord: [String: [(score: Int, order: Int)]] = [:]
    /// Words too common for a tag alone to pick an emoji ("you", "the", "good"). An emoji's
    /// own one-word name still counts ("car" -> 🚗).
    public var commonWords: Set<String> = []

    /// One emoji per line: emoji, category, one-word names, one-word tags (tab-separated).
    public init(tsv: String) {
        var cats: [String: [String]] = [:]
        var catOrder: [String] = []
        for line in tsv.split(separator: "\n") where !line.hasPrefix("#") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 3, !f[0].isEmpty else { continue }
            let names = f[2].split(separator: " ").map(String.init)
            let order = entries.count
            entries.append(Entry(emoji: f[0], category: f[1], names: names))
            if cats[f[1]] == nil { catOrder.append(f[1]) }
            cats[f[1], default: []].append(f[0])
            // Flags are found by browsing, not by word: their names are codes and places
            guard f[1] != "Flags" else { continue }
            for n in names where n.count >= 3 { byWord[n, default: []].append((2, order)) }
            if f.count > 3 {
                for t in f[3].split(separator: " ") where t.count >= 3 { byWord[String(t), default: []].append((1, order)) }
            }
        }
        categories = catOrder.map { ($0, cats[$0] ?? []) }
    }

    public static func load(_ url: URL) -> EmojiIndex? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return EmojiIndex(tsv: text)
    }

    /// Everyday words whose emoji the data only lists as a tag (or picks badly).
    static let preferred: [String: String] = [
        "love": "❤️", "happy": "😊", "sad": "😢", "money": "💰", "thanks": "🙏", "thank": "🙏",
        "yes": "👍", "yeah": "👍", "good": "👍", "great": "👍", "nice": "👌", "okay": "👌",
        "sleep": "😴", "home": "🏠", "wine": "🍷", "sun": "☀️", "snow": "❄️", "rain": "🌧️",
        "party": "🎉", "celebrate": "🎉", "congrats": "🎉", "congratulations": "🎉",
        "lol": "😂", "haha": "😂", "laugh": "😂", "funny": "😂", "cool": "😎", "sorry": "😔",
        "hello": "👋", "bye": "👋", "night": "🌙", "morning": "☀️", "think": "🤔", "work": "💼",
        "run": "🏃", "wow": "😮", "omg": "😱", "kiss": "😘", "food": "🍽️", "hungry": "😋",
        "sick": "🤒", "hot": "🥵", "cold": "🥶", "dead": "💀", "fire": "🔥", "star": "⭐",
        "win": "🏆", "best": "💯", "water": "💧", "perfect": "💯", "please": "🙏", "hug": "🤗",
    ]
    /// Words that match an emoji nobody wants mid-sentence (keycaps for number words).
    static let blocked: Set<String> = ["one", "two", "three", "four", "five", "six", "seven", "eight",
                                       "nine", "ten", "times", "back", "end", "looks", "man", "woman"]

    /// The emoji a word stands for ("pizza" -> 🍕, "rocket" -> 🚀), or nil: a few everyday
    /// words by hand, then the emoji's own name, then a tag unless the word is too common.
    /// Plurals find the singular.
    public func emoji(for word: String) -> String? {
        let w = word.lowercased()
        guard w.count >= 3, !Self.blocked.contains(w) else { return nil }
        if let e = Self.preferred[w] { return e }
        var keys = [w]
        if w.hasSuffix("es") { keys.append(String(w.dropLast(2))) }
        if w.hasSuffix("s") { keys.append(String(w.dropLast())) }
        for key in keys {
            guard let list = byWord[key] else { continue }
            let usable = commonWords.contains(w) ? list.filter { $0.score == 2 } : list
            if let best = usable.max(by: { ($0.score, -$0.order) < ($1.score, -$1.order) }) {
                return entries[best.order].emoji
            }
        }
        return nil
    }
}

/// The emoji used most recently, newest first (the emoji keyboard's first page).
public struct EmojiRecents: Codable, Equatable, Sendable {
    public private(set) var list: [String] = []
    public static let max = 32

    public init(list: [String] = []) {
        self.list = Array(list.prefix(Self.max))
    }

    public mutating func use(_ emoji: String) {
        list.removeAll { $0 == emoji }
        list.insert(emoji, at: 0)
        if list.count > Self.max { list.removeLast(list.count - Self.max) }
    }
}
