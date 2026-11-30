import Foundation

/// Where the finger landed for each letter of the word being typed, so autocorrect can
/// tell a slip from a spelling: a tap on the border of "s" and "a" makes "a" a cheap
/// substitution, a tap dead in the middle of "s" makes it expensive. (Gboard does this
/// with a Gaussian spatial model; docs/KEY_MORPH.md phase 4.)
///
/// Points are in the keyboard's coordinates, with the letter keys' rectangles at the time
/// (`keys`), so distances are measured in key widths and heights, as in key morph.
public struct TouchTrace: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        public var char: Character
        /// Nil when the letter didn't come from a tap (swipe-down capital, accent strip).
        public var x: Double?
        public var y: Double?
        public init(char: Character, x: Double? = nil, y: Double? = nil) {
            self.char = Character(char.lowercased())
            self.x = x
            self.y = y
        }
    }

    public private(set) var points: [Point] = []
    /// The letter keys when the touches were recorded.
    public var keys: [KeyTarget] = []

    public init(points: [Point] = [], keys: [KeyTarget] = []) {
        self.points = points
        self.keys = keys
    }

    public var isEmpty: Bool { points.isEmpty }

    public mutating func append(_ p: Point) { points.append(p) }
    public mutating func removeLast() { if !points.isEmpty { points.removeLast() } }
    public mutating func clear() { points.removeAll() }

    /// The trace belongs to this word: same letters, in order (case aside).
    public func matches(_ word: String) -> Bool {
        !points.isEmpty && points.map(\.char) == Array(word.lowercased())
    }

    /// Weight of the spatial evidence. One edit costs 3 log-prior units in the
    /// corrector's score, so 1/3 would make cost = Δ(log-likelihood) / 3 exactly
    /// Bayesian. 0.2 is tuned on the touch-slip benchmark (AutocorrectBenchmarkTests):
    /// it fixed the most slips with the fewest wrong fixes (1/3: 1,496 fixed, 142 wrong;
    /// 0.2: 1,537 and 111 of 1,656).
    public static let costScale = 0.2
    /// A substitution never becomes free: even a border tap leaves some doubt.
    public static let minCost = 0.1

    /// Substitution costs per typed position, 128 per position (by ASCII byte), for
    /// `EditDistance.cost`: positions with a touch get spatial costs for the letters;
    /// others (and every non-letter) keep `base`.
    func substitutionRows(base: [Double], neighbour: (UInt8, UInt8) -> Bool,
                          sigmaX: Double = KeyMorphParameters.default.sigmaX,
                          sigmaY: Double = KeyMorphParameters.default.sigmaY) -> [Double]? {
        guard !points.isEmpty, !keys.isEmpty else { return nil }
        var rect: [UInt8: KTRect] = [:]
        for k in keys { if let a = k.char.asciiValue { rect[a] = k.rect } }
        var rows = [Double](repeating: 1, count: points.count * 128)
        var any = false
        for (i, p) in points.enumerated() {
            let t = min(127, Int(p.char.asciiValue ?? 127))
            let off = i * 128
            for g in 0..<128 { rows[off + g] = base[t * 128 + g] }
            guard let x = p.x, let y = p.y, let tr = rect[UInt8(t)] else { continue }
            func d2(_ r: KTRect) -> Double {
                let dx = (x - r.midX) / (r.w * sigmaX), dy = (y - r.midY) / (r.h * sigmaY)
                return dx * dx + dy * dy
            }
            let dt = d2(tr)
            for (g, r) in rect where Int(g) != t {
                let spatial = min(1, max(Self.minCost, Self.costScale * 0.5 * (d2(r) - dt)))
                // A neighbouring key is judged by the touch alone; a far key can only get
                // cheaper (a vowel swap is a spelling, not a slip: keep its own cost)
                rows[off + Int(g)] = neighbour(UInt8(t), g) ? spatial : min(base[t * 128 + Int(g)], spatial)
            }
            any = true
        }
        return any ? rows : nil
    }
}
