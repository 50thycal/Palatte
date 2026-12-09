import UIKit
import KeyPaletteCore
import KeyPaletteUI

/// The Key Palette keyboard extension: hosts the shared keyboard view and talks
/// to the text field through the system's `textDocumentProxy`.
final class KeyboardViewController: UIInputViewController, KeyboardHost {
    private var keyboard: KeyboardView?
    private var heightConstraint: NSLayoutConstraint?
    private let store = ProfileStore.shared()
    /// What this person types, learned on the phone, in the keyboard's own container
    private let historyStore = TypingHistoryStore.local()
    /// The opt-in typing log, in the App Group so the app can show and export it
    private let logStore = TypingLogStore.shared()

    // MARK: KeyboardHost

    var contextBefore: String { textDocumentProxy.documentContextBeforeInput ?? "" }
    var contextAfter: String { textDocumentProxy.documentContextAfterInput ?? "" }
    var showsGlobeKey: Bool { needsInputModeSwitchKey }
    var hasSelection: Bool { textDocumentProxy.selectedText?.isEmpty == false }

    func perform(_ edit: Edit) {
        for _ in 0..<edit.delete { textDocumentProxy.deleteBackward() }
        if !edit.insert.isEmpty { textDocumentProxy.insertText(edit.insert) }
        if edit.cursorBack > 0 { textDocumentProxy.adjustTextPosition(byCharacterOffset: -edit.cursorBack) }
        if edit.cursorForward > 0 { textDocumentProxy.adjustTextPosition(byCharacterOffset: edit.cursorForward) }
        if let h = keyboard?.brain.engine.history, h.unsaved >= 50 { saveHistory() }
    }

    func moveCursor(by offset: Int) {
        textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
    }

    /// The field's input traits: its layout, the return key's label, and whether it
    /// wants capitals. (Compare with the enum case explicitly: `.none` alone would mean nil.)
    var fieldTraits: FieldTraits {
        let p = textDocumentProxy
        return FieldTraits(keyboardType: p.keyboardType?.rawValue ?? 0,
                           returnKeyType: p.returnKeyType?.rawValue ?? 0,
                           noAutocapitalization: p.autocapitalizationType == UITextAutocapitalizationType.none)
    }

    var selectedText: String? { textDocumentProxy.selectedText }

    // `hasFullAccess` is UIInputViewController's own: Full Access is optional, and only
    // lets select mode use the system clipboard.

    func copyToClipboard(_ text: String) {
        guard hasFullAccess else { return }
        UIPasteboard.general.string = text
    }

    /// Read only when the person taps Paste (iOS may show its paste notice then).
    var clipboardText: String? { hasFullAccess ? UIPasteboard.general.string : nil }

    /// Key morph and learning step aside where the text isn't language: web addresses,
    /// email addresses and numbers must be typed exactly.
    var textIsLanguage: Bool { fieldTraits.isLanguage }

    func switchKeyboard() {
        advanceToNextInputMode()
    }

    func didLearn(_ word: String) {
        store.addLearned(word)
        keyboard?.brain.engine.learned.insert(word.lowercased())
    }

    // MARK: Life cycle

    override func viewDidLoad() {
        super.viewDidLoad()
        let profiles = loadProfiles()
        let brain = Brain(words: Self.loadWords(), lexicon: Self.loadLexicon(), profile: profiles.first ?? .plain)
        // Builds without the App Group kept learned words in the keyboard's own settings
        if ProfileStore.sharedContainer != nil { store.takeLearnedWords(from: .standard) }
        brain.engine.learned = Set(store.learnedWords())
        brain.engine.history = historyStore.load()

        let kb = KeyboardView(brain: brain, profiles: profiles, activeProfileID: store.activeProfileID)
        kb.keyMorph = store.keyMorph
        // Changed with the keyboard's own button (on the 123 layer's bar)
        kb.onKeyMorphChanged = { [weak self] s in self?.store.keyMorph = s }
        kb.emojiIndex = Bundle.main.url(forResource: "emoji-en", withExtension: "tsv", subdirectory: "Data").flatMap(EmojiIndex.load)
        kb.host = self
        // The feedback button's notes, where the app can list and export them
        // Without the App Group (or its write access) a note is kept here, and moved to the
        // shared store the next time the keyboard opens and can write there.
        kb.onFeedback = { note in
            if let shared = FeedbackStore.shared(), shared.add(note) { return true }
            FeedbackStore.local().add(note)
            return false
        }
        kb.onProfileChanged = { [weak self] p in
            self?.store.activeProfileID = p.id
            self?.updateHeight()
        }
        kb.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(kb)
        NSLayoutConstraint.activate([
            kb.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            kb.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            kb.topAnchor.constraint(equalTo: view.topAnchor),
            kb.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        keyboard = kb
        updateHeight()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // The settings may have changed in the app since the keyboard last showed
        keyboard?.keyMorph = store.keyMorph
        keyboard?.learnsTyping = store.learnTyping
        updateTypingLog()
        reportStatus()
        moveStrandedNotes()
        if let h = keyboard?.brain.engine.history, let resetAt = store.typingHistoryResetAt, resetAt > h.data.created {
            h.reset()
            historyStore.delete()
        }
        keyboard?.refresh()
        loadTextReplacements()
    }

    /// The person's Text Replacement list (their own "omw" style shortcuts) and their
    /// contacts' names, from iOS. No Full Access is needed for it.
    private func loadTextReplacements() {
        requestSupplementaryLexicon { [weak self] lexicon in
            let pairs = lexicon.entries.map { (userInput: $0.userInput, documentText: $0.documentText) }
            DispatchQueue.main.async {
                self?.keyboard?.brain.setSystemLexicon(pairs)
                self?.keyboard?.refresh()
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        saveHistory()
        saveTypingLog()
    }

    /// Start or stop the typing log to match the app's setting (it stops by itself after
    /// 7 days). A log deleted in the app starts again empty.
    private func updateTypingLog() {
        guard let keyboard else { return }
        guard store.typingLogIsOn() else {
            if keyboard.typingLog != nil { saveTypingLog() }
            keyboard.typingLog = nil
            return
        }
        if keyboard.typingLog == nil || !FileManager.default.fileExists(atPath: logStore.url.path) {
            keyboard.typingLog = logStore.load()
        }
        keyboard.onTypingLogged = { [weak self] in
            if let log = self?.keyboard?.typingLog, log.unsaved >= 100 { self?.saveTypingLog() }
        }
    }

    private var logSaveFailed = false

    private func saveTypingLog() {
        guard let log = keyboard?.typingLog, log.unsaved > 0 else { return }
        let json = log.json()
        log.markSaved()
        let store = logStore
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let ok = store.save(json)
            DispatchQueue.main.async {
                guard let self, ok == self.logSaveFailed else { return }
                // Say so once when saving starts failing (and again if it recovers and fails)
                self.logSaveFailed = !ok
                if !ok { self.keyboard?.showNotice("Typing log can't save: see the Key Palette app") }
                self.reportStatus()
            }
        }
    }

    /// Tell the app the keyboard is connected, and how it's doing (Setup shows it).
    private func reportStatus() {
        store.keyboardStatus = ProfileStore.KeyboardStatus(fullAccess: hasFullAccess, logSaveFailed: logSaveFailed)
    }

    /// Notes saved while the keyboard couldn't write to the shared store go there now.
    private func moveStrandedNotes() {
        guard let shared = FeedbackStore.shared() else { return }
        DispatchQueue.global(qos: .utility).async {
            let moved = FeedbackStore.local().moveAll(to: shared)
            if moved > 0 {
                DispatchQueue.main.async { [weak self] in
                    self?.keyboard?.showNotice(moved == 1 ? "1 feedback note sent to the app" : "\(moved) feedback notes sent to the app")
                }
            }
        }
    }

    /// Snapshot on the main thread, write in the background.
    private func saveHistory() {
        guard let h = keyboard?.brain.engine.history, h.unsaved > 0 else { return }
        let json = h.json()
        h.markSaved()
        let store = historyStore
        DispatchQueue.global(qos: .utility).async { store.save(json) }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateHeight()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        keyboard?.refresh()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        keyboard?.refresh()
    }

    private func updateHeight() {
        guard let keyboard else { return }
        let h = KeyboardView.preferredHeight(compact: traitCollection.verticalSizeClass == .compact, hasHotkeys: keyboard.hasHotkeys)
        if let c = heightConstraint {
            c.constant = h
        } else {
            let c = view.heightAnchor.constraint(equalToConstant: h)
            c.priority = UILayoutPriority(rawValue: 999)
            c.isActive = true
            heightConstraint = c
        }
    }

    // MARK: Data

    private func loadProfiles() -> [Profile] {
        var list = store.profiles()
        if list.isEmpty, let dir = Bundle.main.url(forResource: "profiles", withExtension: nil, subdirectory: "Data") {
            // No shared container yet (an unsigned build, or the app hasn't run): use what's bundled
            list = ProfileStore.profiles(in: dir)
        }
        return [.plain] + list
    }

    /// Every valid English word, so autocorrect leaves real words alone (about 1.5 MB).
    private static func loadLexicon() -> Lexicon? {
        Bundle.main.url(forResource: "lexicon-en", withExtension: "txt", subdirectory: "Data").flatMap(Lexicon.load)
    }

    private static func loadWords() -> [String] {
        guard let url = Bundle.main.url(forResource: "words-en", withExtension: "txt", subdirectory: "Data"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map(String.init)
    }
}
