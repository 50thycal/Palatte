import SwiftUI
import KeyPaletteCore

struct RootView: View {
    var body: some View {
        TabView {
            SetupView()
                .tabItem { Label("Setup", systemImage: "keyboard") }
            ProfilesView()
                .tabItem { Label("Profiles", systemImage: "paintpalette") }
            PlaygroundView()
                .tabItem { Label("Try it", systemImage: "text.cursor") }
        }
    }
}

struct SetupView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var showForget = false
    @State private var showDeleteLog = false
    @State private var exportURL: URL?
    @State private var feedbackURL: URL?
    @State private var showDeleteFeedback = false

    var body: some View {
        NavigationStack {
            List {
                Section("Turn it on") {
                    step(1, "Open Settings › General › Keyboard › Keyboards")
                    step(2, "Tap Add New Keyboard… and choose Key Palette")
                    step(3, "In any app, hold 🌐 (or tap it) to switch to Key Palette")
                }
                Section {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
                Section(header: Text("Typing"), footer: Text("Adaptive keys: when a letter is very likely next (u after q), a tap near its edge types it. The keys don't move, and the middle of every key always types that key. Strong reaches a little further, Max further still. Touches also count a little higher than they land (fingers land below where you aim). You can change it on the keyboard too: tap 123, then the target button. Off in web address, email and number fields.")) {
                    Picker("Adaptive keys", selection: $model.keyMorph) {
                        ForEach(KeyMorphSetting.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                Section(header: Text("Learning"), footer: Text("The keyboard learns which words you put together and the words you use, so it corrects and predicts the way you write. It also knows your contacts' names and your Text Replacements from iOS Settings. What it learns stays on this phone and is never sent anywhere.")) {
                    Toggle("Learn from my typing", isOn: $model.learnTyping)
                    Button("Forget what it learned", role: .destructive) { showForget = true }
                        .confirmationDialog("Forget everything the keyboard learned from your typing?", isPresented: $showForget, titleVisibility: .visible) {
                            Button("Forget", role: .destructive) { model.store.requestTypingHistoryReset() }
                        } message: {
                            Text("It happens the next time the keyboard opens. Your profiles and their words are kept.")
                        }
                }
                connectionSection
                feedbackSection
                typingLogSection
                Section("Good to know") {
                    Text("Key Palette works fully without “Allow Full Access”. Turning it on only lets select mode (the ⌶ button above the keys) copy to and paste from the iPhone clipboard; otherwise copies go to Key Palette's own clip tray. Either way, nothing you type leaves your phone.")
                    Text("It doesn't appear in password fields: iOS always uses its own keyboard there.")
                    Text("For voice dictation, tap 🌐 to switch to Apple's keyboard and use its microphone.")
                }
            }
            .navigationTitle("Key Palette")
            .onAppear(perform: refreshAll)
            // Coming back from another app: the keyboard may have saved notes and keystrokes
            .onChange(of: scenePhase) { _, phase in if phase == .active { refreshAll() } }
        }
    }

    private func refreshAll() {
        model.refreshTypingLog()
        model.refreshFeedback()
        exportURL = model.typingLogExport()
        feedbackURL = model.feedbackExport()
    }

    /// Whether the keyboard and the app can see each other's data, and when the keyboard
    /// last opened. Notes and the typing log only reach the app through this.
    private var connectionSection: some View {
        Section(header: Text("Keyboard connection")) {
            if !model.hasSharedContainer {
                Label("This build can't share data between the app and the keyboard (its App Group is missing). Feedback notes, the typing log and settings won't reach each other.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            } else if let s = model.keyboardStatus {
                LabeledContent("Keyboard last opened", value: s.seen.formatted(.relative(presentation: .named)))
                LabeledContent("Allow Full Access", value: s.fullAccess ? "On" : "Off")
                if !s.fullAccess {
                    Text("Turn on Allow Full Access so the keyboard can save feedback notes and the typing log for this app.")
                        .font(.footnote).foregroundStyle(.orange)
                }
                if s.logSaveFailed {
                    Label("The keyboard's last typing-log save failed.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            } else {
                Text("Not connected yet: switch to Key Palette in any app once.").foregroundStyle(.secondary)
            }
        }
    }

    /// Notes written with the keyboard's feedback button, newest first.
    private var feedbackSection: some View {
        Section(header: Text("Feedback notes"), footer: Text("Tap the speech-bubble button above the keys to write a note about anything that should change. Each note keeps the last keystrokes before it and the text around the cursor, so the exact moment can be found. Saving from other apps needs Allow Full Access.")) {
            if model.feedbackNotes.isEmpty {
                Text("No notes yet").foregroundStyle(.secondary)
            } else {
                ForEach(model.feedbackNotes.reversed()) { note in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.text)
                        Text(note.date.formatted(date: .abbreviated, time: .shortened)
                             + (note.before.map { $0.isEmpty ? "" : " · …" + String($0.suffix(30)) } ?? ""))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                if let feedbackURL {
                    ShareLink("Export notes", item: feedbackURL)
                }
                Button("Delete all notes", role: .destructive) { showDeleteFeedback = true }
                    .confirmationDialog("Delete all feedback notes?", isPresented: $showDeleteFeedback, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) {
                            model.deleteFeedback()
                            feedbackURL = nil
                        }
                    }
            }
        }
    }

    /// Opt-in: record every keystroke for a week, see what it says, export it.
    private var typingLogSection: some View {
        Section(header: Text("Typing log"), footer: Text("Records each key you tap: which key was under your finger, where on it you landed, the time between keys, and what autocorrect and adaptive keys did, so the keyboard can be tuned to your typing. It includes the letters you type, so it's off by default, stops by itself after 7 days, and is never recorded in web address, email or number fields (and iOS never uses Key Palette for passwords). It stays on this phone unless you export it. In other apps the keyboard can save it only with Allow Full Access on; in Try it, it always records.")) {
            Toggle("Record my typing for 7 days", isOn: Binding(get: { model.typingLogOn }, set: { model.typingLogOn = $0 }))
            if model.typingLogOn, let until = model.typingLogUntil {
                Text("Recording until \(until.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(.secondary)
            }
            if model.typingLogOn || model.typingLogCount > 0 {
                LabeledContent("Keystrokes saved", value: "\(model.typingLogCount)")
                if model.typingLogCount == 0 {
                    ShareLink("Export log", item: URL(fileURLWithPath: "/")).disabled(true)
                }
            }
            if model.typingLogCount > 0 {
                let s = model.typingLogSummary
                if let wpm = s.wordsPerMinute { LabeledContent("Speed within words", value: "\(Int(wpm.rounded())) wpm") }
                LabeledContent("Backspaces per letter", value: String(format: "%.0f%%", s.backspaceRate * 100))
                LabeledContent("Autocorrections (undone)", value: "\(s.autocorrections) (\(s.autocorrectionsUndone))")
                LabeledContent("Taps adaptive keys moved", value: "\(s.morphed)")
                let off = s.furthestOffCentre()
                if !off.isEmpty {
                    LabeledContent("Hit furthest off-centre", value: off.map { k in
                        "\(k.key.uppercased()) \(Self.direction(k.dx, k.dy))"
                    }.joined(separator: ", "))
                }
                if let exportURL {
                    ShareLink("Export log", item: exportURL)
                }
                Button("Delete log", role: .destructive) { showDeleteLog = true }
                    .confirmationDialog("Delete the typing log?", isPresented: $showDeleteLog, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) {
                            model.deleteTypingLog()
                            exportURL = nil
                        }
                    }
            }
        }
    }

    /// "→ ↓" for a key hit right of and below centre (offsets in key widths/heights).
    private static func direction(_ dx: Double, _ dy: Double) -> String {
        var s = ""
        if abs(dx) >= 0.08 { s += dx > 0 ? "→" : "←" }
        if abs(dy) >= 0.08 { s += dy > 0 ? "↓" : "↑" }
        return s.isEmpty ? "·" : s
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.headline).frame(width: 24, height: 24).background(Circle().fill(Color.accentColor.opacity(0.2)))
            Text(text)
        }
    }
}
