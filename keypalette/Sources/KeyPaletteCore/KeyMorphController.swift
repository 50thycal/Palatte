import Foundation

/// The "Adaptive keys" setting: Off / Gentle / Strong (see docs/KEY_MORPH.md).
public enum KeyMorphSetting: String, CaseIterable, Codable, Sendable {
    case off, gentle, strong, max

    /// Strong by default: the owner, a fast typist, kept hitting the key beside the one
    /// aimed at with Gentle.
    public static let `default` = KeyMorphSetting.strong

    public var title: String {
        switch self {
        case .off: return "Off"
        case .gentle: return "Gentle"
        case .strong: return "Strong"
        case .max: return "Max"
        }
    }

    /// The next setting, for a button that cycles through them.
    public var next: KeyMorphSetting {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    /// Fingers land below where the eye aims (the pad of the finger, not its tip, meets
    /// the glass), so a touch on a letter is moved up by this much of a key's height
    /// before deciding which key it is. Off leaves touches exactly where they land.
    public var aimShift: Double {
        switch self {
        case .off: return 0
        case .gentle: return 0.06
        case .strong: return 0.10
        case .max: return 0.14
        }
    }

    public var parameters: KeyMorphParameters {
        var p = KeyMorphParameters()
        switch self {
        case .off: p.enabled = false
        case .gentle: break
        case .strong:
            p.maxReachX = 0.30
            p.maxReachY = 0.20
        case .max:
            // Keys can take up to about 40% of the way into a neighbour when the next
            // letter is likely, and a smaller middle of each key is always that key
            p.maxReachX = 0.40
            p.maxReachY = 0.30
            p.anchorFraction = 0.5
            p.strength = 1.3
        }
        return p
    }
}

/// Everything the keyboard view needs for key morph, kept out of UIKit so it is
/// tested on Linux. The view tells it about layout and edits; `hitTest` asks it
/// which letter a touch meant.
///
/// The prior is computed once per edit (`textChanged`), not on the touch path.
/// The off-rules live here: the numbers and symbols layers, fields that aren't
/// language (URLs, email, code), and the tap right after a backspace.
public final class KeyMorphController {
    public var setting: KeyMorphSetting = .default {
        didSet {
            parameters = setting.parameters
            textChanged(before: before)
        }
    }
    public private(set) var parameters: KeyMorphParameters = KeyMorphSetting.default.parameters

    /// False on the numbers and symbols layers.
    public var lettersLayer = true
    /// False in URL, email and number fields, and where the field turns autocorrect off.
    public var textIsLanguage = true

    public private(set) var keys: [KeyTarget] = []
    private var before = ""
    /// False until the first prior has been computed.
    private var primed = false
    private var prior = LetterPrior.Result(probs: [:], wordStart: true)
    /// The tap after a backspace is a deliberate re-aim: trust the finger.
    private var suppressed = false
    /// Letters pressed but not yet typed (fast typists roll: the next finger lands
    /// before the last one lifts). The next touch's prior includes them.
    private var pending: [Character] = []
    private var pendingPrior: (text: String, result: LetterPrior.Result)?

    private let engine: LanguageEngine

    public init(engine: LanguageEngine) {
        self.engine = engine
        warm()
    }

    /// Compute the word-start letter distribution (a full dictionary scan, ~8 ms) now,
    /// not on a keystroke. Call at load and after switching profile (which clears it).
    public func warm() {
        _ = engine.nextLetterProbs(prefix: "")
    }

    public var isActive: Bool { parameters.enabled && lettersLayer && textIsLanguage && !suppressed }

    /// The letter keys, in the hit-test view's coordinates. Call on layout.
    public func setKeys(_ keys: [KeyTarget]) {
        self.keys = keys
    }

    /// After any edit, or when the text changed under the keyboard.
    public func textChanged(before: String) {
        self.before = before
        primed = true
        suppressed = false
        pending.removeAll()
        pendingPrior = nil
        prior = parameters.enabled ? LetterPrior.compute(engine: engine, before: before) : LetterPrior.Result(probs: [:], wordStart: true)
    }

    /// The system says the text changed (`textDidChange`, a selection moved). It also
    /// fires after the keyboard's own edits, so if the text is what we already have,
    /// keep the state (held keys, the after-backspace rule).
    public func refresh(before: String) {
        if !primed || before != self.before { textChanged(before: before) }
    }

    /// After a letter key typed: like `textChanged`, but keys still held down stay
    /// pending (only the one that lifted is now in the text).
    public func letterTyped(before: String) {
        let still = Array(pending.dropFirst())
        textChanged(before: before)
        pending = still
    }

    /// After a backspace: the next tap types exactly the key under the finger.
    public func didBackspace(before: String) {
        textChanged(before: before)
        suppressed = true
    }

    /// A letter key was pressed (touch down) and will type `ch` when it lifts.
    public func letterDown(_ ch: Character) {
        if pending.count < 4 { pending.append(Character(ch.lowercased())) }
    }

    /// The letter a touch at (x, y) should type, or nil to leave it to plain geometry
    /// (the feature is off, or the touch isn't on a letter key).
    public func resolve(x: Double, y: Double) -> KeyResolution? {
        guard isActive, !keys.isEmpty else { return nil }
        var p = prior
        if !pending.isEmpty {
            let text = before + String(pending)
            if pendingPrior?.text != text {
                pendingPrior = (text, LetterPrior.compute(engine: engine, before: text))
            }
            p = pendingPrior!.result
        }
        return KeyTargetModel.resolve(x: x, y: y, keys: keys, prior: p.probs, wordStart: p.wordStart, parameters: parameters)
    }
}
