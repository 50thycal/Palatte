import SwiftUI
import KeyPaletteCore

@main
struct KeyPaletteApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model)
        }
    }
}

/// The app's data: profiles in the shared store, and the English word list.
final class AppModel: ObservableObject {
    @Published var profiles: [Profile] = []
    let store = ProfileStore.shared()
    /// "Adaptive keys" (key morph): stored where the keyboard extension reads it
    @Published var keyMorph: KeyMorphSetting = .default {
        didSet { store.keyMorph = keyMorph }
    }
    /// "Learn from my typing" (the keyboard keeps what it learns on the phone)
    @Published var learnTyping = true {
        didSet { store.learnTyping = learnTyping }
    }
    /// The opt-in typing log: on until this date (nil: off)
    @Published var typingLogUntil: Date?
    /// What the log holds so far (refreshed when the Setup screen shows)
    @Published var typingLogSummary = TypingLogSummary()
    @Published var typingLogCount = 0
    let typingLogStore = TypingLogStore.shared()
    /// Notes from the keyboard's feedback button
    @Published var feedbackNotes: [FeedbackNote] = []
    let feedbackStore = FeedbackStore.shared() ?? FeedbackStore.local()
    /// False when this build isn't signed with the App Group: the app and the keyboard
    /// then can't see each other's settings, notes or log (Setup says so).
    let hasSharedContainer = ProfileStore.sharedContainer != nil
    @Published var keyboardStatus: ProfileStore.KeyboardStatus?

    let words: [String]
    let lexicon = Bundle.main.url(forResource: "lexicon-en", withExtension: "txt", subdirectory: "Data").flatMap(Lexicon.load)
    /// The language engine, for building profiles from text (loaded when first needed)
    lazy var engine: LanguageEngine = {
        let e = LanguageEngine(words: words)
        e.lexicon = lexicon
        return e
    }()

    init() {
        if let url = Bundle.main.url(forResource: "words-en", withExtension: "txt", subdirectory: "Data"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            words = text.split(separator: "\n").map(String.init)
        } else {
            words = []
        }
        // The profiles that ship with the app, never over what you've edited
        if let dir = Bundle.main.url(forResource: "profiles", withExtension: nil, subdirectory: "Data") {
            store.installMissing(from: dir)
        }
        keyMorph = store.keyMorph
        learnTyping = store.learnTyping
        reload()
        refreshTypingLog()
        refreshFeedback()
    }

    func refreshFeedback() {
        feedbackNotes = feedbackStore.load()
        keyboardStatus = store.keyboardStatus
    }

    func deleteFeedback() {
        feedbackStore.delete()
        refreshFeedback()
    }

    /// The notes to share, as one JSON file named with today's date.
    func feedbackExport() -> URL? {
        let notes = feedbackStore.load()
        guard !notes.isEmpty else { return nil }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("keypalette-feedback-\(f.string(from: Date())).json")
        return (try? feedbackStore.json(notes).write(to: url, options: .atomic)) != nil ? url : nil
    }

    var typingLogOn: Bool {
        get { (typingLogUntil ?? .distantPast) > Date() }
        set {
            typingLogUntil = newValue ? Date().addingTimeInterval(7 * 86_400) : nil
            store.typingLogUntil = typingLogUntil
        }
    }

    func refreshTypingLog() {
        typingLogUntil = store.typingLogUntil
        let log = typingLogStore.load()
        typingLogCount = log.count
        typingLogSummary = log.summary()
    }

    func deleteTypingLog() {
        typingLogStore.delete()
        refreshTypingLog()
    }

    /// A copy of the log to share, named with today's date.
    func typingLogExport() -> URL? {
        let log = typingLogStore.load()
        guard log.count > 0 else { return nil }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("keypalette-typing-log-\(f.string(from: Date())).json")
        return (try? log.json().write(to: url, options: .atomic)) != nil ? url : nil
    }

    func reload() {
        profiles = store.profiles()
    }

    func save(_ profile: Profile) {
        try? store.save(profile)
        reload()
    }

    func delete(_ profile: Profile) {
        store.delete(id: profile.id)
        reload()
    }

    func importProfile(from url: URL) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            var p = try Profile.decode(Data(contentsOf: url))
            if profiles.contains(where: { $0.id == p.id }) { p.id += "-\(Int(Date().timeIntervalSince1970))" }
            save(p)
            return nil
        } catch ProfileError.newerSchema {
            return "That profile is from a newer version of Key Palette."
        } catch {
            return "That file isn't a Key Palette profile."
        }
    }
}
