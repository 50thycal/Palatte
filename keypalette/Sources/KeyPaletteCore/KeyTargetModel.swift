import Foundation

// Key morph: invisible, anchored, language-biased tap targets.
// See docs/KEY_MORPH.md for the design and the reasons behind each default.
//
// Pure Swift, no UIKit, so it is tested on Linux. The UI layer builds a `KeyTarget`
// per letter key (in any unit, points included), asks `LetterPrior` for the
// next-letter distribution after each edit (not on touch), then on touch-down
// asks `resolve` which key the tap meant. Visuals never move.

/// A rectangle in the keyboard's coordinate space (points, or anything consistent).
public struct KTRect: Equatable, Sendable, Codable {
    public var x: Double, y: Double, w: Double, h: Double
    public init(x: Double, y: Double, w: Double, h: Double) {
        self.x = x; self.y = y; self.w = w; self.h = h
    }
    public var midX: Double { x + w / 2 }
    public var midY: Double { y + h / 2 }
    public func contains(_ px: Double, _ py: Double) -> Bool {
        px >= x && px < x + w && py >= y && py < y + h
    }
    /// Distance from a point to the rectangle (0 inside), per axis.
    func gap(_ px: Double, _ py: Double) -> (dx: Double, dy: Double) {
        (max(x - px, 0, px - (x + w)), max(y - py, 0, py - (y + h)))
    }
}

/// One key the model may choose. Only letter keys should be passed in: action keys
/// (shift, space, backspace...) are resolved by plain geometry and never stolen from
/// or into.
public struct KeyTarget: Equatable, Sendable {
    public var char: Character
    public var rect: KTRect
    public init(char: Character, rect: KTRect) {
        self.char = Character(char.lowercased())
        self.rect = rect
    }
}

/// Tunables. Lengths are in key widths (horizontal) and key heights (vertical) so
/// the same values work in portrait, landscape and on any phone.
public struct KeyMorphParameters: Equatable, Sendable, Codable {
    /// Master switch.
    public var enabled = true
    /// Weight of the language prior against touch position (0 = geometry only).
    public var strength = 1.0
    /// Spread of a person's taps around the aim point, in key widths / heights.
    public var sigmaX = 0.40
    public var sigmaY = 0.45
    /// Hard cap: a key can only claim taps this far past its plain boundary with a
    /// neighbour (half way between their centres), in key widths / heights. This is
    /// the "how much does a key grow" limit: 0.2 per side is a tap target about a
    /// third wider than the plain one (pitch 1.16 key widths -> 1.56 at most).
    public var maxReachX = 0.20
    public var maxReachY = 0.15
    /// Central part of every key (fraction of width and height) that always types
    /// that key, whatever the prior says (Gunawardana et al.'s anchoring).
    public var anchorFraction = 0.6
    /// Mixed into the prior so no letter is ever impossible.
    public var smoothing = 0.15
    /// The prior is weaker at the first letter of a word (it is far less certain).
    public var wordStartStrength = 0.5
    /// Ignore the prior when its best letter is below this (nothing to gain).
    public var minTopProbability = 0.2

    public init() {}
    public static let `default` = KeyMorphParameters()
}

/// What `resolve` decided.
public struct KeyResolution: Equatable, Sendable {
    /// The key the tap types.
    public var char: Character
    /// The key under the finger by geometry (nearest key in gaps: no dead space).
    public var geometric: Character
    /// True when the prior moved the tap off the key under the finger.
    public var overridden: Bool { char != geometric }
}

public enum KeyTargetModel {
    /// The key under (or nearest to) a point: plain geometry, with gaps between keys
    /// given to the nearest key so no tap is ever lost. Distances are in the rectangles'
    /// own units, the same rule as `KeyboardView.hitTest`, so the two always agree.
    public static func geometricKey(x: Double, y: Double, keys: [KeyTarget]) -> KeyTarget? {
        var best: KeyTarget?
        var bestD = Double.infinity
        for k in keys {
            if k.rect.contains(x, y) { return k }
            let g = k.rect.gap(x, y)
            let d = g.dx * g.dx + g.dy * g.dy
            if d < bestD { bestD = d; best = k }
        }
        return best
    }

    /// Which key a tap at (x, y) meant, given the next-letter prior.
    /// `offsets` are this person's learned aim offsets (phase 3), in key units.
    /// Cost: one pass over the keys (26 for letters), well under 0.1 ms.
    public static func resolve(x: Double, y: Double, keys: [KeyTarget], prior: [Character: Double],
                               wordStart: Bool = false, offsets: TouchOffsets? = nil,
                               parameters p: KeyMorphParameters = .default) -> KeyResolution? {
        guard let touched = geometricKey(x: x, y: y, keys: keys) else { return nil }
        let plain = KeyResolution(char: touched.char, geometric: touched.char)
        guard p.enabled, p.strength > 0, let top = prior.values.max(), top >= p.minTopProbability else {
            return plain
        }
        // Anchor: the middle of the touched key always types it
        let r = touched.rect
        let ax = r.w * (1 - p.anchorFraction) / 2
        let ay = r.h * (1 - p.anchorFraction) / 2
        if KTRect(x: r.x + ax, y: r.y + ay, w: r.w - 2 * ax, h: r.h - 2 * ay).contains(x, y) { return plain }

        let alpha = p.strength * (wordStart ? p.wordStartStrength : 1)
        let uniform = 1.0 / 26
        func score(_ k: KeyTarget) -> Double {
            let o = offsets?.offset(for: k.char) ?? (dx: 0, dy: 0)
            let dx = (x - (k.rect.midX + o.dx * k.rect.w)) / (k.rect.w * p.sigmaX)
            let dy = (y - (k.rect.midY + o.dy * k.rect.h)) / (k.rect.h * p.sigmaY)
            let lm = (1 - p.smoothing) * (prior[k.char] ?? 0) + p.smoothing * uniform
            return alpha * log(lm) - 0.5 * (dx * dx + dy * dy)
        }
        var best = touched
        var bestScore = score(touched)
        for k in keys where k.char != touched.char {
            // The cap: how far past the plain boundary (half way between the two
            // keys' centres) the tap is, per axis; only keys within reach may claim it
            let pastX = (abs(x - k.rect.midX) - abs(x - r.midX)) / 2
            let pastY = (abs(y - k.rect.midY) - abs(y - r.midY)) / 2
            guard pastX <= p.maxReachX * k.rect.w, pastY <= p.maxReachY * k.rect.h else { continue }
            let s = score(k)
            if s > bestScore { bestScore = s; best = k }
        }
        return KeyResolution(char: best.char, geometric: touched.char)
    }

    /// 0...1 per likely letter, for a debug overlay or (phase 2) a subtle glow.
    /// Letters below `minTopProbability` are absent (no cue).
    public static func emphasis(prior: [Character: Double], parameters p: KeyMorphParameters = .default) -> [Character: Double] {
        guard p.enabled, let top = prior.values.max(), top >= p.minTopProbability else { return [:] }
        var out: [Character: Double] = [:]
        for (ch, pr) in prior where pr >= p.minTopProbability {
            out[ch] = min(1, (pr - p.minTopProbability) / max(1e-9, 1 - p.minTopProbability))
        }
        return out
    }
}

/// The next-letter distribution for the text before the caret: the dictionary and
/// the profile's words (`nextLetterProbs`), blended with what the profile's phrase
/// model expects next (bigrams and trigrams).
public enum LetterPrior {
    /// Weight of the phrase model in the blend when it has an opinion.
    public static let phraseWeight = 0.5

    public struct Result: Equatable, Sendable {
        public var probs: [Character: Double]
        public var wordStart: Bool
    }

    public static func compute(engine: LanguageEngine, before: String) -> Result {
        let word = TextHelpers.trailingWord(before)
        let prefix = word.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        let wordStart = prefix.isEmpty
        // A word that is already unknown: the prior has nothing useful to say
        var probs = engine.nextLetterProbs(prefix: prefix).filter { $0.key.isLetter }

        let rest = String(before.dropLast(word.count))
        let context = TextHelpers.contextWords(rest)
        if !context.isEmpty {
            var phrase: [Character: Double] = [:]
            var mass = 0.0
            for (w, share) in engine.contextCounts(for: context) where w.count > prefix.count && w.hasPrefix(prefix) {
                let ch = w[w.index(w.startIndex, offsetBy: prefix.count)]
                guard ch.isLetter else { continue }
                phrase[ch, default: 0] += share
                mass += share
            }
            if mass > 0 {
                let lambda = probs.isEmpty ? 1 : phraseWeight
                var blended: [Character: Double] = [:]
                for (ch, v) in probs { blended[ch, default: 0] += (1 - lambda) * v }
                for (ch, v) in phrase { blended[ch, default: 0] += lambda * v / mass }
                probs = blended
            }
        }
        let total = probs.values.reduce(0, +)
        if total > 0 { for (k, v) in probs { probs[k] = v / total } }
        return Result(probs: probs, wordStart: wordStart)
    }
}

/// This person's aim: per key, the mean offset of their taps from the key centre,
/// in key widths / heights. Learned from taps that were not then deleted.
public struct TouchOffsets: Equatable, Sendable, Codable {
    public var dx: [String: Double] = [:]
    public var dy: [String: Double] = [:]
    public var count: [String: Int] = [:]
    /// Learning rate after the first few taps; offsets are clamped to `limit`.
    public var rate = 0.05
    public var limit = 0.3
    /// Taps on a key before its offset is used.
    public var minCount = 20

    public init() {}

    public func offset(for ch: Character) -> (dx: Double, dy: Double) {
        let k = String(ch)
        guard (count[k] ?? 0) >= minCount else { return (0, 0) }
        return (dx[k] ?? 0, dy[k] ?? 0)
    }

    /// Record a confirmed tap at (x, y) on `key`.
    public mutating func record(_ key: KeyTarget, x: Double, y: Double) {
        let k = String(key.char)
        let n = (count[k] ?? 0) + 1
        count[k] = n
        let ox = (x - key.rect.midX) / key.rect.w
        let oy = (y - key.rect.midY) / key.rect.h
        let a = max(rate, 1 / Double(n)) // running mean at first, then a slow moving average
        dx[k] = clamp((dx[k] ?? 0) + a * (ox - (dx[k] ?? 0)))
        dy[k] = clamp((dy[k] ?? 0) + a * (oy - (dy[k] ?? 0)))
    }

    private func clamp(_ v: Double) -> Double { min(limit, max(-limit, v)) }
}

/// Local counters for measuring the feature (never leaves the phone).
public struct KeyMorphStats: Equatable, Sendable, Codable {
    public var letterTaps = 0
    /// Taps the prior moved off the key under the finger.
    public var overrides = 0
    /// Overridden taps deleted with the next keystroke: the model got it wrong.
    public var overridesUndone = 0
    /// Any letter tap deleted with the next keystroke: the mistap proxy.
    public var letterTapsUndone = 0
    public var autocorrections = 0

    private var lastWasOverride = false
    private var lastWasLetter = false

    public init() {}

    public mutating func letter(_ r: KeyResolution) {
        letterTaps += 1
        if r.overridden { overrides += 1 }
        lastWasOverride = r.overridden
        lastWasLetter = true
    }

    public mutating func backspace() {
        if lastWasLetter { letterTapsUndone += 1 }
        if lastWasOverride { overridesUndone += 1 }
        lastWasLetter = false
        lastWasOverride = false
    }

    public mutating func other() {
        lastWasLetter = false
        lastWasOverride = false
    }

    /// Letter taps immediately deleted, per letter tap.
    public var mistapRate: Double { letterTaps == 0 ? 0 : Double(letterTapsUndone) / Double(letterTaps) }
    /// Share of overrides that were wrong. Above ~0.3 the model is hurting.
    public var overrideRegret: Double { overrides == 0 ? 0 : Double(overridesUndone) / Double(overrides) }
}
