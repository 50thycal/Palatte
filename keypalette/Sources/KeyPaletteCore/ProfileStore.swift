import Foundation

/// Where profiles live and which one is active. The app writes them; the
/// keyboard extension reads them, through the App Group container they share.
/// Without a container (an unsigned build) it falls back to the process's own
/// folder, and the extension falls back to the profiles bundled in its resources.
public final class ProfileStore {
    public static let appGroup = "group.com.appfarm.keypalette"

    public let directory: URL
    private let defaults: UserDefaults
    private let fm = FileManager.default

    private static let activeKey = "activeProfile"
    private static let learnedKey = "learnedWords"
    private static let keyMorphKey = "keyMorph"
    private static let learnTypingKey = "learnTyping"
    private static let historyResetKey = "typingHistoryResetAt"
    private static let typingLogKey = "typingLogUntil"
    private static let statusKey = "keyboardStatus"
    private static let maxLearned = 500

    public init(directory: URL, defaults: UserDefaults = .standard) {
        self.directory = directory
        self.defaults = defaults
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// The App Group container the app and the keyboard share, or nil when this build
    /// isn't signed with the App Group (then each keeps its own data and they can't see
    /// each other's: the app shows that as a problem instead of failing quietly).
    public static var sharedContainer: URL? {
        #if canImport(Darwin)
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
        #else
        return nil
        #endif
    }

    /// This process's own folder, used when there's no shared container.
    public static var localFolder: URL {
        let fm = FileManager.default
        return (fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory)
            .appendingPathComponent("KeyPalette", isDirectory: true)
    }

    /// The shared store: the App Group container if this build is signed with it.
    public static func shared() -> ProfileStore {
        let fm = FileManager.default
        #if canImport(Darwin)
        if let group = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return ProfileStore(directory: group.appendingPathComponent("Profiles"),
                                defaults: UserDefaults(suiteName: appGroup) ?? .standard)
        }
        #endif
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        return ProfileStore(directory: support.appendingPathComponent("KeyPalette/Profiles"))
    }

    private func file(for id: String) -> URL {
        let safe = id.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? String($0) : "_" }.joined()
        return directory.appendingPathComponent("\(safe).json")
    }

    /// Every stored profile, in a steady order (by name).
    public func profiles() -> [Profile] {
        let urls = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { try? Profile.decode(Data(contentsOf: $0)) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func save(_ profile: Profile) throws {
        try profile.encoded().write(to: file(for: profile.id), options: .atomic)
    }

    public func delete(id: String) {
        try? fm.removeItem(at: file(for: id))
        if activeProfileID == id { activeProfileID = nil }
    }

    /// Copy profiles from a folder (the ones bundled in the app) that aren't stored yet.
    @discardableResult
    public func installMissing(from folder: URL) -> Int {
        let urls = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var n = 0
        for u in urls where u.pathExtension == "json" {
            guard let data = try? Data(contentsOf: u), let p = try? Profile.decode(data) else { continue }
            if !fm.fileExists(atPath: file(for: p.id).path) {
                try? save(p)
                n += 1
            }
        }
        return n
    }

    /// Profiles in a folder, without storing them (the extension's fallback).
    public static func profiles(in folder: URL) -> [Profile] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { try? Profile.decode(Data(contentsOf: $0)) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public var activeProfileID: String? {
        get { defaults.string(forKey: Self.activeKey) }
        set { defaults.set(newValue, forKey: Self.activeKey) }
    }

    /// The "Adaptive keys" setting (key morph). The app writes it, the keyboard reads it.
    public var keyMorph: KeyMorphSetting {
        get { defaults.string(forKey: Self.keyMorphKey).flatMap(KeyMorphSetting.init(rawValue:)) ?? .default }
        set { defaults.set(newValue.rawValue, forKey: Self.keyMorphKey) }
    }

    /// Learn from typing (word pairs and the person's own words, kept on the phone).
    public var learnTyping: Bool {
        get { defaults.object(forKey: Self.learnTypingKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.learnTypingKey) }
    }

    /// When the person last asked to forget what the keyboard learned. The keyboard
    /// clears any history older than this when it next appears.
    public var typingHistoryResetAt: Date? {
        defaults.object(forKey: Self.historyResetKey) as? Date
    }

    public func requestTypingHistoryReset(at date: Date = Date()) {
        defaults.set(date, forKey: Self.historyResetKey)
    }

    /// The typing log records until this time (nil: off). Turning it on sets it 7 days ahead.
    public var typingLogUntil: Date? {
        get { defaults.object(forKey: Self.typingLogKey) as? Date }
        set { defaults.set(newValue, forKey: Self.typingLogKey) }
    }

    public func typingLogIsOn(now: Date = Date()) -> Bool {
        (typingLogUntil ?? .distantPast) > now
    }

    // MARK: Keyboard status (written by the keyboard, shown in the app)

    /// The keyboard reports in each time it opens, so the app can show it is connected,
    /// whether it has Full Access, and whether its last typing-log save worked.
    public struct KeyboardStatus: Codable, Equatable, Sendable {
        public var seen: Date
        public var fullAccess: Bool
        public var logSaveFailed: Bool
        public init(seen: Date = Date(), fullAccess: Bool, logSaveFailed: Bool = false) {
            self.seen = seen
            self.fullAccess = fullAccess
            self.logSaveFailed = logSaveFailed
        }
    }

    public var keyboardStatus: KeyboardStatus? {
        get { defaults.data(forKey: Self.statusKey).flatMap { try? JSONDecoder().decode(KeyboardStatus.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.statusKey) }
    }

    // MARK: Learned words

    public func learnedWords() -> [String] {
        defaults.stringArray(forKey: Self.learnedKey) ?? []
    }

    public func addLearned(_ word: String) {
        let w = word.lowercased()
        var list = learnedWords()
        guard !list.contains(w) else { return }
        list.append(w)
        defaults.set(Array(list.suffix(Self.maxLearned)), forKey: Self.learnedKey)
    }

    /// Words learned into another store (the keyboard's own settings, from builds that
    /// had no App Group) are added here once, then removed there. Returns how many moved.
    @discardableResult
    public func takeLearnedWords(from other: UserDefaults) -> Int {
        guard other !== defaults, let words = other.stringArray(forKey: Self.learnedKey), !words.isEmpty else { return 0 }
        words.forEach(addLearned)
        other.removeObject(forKey: Self.learnedKey)
        return words.count
    }

    public func clearLearned() {
        defaults.removeObject(forKey: Self.learnedKey)
    }
}
