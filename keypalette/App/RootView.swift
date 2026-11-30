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
    @State private var showForget = false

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
                Section(header: Text("Typing"), footer: Text("Adaptive keys: when a letter is very likely next (u after q), a tap near its edge types it. The keys don't move, and the middle of every key always types that key. Strong reaches a little further. Off in web address, email and number fields.")) {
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
                Section("Good to know") {
                    Text("Key Palette works fully without “Allow Full Access”. Turning it on only lets select mode (the ⌶ button above the keys) copy to and paste from the iPhone clipboard; otherwise copies go to Key Palette's own clip tray. Either way, nothing you type leaves your phone.")
                    Text("It doesn't appear in password fields: iOS always uses its own keyboard there.")
                    Text("For voice dictation, tap 🌐 to switch to Apple's keyboard and use its microphone.")
                }
            }
            .navigationTitle("Key Palette")
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.headline).frame(width: 24, height: 24).background(Circle().fill(Color.accentColor.opacity(0.2)))
            Text(text)
        }
    }
}
