import Foundation

/// Sound-alike respellings for autocorrect: how people who spell by ear write a word
/// ("fone", "nite", "enuf", "thanx", "skool"). The edit-distance model scores these
/// badly (f->ph is two edits), so each typed word that isn't a known word is also
/// respelled by these rules, and a respelling that lands on a common word becomes a
/// strong candidate.
enum Phonetic {
    /// (pattern, replacement, credit). "^" anchors at the start, "$" at the end. Strong
    /// rules (credit 1) are respellings only sound explains; weak ones (credit 0) are
    /// common slips too, so they only help when nothing else fits better.
    static let rules: [(String, String, Double)] = [
        ("ph", "f", 1), ("f", "ph", 1),
        ("ite$", "ight", 1), ("ite", "ight", 1), ("ie", "igh", 1),
        ("uf$", "ough", 1), ("u$", "ough", 1), ("o$", "ough", 1), ("ot$", "ought", 1), ("af$", "augh", 1),
        ("sk", "sch", 1), ("sh", "sch", 1), ("ch", "tch", 1),
        ("eez$", "ease", 1), ("nx$", "nks", 1), ("x", "ks", 1), ("x", "cks", 1),
        ("^w", "wh", 1), ("able$", "ible", 1), ("er$", "or", 1), ("^n", "kn", 1), ("j", "g", 1),
        ("k", "ch", 0), ("k", "c", 0), ("c", "k", 0), ("k", "ck", 0),
        ("z", "s", 0), ("ee", "ea", 0), ("e", "ea", 0), ("y$", "e", 0),
        ("o", "ou", 0), ("u", "ou", 0), ("u", "oo", 0), ("oo", "u", 0), ("s", "ss", 0),
    ]

    /// Respellings of `word` by one rule, then two, with the credit each earns: the
    /// rules' credits, and a penalty of 1.5 for needing two rules.
    static func variants(of word: String) -> [(String, Double)] {
        var out: [String: Double] = [:]
        let first = apply(word)
        for (v, c) in first { out[v] = max(out[v] ?? -.infinity, c) }
        for (v, c) in first {
            for (w, d) in apply(v) where w != word {
                out[w] = max(out[w] ?? -.infinity, c + d - 1.5)
            }
        }
        return out.map { ($0.key, $0.value) }
    }

    private static func apply(_ word: String) -> [(String, Double)] {
        let chars = Array(word)
        var out: [(String, Double)] = []
        for (pattern, replacement, credit) in rules {
            let atStart = pattern.hasPrefix("^")
            let atEnd = pattern.hasSuffix("$")
            let p = Array(pattern.dropFirst(atStart ? 1 : 0).dropLast(atEnd ? 1 : 0))
            guard !p.isEmpty, p.count <= chars.count else { continue }
            for i in 0...(chars.count - p.count) {
                if atStart && i != 0 { break }
                if atEnd && i != chars.count - p.count { continue }
                if Array(chars[i..<(i + p.count)]) == p {
                    out.append((String(chars[..<i]) + replacement + String(chars[(i + p.count)...]), credit))
                }
            }
        }
        return out
    }
}
