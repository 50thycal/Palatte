import Foundation

/// An opt-in record of every keystroke, for tuning the keyboard to one person: which key
/// was under the finger, where on it the finger landed, what was typed, how long since
/// the last key, and what adaptive keys and autocorrect did (and whether it was undone).
///
/// Off by default. When on, it runs for a set time (7 days) and stops by itself. It is
/// never recorded in password, web address, email or number fields. It stays on the phone
/// unless the person exports it from the app. It does contain the letters they typed:
/// that is what tells a slip from a misspelling.
public struct KeystrokeEvent: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case letter, space, backspace, wordDelete, punctuation, returnKey
        case suggestion, emoji, autocorrect, undoAutocorrect, feedback, other
    }

    public var kind: Kind
    /// Seconds since the log started, and since the event before.
    public var t: Double = 0
    public var dt: Double?
    /// What it typed (the letter, the suggestion, the emoji).
    public var typed: String?
    /// The key under the finger (it differs from `typed` when adaptive keys moved the tap).
    public var key: String?
    /// Where the finger landed relative to that key's centre, in key widths and heights
    /// (positive: right, down). 0.5 is the key's edge.
    public var dx: Double?
    public var dy: Double?
    /// The key's size in points.
    public var keyW: Double?
    public var keyH: Double?
    /// Autocorrect: the word as typed and what it became.
    public var from: String?
    public var to: String?
    public var landscape: Bool?

    public init(kind: Kind, typed: String? = nil, key: String? = nil, dx: Double? = nil, dy: Double? = nil,
                keyW: Double? = nil, keyH: Double? = nil, from: String? = nil, to: String? = nil, landscape: Bool? = nil) {
        self.kind = kind
        self.typed = typed
        self.key = key
        self.dx = dx
        self.dy = dy
        self.keyW = keyW
        self.keyH = keyH
        self.from = from
        self.to = to
        self.landscape = landscape
    }

    /// Adaptive keys moved this tap to a neighbouring key.
    public var morphed: Bool {
        guard kind == .letter, let key, let typed else { return false }
        return key.lowercased() != typed.lowercased()
    }
}

public final class TypingLog {
    public struct File: Codable, Equatable, Sendable {
        public var format = "keypalette-typing-log"
        public var version = 1
        public var started = Date()
        public var events: [KeystrokeEvent] = []
        public init() {}
    }

    public private(set) var file: File
    /// The newest events are kept past this (about 10 MB of JSON).
    public static let maxEvents = 100_000
    /// This log's cap (a short in-memory log of the last keystrokes uses a small one).
    public let cap: Int
    public private(set) var unsaved = 0
    private var lastAt: Date?

    public init(file: File = File(), cap: Int = TypingLog.maxEvents) {
        self.file = file
        self.cap = cap
    }

    public convenience init?(json: Data) {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        guard let f = try? d.decode(File.self, from: json), f.format == "keypalette-typing-log" else { return nil }
        self.init(file: f)
    }

    public var events: [KeystrokeEvent] { file.events }
    public var count: Int { file.events.count }

    public func record(_ event: KeystrokeEvent, at date: Date = Date()) {
        var e = event
        e.t = (date.timeIntervalSince(file.started) * 1000).rounded() / 1000
        if let last = lastAt { e.dt = (date.timeIntervalSince(last) * 1000).rounded() / 1000 }
        lastAt = date
        file.events.append(e)
        if file.events.count > cap { file.events.removeFirst(file.events.count - cap) }
        unsaved += 1
    }

    public func json() -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return (try? e.encode(file)) ?? Data()
    }

    public func markSaved() { unsaved = 0 }

    public func clear() {
        file = File()
        unsaved = 0
        lastAt = nil
    }

    /// What the log says about this person's typing, for the app to show.
    public func summary() -> TypingLogSummary { TypingLogSummary(events: file.events) }
}

/// The numbers worth knowing from a typing log.
public struct TypingLogSummary: Equatable, Sendable {
    public var keystrokes = 0
    public var letters = 0
    public var backspaces = 0
    public var autocorrections = 0
    public var autocorrectionsUndone = 0
    /// Taps adaptive keys moved to a neighbouring key.
    public var morphed = 0
    /// Median seconds between letters within a word (pauses over 2 s left out).
    public var medianLetterInterval: Double?
    /// Per key: how many taps, and the average landing offset (key widths/heights).
    public var keys: [String: (count: Int, dx: Double, dy: Double)] = [:]

    public init() {}

    public init(events: [KeystrokeEvent]) {
        keystrokes = events.count
        var intervals: [Double] = []
        var sums: [String: (n: Int, dx: Double, dy: Double)] = [:]
        var previous: KeystrokeEvent.Kind?
        for e in events {
            switch e.kind {
            case .letter:
                letters += 1
                if e.morphed { morphed += 1 }
                if previous == .letter, let dt = e.dt, dt < 2 { intervals.append(dt) }
                if let k = e.key?.lowercased(), let dx = e.dx, let dy = e.dy {
                    let s = sums[k] ?? (0, 0, 0)
                    sums[k] = (s.n + 1, s.dx + dx, s.dy + dy)
                }
            case .backspace, .wordDelete: backspaces += 1
            case .autocorrect: autocorrections += 1
            case .undoAutocorrect: autocorrectionsUndone += 1
            default: break
            }
            previous = e.kind
        }
        if !intervals.isEmpty {
            let sorted = intervals.sorted()
            medianLetterInterval = sorted[sorted.count / 2]
        }
        for (k, s) in sums { keys[k] = (s.n, s.dx / Double(s.n), s.dy / Double(s.n)) }
    }

    public static func == (a: TypingLogSummary, b: TypingLogSummary) -> Bool {
        a.keystrokes == b.keystrokes && a.letters == b.letters && a.backspaces == b.backspaces
    }

    /// Backspaces per letter typed: how often a key is taken back.
    public var backspaceRate: Double { letters == 0 ? 0 : Double(backspaces) / Double(letters) }

    /// Words per minute while typing a word (5 letters a word), from the median gap.
    public var wordsPerMinute: Double? {
        medianLetterInterval.map { $0 > 0 ? 60 / ($0 * 5) : 0 }
    }

    /// The keys hit furthest from their centre on average (with enough taps to tell).
    public func furthestOffCentre(_ n: Int = 3, minTaps: Int = 20) -> [(key: String, dx: Double, dy: Double)] {
        keys.filter { $0.value.count >= minTaps }
            .sorted { hypot($0.value.dx, $0.value.dy) > hypot($1.value.dx, $1.value.dy) }
            .prefix(n).map { ($0.key, $0.value.dx, $0.value.dy) }
    }
}

/// Where the typing log is kept: the App Group container, so the app can show and export
/// what the keyboard recorded. (The keyboard can write there only with Full Access; the
/// app's "Try it" screen always can.)
public struct TypingLogStore {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static func shared() -> TypingLogStore {
        let fm = FileManager.default
        #if canImport(Darwin)
        if let group = fm.containerURL(forSecurityApplicationGroupIdentifier: ProfileStore.appGroup) {
            return TypingLogStore(url: group.appendingPathComponent("typing-log.json"))
        }
        #endif
        let dir = (fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory)
            .appendingPathComponent("KeyPalette", isDirectory: true)
        return TypingLogStore(url: dir.appendingPathComponent("typing-log.json"))
    }

    public func load() -> TypingLog {
        (try? Data(contentsOf: url)).flatMap(TypingLog.init(json:)) ?? TypingLog()
    }

    /// False when the file can't be written (the keyboard without Full Access).
    @discardableResult
    public func save(_ json: Data) -> Bool {
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? json.write(to: url, options: .atomic)) != nil
    }

    public func delete() {
        try? FileManager.default.removeItem(at: url)
    }
}
