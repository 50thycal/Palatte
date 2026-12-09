import Foundation

/// Gesture typing without a space bar (the "Gestures" layout): a long stroke across the
/// letter keys types space or punctuation instead of a letter.
///
/// - down: space; down twice quickly: return (the space becomes the return)
/// - right: period
/// - left, short (about a key): delete one character; left, long: delete the word
/// - up: question mark; up twice quickly: exclamation mark (the "?" becomes "!")
///
/// A stroke has to be long (more than about a key) so a sloppy fast tap stays a tap;
/// a short flick on one key keeps its own meaning (up: the key's symbol, down: capital).
public enum Stroke: String, Sendable, CaseIterable {
    case up, down, left, right
    /// A long swipe left: delete the word before the caret.
    case wordLeft

    /// What a stroke types, or nil for left, which deletes (up's second stroke is
    /// handled by `PunctuationStrokes`).
    public var text: String? {
        switch self {
        case .down: return " "
        case .right: return "."
        case .left, .wordLeft: return nil
        case .up: return "?"
        }
    }

    /// A short swipe left (one character) needs only about a key: no flick goes left.
    public static func shortThreshold(keyWidth: Double) -> Double {
        max(36, keyWidth)
    }

    /// How far a finger must travel for a stroke, given the key's width in points.
    /// Far on purpose (about two and a half keys): a flick up for a key's symbol or down for
    /// a capital often runs well past the key, and must stay a flick. Only a deliberate
    /// long swipe is space, punctuation or delete.
    public static func threshold(keyWidth: Double) -> Double {
        max(90, keyWidth * 2.5)
    }

    /// The stroke for a finger that moved (dx, dy) points (y grows downward), or nil when
    /// it hasn't gone far enough. The longer axis decides; a diagonal near 45° still picks one.
    public static func classify(dx: Double, dy: Double, keyWidth: Double) -> Stroke? {
        let distance = (dx * dx + dy * dy).squareRoot()
        if dx < 0, abs(dx) > abs(dy) {
            if distance >= threshold(keyWidth: keyWidth) { return .wordLeft }
            return distance >= shortThreshold(keyWidth: keyWidth) ? .left : nil
        }
        guard distance >= threshold(keyWidth: keyWidth) else { return nil }
        if abs(dy) >= abs(dx) { return dy > 0 ? .down : .up }
        return dx > 0 ? .right : .left
    }
}

/// Turns "?" into "!" when a second up stroke follows quickly.
public struct PunctuationStrokes: Sendable {
    /// Two up strokes within this are one "!" (seconds).
    public static let doubleWindow: TimeInterval = 0.7
    private var lastQuestion: Date?

    public init() {}

    public enum Result: Equatable, Sendable {
        /// Type this.
        case type(String)
        /// Delete the "?" just typed (and the space typed after it, if any) and put "!" there.
        case replace(delete: Int, insert: String)
    }

    /// An up stroke at `now`; `before` is the text before the caret.
    public mutating func up(at now: Date, before: String) -> Result {
        if let last = lastQuestion, now.timeIntervalSince(last) <= Self.doubleWindow {
            // After a suggestion the "?" comes with a space ("word? ")
            if before.hasSuffix("?") { lastQuestion = nil; return .replace(delete: 1, insert: "!") }
            if before.hasSuffix("? ") { lastQuestion = nil; return .replace(delete: 2, insert: "! ") }
        }
        lastQuestion = now
        return .type("?")
    }

    /// Anything else typed: a later up stroke starts afresh.
    public mutating func reset() { lastQuestion = nil; lastSpace = nil }

    private var lastSpace: Date?

    public enum DownResult: Equatable, Sendable {
        /// Type a space.
        case space
        /// Delete the space just typed and do what return does (new line, send, search…).
        case returnReplacingSpace
    }

    /// A down stroke at `now`; `before` is the text before the caret.
    public mutating func down(at now: Date, before: String) -> DownResult {
        if let last = lastSpace, now.timeIntervalSince(last) <= Self.doubleWindow, before.hasSuffix(" ") {
            lastSpace = nil
            return .returnReplacingSpace
        }
        lastSpace = now
        return .space
    }
}
