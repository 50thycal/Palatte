import Foundation

/// A note the person writes from the keyboard's feedback button ("autocorrect changed
/// 'hed' to 'he'd'"), saved with what was happening at that moment: the keystrokes just
/// before it, the text around the caret, the field and the profile. Read in the app
/// and exported from there (docs/FEEDBACK.md).
public struct FeedbackNote: Codable, Equatable, Sendable, Identifiable {
    public var id = UUID()
    public var date = Date()
    public var text: String
    /// The text before and after the caret when the note was started (a short tail).
    public var before: String?
    public var after: String?
    /// The field's kind ("text", "url", "email", …) and the active profile's name.
    public var field: String?
    public var profile: String?
    /// The keystrokes just before the note (`t` is seconds before the note, negative).
    public var recent: [KeystrokeEvent] = []
    /// Where the note sits in the typing log, if it was recording (seconds since its start).
    public var logTime: Double?
    public var appVersion: String?

    public init(text: String, before: String? = nil, after: String? = nil, field: String? = nil,
                profile: String? = nil, recent: [KeystrokeEvent] = [], logTime: Double? = nil, appVersion: String? = nil) {
        self.text = text
        self.before = before
        self.after = after
        self.field = field
        self.profile = profile
        self.recent = recent
        self.logTime = logTime
        self.appVersion = appVersion
    }

    /// The last `n` keystrokes of a log, timed relative to `now` (negative seconds).
    public static func recent(from log: TypingLog, last n: Int = 40, now: Date = Date()) -> [KeystrokeEvent] {
        let offset = now.timeIntervalSince(log.file.started)
        return log.events.suffix(n).map { e in
            var e = e
            e.t = ((e.t - offset) * 1000).rounded() / 1000
            return e
        }
    }
}

public struct FeedbackFile: Codable, Equatable, Sendable {
    public var format = "keypalette-feedback"
    public var version = 1
    public var notes: [FeedbackNote] = []
    public init(notes: [FeedbackNote] = []) { self.notes = notes }
}

/// The notes, in the App Group so the app can list and export them. (The keyboard can
/// write there only with Full Access.)
public struct FeedbackStore {
    public let url: URL
    public static let maxNotes = 500

    public init(url: URL) {
        self.url = url
    }

    /// The App Group's notes (where the app reads them), or nil without the App Group.
    public static func shared() -> FeedbackStore? {
        ProfileStore.sharedContainer.map { FeedbackStore(url: $0.appendingPathComponent("feedback.json")) }
    }

    /// This process's own notes: where the keyboard keeps a note it couldn't share, until
    /// it can (`moveAll(to:)`).
    public static func local() -> FeedbackStore {
        FeedbackStore(url: ProfileStore.localFolder.appendingPathComponent("feedback.json"))
    }

    /// Move every note here into `other` (oldest first), and delete them here once they're
    /// written there. Returns how many moved.
    @discardableResult
    public func moveAll(to other: FeedbackStore) -> Int {
        let notes = load()
        guard !notes.isEmpty else { return 0 }
        let merged = other.load() + notes.filter { n in !other.load().contains { $0.id == n.id } }
        guard other.save(merged.sorted { $0.date < $1.date }) else { return 0 }
        delete()
        return notes.count
    }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public func load() -> [FeedbackNote] {
        guard let data = try? Data(contentsOf: url),
              let f = try? Self.decoder.decode(FeedbackFile.self, from: data) else { return [] }
        return f.notes
    }

    public func json(_ notes: [FeedbackNote]) -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys, .prettyPrinted]
        return (try? e.encode(FeedbackFile(notes: notes))) ?? Data()
    }

    /// Add a note. False when it can't be written (the keyboard without Full Access).
    @discardableResult
    public func add(_ note: FeedbackNote) -> Bool {
        var notes = load()
        notes.append(note)
        if notes.count > Self.maxNotes { notes.removeFirst(notes.count - Self.maxNotes) }
        return save(notes)
    }

    @discardableResult
    public func save(_ notes: [FeedbackNote]) -> Bool {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? json(notes).write(to: url, options: .atomic)) != nil
    }

    public func delete() {
        try? FileManager.default.removeItem(at: url)
    }
}
