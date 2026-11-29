import Foundation

/// A large list of valid English words (US and UK spellings, every inflection), used
/// only to answer "is this a real word?" so autocorrect leaves it alone. Correction
/// *targets* still come from the ranked word list: a rare valid word is a bad guess
/// for what someone meant.
///
/// Stored as one sorted, newline-separated byte buffer with an offset table and
/// searched by binary search: about 1.5 MB for 105k words, versus 4 MB or more as a
/// `Set<String>`, and it loads in a millisecond or two (no per-word allocation).
///
/// Data: `Data/lexicon-en.txt`, from SCOWL (size 60) via the en_US and en_GB Hunspell
/// dictionaries; see `Data/lexicon-en.LICENSE.txt`.
public struct Lexicon: Sendable {
    private let bytes: [UInt8]
    private let starts: [Int32]

    public var count: Int { starts.count }

    /// `data` is sorted (byte order), lowercase, one word per line.
    public init(sortedLines data: Data) {
        let b = [UInt8](data)
        var s: [Int32] = []
        s.reserveCapacity(b.count / 9)
        var lineStart = 0
        for (i, c) in b.enumerated() where c == 10 {
            if i > lineStart { s.append(Int32(lineStart)) }
            lineStart = i + 1
        }
        if lineStart < b.count { s.append(Int32(lineStart)) }
        bytes = b
        starts = s
    }

    /// For tests and small lists: any order, any case.
    public init(words: [String]) {
        let sorted = Set(words.map { $0.lowercased() }).sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
        self.init(sortedLines: Data(sorted.joined(separator: "\n").utf8))
    }

    public static func load(_ url: URL) -> Lexicon? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return Lexicon(sortedLines: data)
    }

    /// Whether `word` (lowercase) is in the list.
    public func contains(_ word: String) -> Bool {
        let w = Array(word.utf8)
        var lo = 0
        var hi = starts.count
        while lo < hi {
            let mid = (lo + hi) / 2
            let c = compare(entry: mid, w)
            if c == 0 { return true }
            if c < 0 { lo = mid + 1 } else { hi = mid }
        }
        return false
    }

    /// Entry `i` compared with `w`: negative if the entry sorts first.
    private func compare(entry i: Int, _ w: [UInt8]) -> Int {
        var p = Int(starts[i])
        var j = 0
        while true {
            let endOfEntry = p >= bytes.count || bytes[p] == 10
            let endOfWord = j >= w.count
            if endOfEntry && endOfWord { return 0 }
            if endOfEntry { return -1 }
            if endOfWord { return 1 }
            if bytes[p] != w[j] { return Int(bytes[p]) - Int(w[j]) }
            p += 1
            j += 1
        }
    }
}
