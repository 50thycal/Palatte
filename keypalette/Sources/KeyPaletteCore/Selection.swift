import Foundation

// Select mode (docs/SELECT_MODE.md). iOS gives a keyboard no way to select text in
// the app: it can insert, delete before the caret, move the caret, and read the text
// around it. So the selection lives in the keyboard: a range around the caret, shown
// in the keyboard and acted on with those operations.

/// How much to select.
public enum SelectScope: String, CaseIterable, Sendable {
    case word, sentence, paragraph, all

    public var title: String {
        switch self {
        case .word: return "Word"
        case .sentence: return "Sentence"
        case .paragraph: return "Paragraph"
        case .all: return "All"
        }
    }
}

/// A range around the caret: `back` characters before it and `forward` after it.
public struct TextSelection: Equatable, Sendable {
    public var back: Int
    public var forward: Int
    public var text: String
    /// Text the person selected with the system's own handles: the keyboard can read it
    /// and replace it, but its position is the app's, not the keyboard's.
    public var isSystem = false

    public init(back: Int, forward: Int, text: String, isSystem: Bool = false) {
        self.back = back
        self.forward = forward
        self.text = text
        self.isSystem = isSystem
    }

    public var isEmpty: Bool { text.isEmpty }

    /// The system's selection, as the keyboard sees it (`selectedText`).
    public static func system(_ text: String) -> TextSelection {
        TextSelection(back: 0, forward: 0, text: text, isSystem: true)
    }
}

public enum Selector {
    public enum Edge: Sendable { case start, end }

    private static func isWordChar(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "'" || c == "\u{2019}"
    }

    private static func make(_ b: [Character], _ a: [Character], back: Int, forward: Int) -> TextSelection {
        TextSelection(back: back, forward: forward, text: String(b.suffix(back)) + String(a.prefix(forward)))
    }

    /// The `scope` around the caret. `before` and `after` are what the field shows the
    /// keyboard (`documentContextBeforeInput` / `AfterInput`), often only part of a long text.
    public static func select(_ scope: SelectScope, before: String, after: String) -> TextSelection {
        let b = Array(before), a = Array(after)
        switch scope {
        case .word:
            var back = 0, forward = 0
            while back < b.count, isWordChar(b[b.count - 1 - back]) { back += 1 }
            while forward < a.count, isWordChar(a[forward]) { forward += 1 }
            if back == 0 && forward == 0 {
                // Between words: the last word before the caret (skipping spaces), else the next one
                var i = b.count
                while i > 0, !isWordChar(b[i - 1]) { i -= 1 }
                var j = i
                while j > 0, isWordChar(b[j - 1]) { j -= 1 }
                if j < i {
                    // The word and what follows it up to the caret (its space)
                    return make(b, a, back: b.count - j, forward: 0)
                }
                var k = 0
                while k < a.count, !isWordChar(a[k]) { k += 1 }
                var m = k
                while m < a.count, isWordChar(a[m]) { m += 1 }
                return make(b, a, back: 0, forward: m)
            }
            return make(b, a, back: back, forward: forward)
        case .sentence:
            // Back to just after the last sentence end, without leading spaces
            var i = b.count
            while i > 0, !".!?\n".contains(b[i - 1]) { i -= 1 }
            while i < b.count, b[i].isWhitespace { i += 1 }
            // Forward through the next sentence end (and its closing quote or bracket)
            var j = 0
            while j < a.count, !".!?\n".contains(a[j]) { j += 1 }
            if j < a.count, a[j] != "\n" {
                j += 1
                while j < a.count, ".!?\"')\u{201D}".contains(a[j]) { j += 1 }
            }
            return make(b, a, back: b.count - i, forward: j)
        case .paragraph:
            var i = b.count
            while i > 0, b[i - 1] != "\n" { i -= 1 }
            var j = 0
            while j < a.count, a[j] != "\n" { j += 1 }
            return make(b, a, back: b.count - i, forward: j)
        case .all:
            return make(b, a, back: b.count, forward: a.count)
        }
    }

    /// Move one edge by whole words: `words` > 0 grows the selection (the start moves
    /// left, the end moves right), < 0 shrinks it. It never shrinks past the caret.
    public static func adjust(_ s: TextSelection, edge: Edge, words: Int, before: String, after: String) -> TextSelection {
        guard !s.isSystem, words != 0 else { return s }
        let b = Array(before), a = Array(after)
        var back = min(s.back, b.count), forward = min(s.forward, a.count)
        for _ in 0..<abs(words) {
            switch (edge, words > 0) {
            case (.start, true):
                var i = b.count - back
                while i > 0, !isWordChar(b[i - 1]) { i -= 1 }
                while i > 0, isWordChar(b[i - 1]) { i -= 1 }
                back = b.count - i
            case (.start, false):
                var i = b.count - back
                while i < b.count, isWordChar(b[i]) { i += 1 }
                while i < b.count, !isWordChar(b[i]) { i += 1 }
                back = b.count - i
            case (.end, true):
                var j = forward
                while j < a.count, !isWordChar(a[j]) { j += 1 }
                while j < a.count, isWordChar(a[j]) { j += 1 }
                forward = j
            case (.end, false):
                var j = forward
                while j > 0, !isWordChar(a[j - 1]) { j -= 1 }
                while j > 0, isWordChar(a[j - 1]) { j -= 1 }
                forward = j
            }
        }
        return make(b, a, back: back, forward: forward)
    }

    /// The edits that put `replacement` where the selection is (empty: delete it), in order.
    /// For a keyboard selection: move the caret to its end, then delete and insert. For the
    /// system's selection, the field does the work: inserting replaces it, one delete removes it.
    public static func replace(_ s: TextSelection, with replacement: String) -> [Edit] {
        if s.isSystem {
            return [replacement.isEmpty ? Edit(delete: 1) : Edit(insert: replacement)]
        }
        guard !s.isEmpty else { return replacement.isEmpty ? [] : [Edit(insert: replacement)] }
        var edits: [Edit] = []
        if s.forward > 0 { edits.append(Edit(cursorForward: s.forward)) }
        edits.append(Edit(delete: s.back + s.forward, insert: replacement))
        return edits
    }
}

/// Text copied or cut in select mode, newest first: the keyboard's own clipboard. It works
/// without Full Access; with Full Access the system clipboard gets each copy as well.
public struct ClipStore: Codable, Equatable, Sendable {
    public private(set) var clips: [String] = []
    public static let max = 20
    /// Longer copies are kept whole on the system clipboard but trimmed here.
    public static let maxLength = 5000

    public init(clips: [String] = []) {
        self.clips = Array(clips.prefix(Self.max))
    }

    public mutating func add(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let t = String(text.prefix(Self.maxLength))
        clips.removeAll { $0 == t }
        clips.insert(t, at: 0)
        if clips.count > Self.max { clips.removeLast(clips.count - Self.max) }
    }

    public mutating func remove(at index: Int) {
        guard clips.indices.contains(index) else { return }
        clips.remove(at: index)
    }

    public mutating func clear() { clips = [] }

    /// A one-line preview for a chip: "first words…".
    public static func preview(_ text: String, length: Int = 24) -> String {
        let one = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return one.count > length ? String(one.prefix(length - 1)) + "…" : one
    }
}

/// One select-mode session: the scope, the selection, which edge a drag moves, and the
/// actions. Pure state: each action returns the edits for the host to apply in order, and
/// the text to copy (to the keyboard's clipboard, and the system's with Full Access).
public final class SelectSession {
    public enum Action: Sendable, Equatable {
        case copy, cut, delete, fix, changeCase
        case paste(String)
    }

    public struct Result: Equatable, Sendable {
        public var edits: [Edit]
        public var copied: String?
        /// Select mode stays open (so "Aa" can be tapped again): the others close it.
        public var staysOpen: Bool
    }

    public private(set) var scope: SelectScope
    public private(set) var selection: TextSelection
    public private(set) var edge: Selector.Edge = .start
    private var before: String
    private var after: String

    /// Starts on the system's selection if there is one, else on the word at the caret.
    public init(before: String, after: String, systemSelection: String? = nil, scope: SelectScope = .word) {
        self.before = before
        self.after = after
        self.scope = scope
        if let s = systemSelection, !s.isEmpty {
            selection = .system(s)
        } else {
            selection = Selector.select(scope, before: before, after: after)
        }
    }

    /// The text changed under the keyboard: start over from the scope.
    public func update(before: String, after: String) {
        self.before = before
        self.after = after
        if !selection.isSystem { selection = Selector.select(scope, before: before, after: after) }
    }

    public func setScope(_ s: SelectScope) {
        scope = s
        selection = Selector.select(s, before: before, after: after)
    }

    /// Drag while holding space: positive grows the selection by words, negative shrinks it.
    public func drag(words: Int) {
        selection = Selector.adjust(selection, edge: edge, words: words, before: before, after: after)
    }

    public func toggleEdge() {
        edge = edge == .start ? .end : .start
    }

    /// The selection in its place in the text, for the panel's preview: up to `around`
    /// characters on each side (cut at a word, with "…" where cut), and the selected text.
    /// iOS has no way for a keyboard to highlight text in the app, so this is the highlight.
    public func preview(around: Int = 40) -> (before: String, selected: String, after: String) {
        guard !selection.isSystem else { return ("", selection.text, "") }
        var b = String(before.dropLast(selection.back))
        var a = String(after.dropFirst(selection.forward))
        if b.count > around {
            b = String(b.suffix(around))
            if let sp = b.firstIndex(of: " ") { b = String(b[b.index(after: sp)...]) }
            b = "…" + b
        }
        if a.count > around {
            a = String(a.prefix(around))
            if let sp = a.lastIndex(of: " ") { a = String(a[..<sp]) }
            a += "…"
        }
        return (b, selection.text, a)
    }

    public func perform(_ action: Action, fixer: Fixer) -> Result {
        let text = selection.text
        switch action {
        case .copy:
            return Result(edits: [], copied: text.isEmpty ? nil : text, staysOpen: false)
        case .cut:
            return Result(edits: Selector.replace(selection, with: ""), copied: text.isEmpty ? nil : text, staysOpen: false)
        case .delete:
            return Result(edits: Selector.replace(selection, with: ""), copied: nil, staysOpen: false)
        case .fix:
            let fixed = fixer.fix(text)
            return Result(edits: fixed == text ? [] : Selector.replace(selection, with: fixed), copied: nil, staysOpen: false)
        case .changeCase:
            let changed = TextHelpers.nextCase(text)
            guard changed != text, !text.isEmpty else { return Result(edits: [], copied: nil, staysOpen: true) }
            let edits = Selector.replace(selection, with: changed)
            // The caret ends after the new text: the selection is now that text, before the caret
            if !selection.isSystem {
                before = String(before.dropLast(selection.back)) + changed
                after = String(after.dropFirst(selection.forward))
                selection = TextSelection(back: changed.count, forward: 0, text: changed)
            } else {
                selection = .system(changed)
            }
            return Result(edits: edits, copied: nil, staysOpen: true)
        case .paste(let clip):
            return Result(edits: Selector.replace(selection, with: clip), copied: nil, staysOpen: false)
        }
    }
}
