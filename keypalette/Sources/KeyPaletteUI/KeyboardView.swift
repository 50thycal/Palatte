#if canImport(UIKit)
import UIKit
import KeyPaletteCore

/// The Key Palette keyboard: a hotkey row (per profile), a suggestion bar with
/// the profile chip, and the typing layers with swipe-up alternates. Used by
/// the keyboard extension and by the app's playground.
public final class KeyboardView: UIInputView, UIInputViewAudioFeedback {
    public weak var host: KeyboardHost? {
        didSet { refresh() }
    }

    public let brain: Brain
    public private(set) var profiles: [Profile]
    public private(set) var activeProfileIndex: Int

    /// Called when the person switches profile with the chip.
    public var onProfileChanged: ((Profile) -> Void)?

    public var enableInputClicksWhenVisible: Bool { true }

    private enum Shift { case off, once, lock }

    private var currentLayer: LayerName = .letters
    /// The field being typed into (from the host): layout, return label, autocorrect.
    private var field = FieldTraits()
    private var shift: Shift = .off
    private var lastShiftTap = Date.distantPast

    private let bar = UIView()
    private let chip = UIButton(type: .system)
    /// Opens select mode (in the bar, beside the profile chip)
    private let selectButton = UIButton(type: .system)
    /// The Gestures layout (no space bar: strokes type space . , ? !), or the classic space
    /// bar. Kept in this process's own settings and switched by holding the profile chip,
    /// so it works even when the app's settings can't reach the keyboard.
    public var gestureSpace: Bool = UserDefaults.standard.object(forKey: "gestureSpace") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(gestureSpace, forKey: "gestureSpace")
            rebuild()
        }
    }
    private var punctuationStrokes = PunctuationStrokes()
    /// Letters without a space bar: only in plain text fields (web address and email
    /// fields keep their own bottom rows)
    private var usesGestureLayout: Bool { gestureSpace && currentLayer == .letters && field.kind == .text }
    /// Cycles the adaptive keys setting (Off, Gentle, Strong, Max) from the keyboard itself
    private let aimButton = UIButton(type: .system)
    /// The person changed adaptive keys on the keyboard: the host stores it.
    public var onKeyMorphChanged: ((KeyMorphSetting) -> Void)?
    /// Opens a feedback note (in the bar, beside select)
    private let feedbackButton = UIButton(type: .system)
    private var feedbackPanel: FeedbackPanelView?
    /// The note's own text, while it is being written; the app's host waits meanwhile
    private var feedbackHost: FeedbackTextHost?
    private weak var appHost: KeyboardHost?
    /// The last keystrokes, in memory only: saved with a feedback note, never otherwise
    private let recentKeys = TypingLog(cap: 60)
    /// Save a feedback note (the host writes it where the app can read it). Return false
    /// when it couldn't be saved. Without it there is no feedback button.
    public var onFeedback: ((FeedbackNote) -> Bool)? {
        didSet { feedbackButton.isHidden = onFeedback == nil; setNeedsLayout() }
    }
    /// A short confirmation over the bar ("Copied", "Deleted")
    private let toast = UILabel()
    private var suggestionButtons: [UIButton] = []
    /// The suggestions scroll sideways: more of them than fit
    private let suggestionStrip = UIScrollView()
    /// How many suggestions the bar asks for
    private static let suggestionLimit = 8
    private var suggestions: [Suggestion] = []
    private var hotkeyViews: [KeyView] = []
    private var rowViews: [[KeyView]] = []
    private var rowDefs: [[KeyDef]] = []

    /// Key morph (docs/KEY_MORPH.md): invisible, language-biased tap targets between
    /// letter keys. The keys never move; `hitTest` asks the model which letter a touch meant.
    private let morph: KeyMorphController
    private var letterViews: [Character: KeyView] = [:]
    private var letterOf: [ObjectIdentifier: Character] = [:]
    /// Where the finger landed on each letter key (from `hitTest`), for touch-aware autocorrect
    private var touchAt: [ObjectIdentifier: CGPoint] = [:]
    /// The key geometrically under the finger and its frame, for the typing log.
    private var hitUnder: [ObjectIdentifier: (char: Character, frame: CGRect, raw: CGPoint)] = [:]

    /// The opt-in typing log (`TypingLog`): every keystroke, where it landed, and what
    /// autocorrect did. Nil when off. Only recorded in language fields (never web addresses,
    /// email or numbers; iOS never shows a custom keyboard in a password field).
    public var typingLog: TypingLog?
    /// Called after each logged keystroke, so the host can save now and then.
    public var onTypingLogged: (() -> Void)?

    /// Learn from typing (the person's setting). Never in URL, email and number fields.
    public var learnsTyping = true {
        didSet { updateLearning() }
    }

    /// The emoji keyboard and the bar's word → emoji suggestions. Set by the host from
    /// `Data/emoji-en.tsv`; without it there's no emoji key.
    public var emojiIndex: EmojiIndex? {
        didSet {
            emojiIndex?.commonWords = Set(brain.engine.mostCommon(300))
            brain.session.emoji = emojiIndex
            rebuild()
        }
    }
    private var emojiPanel: EmojiPanelView?
    /// Select mode (the ⌶ button in the bar): the session and its panel over the letter rows.
    private var selectSession: SelectSession?
    private var selectPanel: SelectPanelView?
    /// Text copied or cut in select mode, kept in this process's own defaults.
    private var clips: ClipStore = {
        guard let d = UserDefaults.standard.data(forKey: "clips"),
              let c = try? JSONDecoder().decode(ClipStore.self, from: d) else { return ClipStore() }
        return c
    }()
    /// Recently used emoji, kept in this process's own defaults (no Full Access needed).
    private var emojiRecents: EmojiRecents = {
        guard let d = UserDefaults.standard.data(forKey: "emojiRecents"),
              let r = try? JSONDecoder().decode(EmojiRecents.self, from: d) else { return EmojiRecents() }
        return r
    }()

    /// The "Adaptive keys" setting.
    public var keyMorph: KeyMorphSetting {
        get { morph.setting }
        set { morph.setting = newValue }
    }

    // MARK: Sizing

    /// The height the keyboard wants, for the host to constrain itself to.
    public static func preferredHeight(compact: Bool, hasHotkeys: Bool) -> CGFloat {
        let m = metrics(compact: compact)
        let hot = hasHotkeys ? m.hotH + m.gap : 0
        return m.top + m.barH + m.gap + hot + 4 * m.rowH + 3 * m.gap + m.bottom
    }

    private struct Metrics {
        let top: CGFloat, barH: CGFloat, hotH: CGFloat, rowH: CGFloat, gap: CGFloat, bottom: CGFloat
    }

    private static func metrics(compact: Bool) -> Metrics {
        compact
            ? Metrics(top: 2, barH: 30, hotH: 28, rowH: 34, gap: 4, bottom: 3)
            : Metrics(top: 3, barH: 40, hotH: 36, rowH: 44, gap: 8, bottom: 4)
    }

    private var isCompact: Bool { traitCollection.verticalSizeClass == .compact }

    // MARK: Setup

    public init(brain: Brain, profiles: [Profile], activeProfileID: String?) {
        let list = profiles.isEmpty ? [Profile.plain] : profiles
        let index = list.firstIndex { $0.id == activeProfileID } ?? 0
        self.brain = brain
        self.profiles = list
        self.activeProfileIndex = index
        self.morph = KeyMorphController(engine: brain.engine)
        super.init(frame: .zero, inputViewStyle: .keyboard)
        allowsSelfSizing = true
        backgroundColor = Theme.background
        brain.activate(list[index])
        morph.warm() // activating a profile clears the letter cache

        addSubview(bar)
        chip.titleLabel?.font = .systemFont(ofSize: 18)
        chip.addTarget(self, action: #selector(cycleProfile), for: .touchUpInside)
        chip.accessibilityLabel = "Profile"
        // Hold the chip: switch between the Gestures layout and the space bar
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(toggleGestureSpace(_:)))
        hold.minimumPressDuration = 0.5
        chip.addGestureRecognizer(hold)
        bar.addSubview(chip)
        selectButton.setImage(UIImage(systemName: "text.cursor"), for: .normal)
        selectButton.tintColor = Theme.text
        selectButton.accessibilityLabel = "Select text"
        selectButton.addTarget(self, action: #selector(tapSelect), for: .touchUpInside)
        bar.addSubview(selectButton)
        feedbackButton.setImage(UIImage(systemName: "exclamationmark.bubble"), for: .normal)
        feedbackButton.tintColor = Theme.text
        feedbackButton.accessibilityLabel = "Feedback"
        feedbackButton.addTarget(self, action: #selector(tapFeedback), for: .touchUpInside)
        feedbackButton.isHidden = true
        bar.addSubview(feedbackButton)
        aimButton.setImage(UIImage(systemName: "scope"), for: .normal)
        aimButton.tintColor = Theme.text
        aimButton.accessibilityLabel = "Adaptive keys"
        aimButton.addTarget(self, action: #selector(tapAim), for: .touchUpInside)
        bar.addSubview(aimButton)
        toast.font = .systemFont(ofSize: 14, weight: .semibold)
        toast.textAlignment = .center
        toast.textColor = .white
        toast.backgroundColor = UIColor.systemBlue
        toast.layer.cornerRadius = 8
        toast.layer.masksToBounds = true
        toast.alpha = 0
        toast.adjustsFontSizeToFitWidth = true
        toast.minimumScaleFactor = 0.7
        bar.addSubview(toast)
        suggestionStrip.showsHorizontalScrollIndicator = false
        suggestionStrip.alwaysBounceHorizontal = false
        bar.insertSubview(suggestionStrip, at: 0)
        for i in 0..<Self.suggestionLimit {
            let b = UIButton(type: .system)
            b.titleLabel?.font = .systemFont(ofSize: 16)
            b.titleLabel?.lineBreakMode = .byTruncatingTail
            b.setTitleColor(Theme.text, for: .normal)
            b.tag = i
            b.addTarget(self, action: #selector(tapSuggestion(_:)), for: .touchUpInside)
            suggestionStrip.addSubview(b)
            suggestionButtons.append(b)
        }
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    public var activeProfile: Profile { profiles[activeProfileIndex] }

    public func setProfiles(_ list: [Profile], activeID: String?) {
        profiles = list.isEmpty ? [.plain] : list
        activeProfileIndex = profiles.firstIndex { $0.id == activeID } ?? 0
        brain.activate(profiles[activeProfileIndex])
        profileDidChange()
        rebuild()
        refresh()
    }

    public var hasHotkeys: Bool { !activeProfile.hotkeys.isEmpty }

    // MARK: Building the keys

    private func rebuild() {
        (hotkeyViews + rowViews.flatMap { $0 }).forEach { $0.removeFromSuperview() }
        hotkeyViews = []
        rowViews = []
        letterViews = [:]
        letterOf = [:]
        touchAt = [:]
        hitUnder = [:]
        morph.lettersLayer = currentLayer == .letters

        let accent = Theme.color(hex: activeProfile.colorHex, fallback: .systemBlue)
        chip.setTitle(activeProfile.icon, for: .normal)

        if currentLayer == .letters {
            for hk in activeProfile.hotkeys {
                let k = makeHotkey(hk, accent: accent)
                addSubview(k)
                hotkeyViews.append(k)
            }
        }

        if currentLayer == .emoji, let index = emojiIndex {
            showEmojiPanel(index)
            rowDefs = []
            setNeedsLayout()
            return
        }
        emojiPanel?.removeFromSuperview()
        emojiPanel = nil

        let gestures = usesGestureLayout
        var defs = gestures ? Layouts.gestureLetters() : Layouts.rows(currentLayer, field: field.kind)
        let globe = host?.showsGlobeKey ?? true
        if globe {
            // iOS asks every keyboard to offer a way to switch to the next one
            if gestures { defs[3].insert(KeyDef(action: .globe, label: "🌐"), at: 2) }
            else { defs[3].insert(KeyDef(action: .globe, label: "🌐"), at: currentLayer == .pad ? 0 : 1) }
        }
        if !gestures, emojiIndex != nil, field.isLanguage, currentLayer != .pad {
            // The emoji key sits after the layer key (and the globe), as on the system keyboard
            defs[3].insert(KeyDef(action: .emoji, label: "😀"), at: globe ? 2 : 1)
        }
        rowDefs = defs
        for row in defs {
            var views: [KeyView] = []
            for def in row {
                let k = makeKey(def)
                addSubview(k)
                views.append(k)
                if currentLayer == .letters, let ch = def.char, ch.count == 1, let c = ch.first, c.isLetter {
                    letterViews[c] = k
                    letterOf[ObjectIdentifier(k)] = c
                }
            }
            rowViews.append(views)
        }
        setNeedsLayout()
    }

    private func makeKey(_ def: KeyDef) -> KeyView {
        let k = KeyView()
        if let action = def.action {
            switch action {
            case .shift:
                k.configure(text: shiftGlyph, style: .action, accessibilityLabel: "Shift")
                k.onTap = { [weak self] in self?.tapShift() }
            case .backspace:
                k.configure(text: "⌫", style: .action, accessibilityLabel: "Delete")
                k.onPress = { [weak self] in self?.backspace() }
                k.onRepeat = { [weak self] in self?.backspace() }
                k.onWordDelete = { [weak self] in self?.deleteWord() }
            case .space:
                k.configure(text: "space", style: .letter, fontSize: 16)
                // The swipe-up strip is ! , . ? from left to right: the corners hint at it
                k.setCorners(left: "! ,", right: ". ?")
                k.onTap = { [weak self] in self?.space() }
                k.onTrackpad = { [weak self] steps in self?.host?.moveCursor(by: steps) }
                // Punctuation lives on the space bar: swipe up, then left (,) or right (.)
                k.onPunctuation = { [weak self] p in self?.typeCharacter(p) }
            case .enter:
                // The field's own label ("send", "search", "go"), in the accent colour
                // when it isn't plain "return", as the system keyboard does
                k.configure(text: field.returnLabel, style: field.returnProminent ? .hot : .action,
                            accent: .systemBlue, fontSize: 16)
                k.onTap = { [weak self] in self?.returnKey() }
            case .layer:
                k.configure(text: def.label ?? "", style: .action, fontSize: 16)
                k.onTap = { [weak self] in
                    guard let self, let l = def.layer else { return }
                    self.currentLayer = l
                    self.rebuild()
                }
            case .globe:
                k.configure(text: def.label ?? "🌐", style: .action, fontSize: 18, accessibilityLabel: "Next keyboard")
                k.onTap = { [weak self] in self?.host?.switchKeyboard() }
            case .emoji:
                k.configure(text: def.label ?? "😀", style: .action, fontSize: 20, accessibilityLabel: "Emoji")
                k.onTap = { [weak self] in
                    guard let self else { return }
                    self.currentLayer = .emoji
                    self.rebuild()
                }
            case .profile:
                break
            }
        } else if let ch = def.char {
            let letters = currentLayer == .letters
            let shown = letters && shift != .off && ch.count == 1 ? ch.uppercased() : ch
            // Digits on the pad are big; a word key (".com") is smaller
            let size: CGFloat = currentLayer == .pad ? 26 : (ch.count > 1 ? 17 : 22)
            k.configure(text: shown, alt: letters || currentLayer == .pad ? def.alt : nil, style: .letter, fontSize: size)
            // Decide the case at the moment of the tap, not when the keys were drawn:
            // the keys are only redrawn when shift changes, so a captured capital would
            // keep typing capitals after shift went off.
            k.onTap = { [weak self] in self?.typeKey(ch) }
            if usesGestureLayout, ch.count == 1, ch.first?.isLetter == true {
                k.onStroke = { [weak self] s in self?.stroke(s) }
            }
            if let alt = def.alt, letters || currentLayer == .pad { k.onAlt = { [weak self] in self?.typeCharacter(alt) } }
            if letters, ch.count == 1, ch.first?.isLetter == true {
                // Swipe down types the opposite case of a tap: a capital, or a lowercase
                // letter while shift is on. Read when the swipe happens, like the taps.
                k.downProvider = { [weak self] in
                    guard let self, self.currentLayer == .letters else { return nil }
                    return self.shift == .off ? ch.uppercased() : ch
                }
                k.onDown = { [weak self] in
                    guard let self else { return }
                    self.typeCharacter(self.shift == .off ? ch.uppercased() : ch)
                }
            }
            if letters, !Accents.variants(for: ch).isEmpty {
                // Case is read when the key is held, not when the keys were drawn
                k.accentsProvider = { [weak self] in
                    guard let self, self.currentLayer == .letters else { return [] }
                    return Accents.variants(for: ch, uppercase: self.shift != .off)
                }
                k.onAccent = { [weak self] a in self?.typeCharacter(a) }
            }
            if letters, let c = ch.first, ch.count == 1 {
                // Held but not lifted yet: a fast typist's next finger lands before this
                // one lifts, and its prior should already include this letter
                k.onPress = { [weak self] in self?.morph.letterDown(c) }
            }
        }
        let press = k.onPress
        k.onPress = {
            UIDevice.current.playInputClick()
            press?()
        }
        return k
    }

    private func makeHotkey(_ hk: Hotkey, accent: UIColor) -> KeyView {
        let k = KeyView()
        let style: KeyView.Style = hk.plain == true ? .plain : .hot
        k.configure(text: hk.label, alt: hk.alt?.label, style: style, accent: accent, fontSize: 15,
                    hasHold: hk.hold != nil, accessibilityLabel: hk.title ?? hk.label)
        k.onPress = { UIDevice.current.playInputClick() }
        k.onTap = { [weak self] in
            if let layer = hk.layer.flatMap(LayerName.init(rawValue:)) {
                self?.currentLayer = layer
                self?.rebuild()
            } else {
                self?.run(insert: hk.insert, action: hk.action)
            }
        }
        if let alt = hk.alt { k.onAlt = { [weak self] in self?.run(insert: alt.insert, action: alt.action) } }
        if let hold = hk.hold { k.onHold = { [weak self] in self?.run(insert: hold.insert, action: hold.action) } }
        return k
    }

    // MARK: Layout

    public override func layoutSubviews() {
        super.layoutSubviews()
        let m = Self.metrics(compact: isCompact)
        let left = max(3, safeAreaInsets.left)
        let right = max(3, safeAreaInsets.right)
        let width = bounds.width - left - right
        var y = m.top

        bar.frame = CGRect(x: left, y: y, width: width, height: m.barH)
        // On the Gestures letters the bar is all suggestions: the profile chip, select and
        // feedback live on the 123 layer's bar (and the emoji key on its bottom row)
        let tools = !barIsSuggestionsOnly
        chip.isHidden = !tools
        selectButton.isHidden = !tools
        feedbackButton.isHidden = !tools || onFeedback == nil
        chip.frame = CGRect(x: 0, y: 0, width: 40, height: m.barH)
        selectButton.frame = CGRect(x: 42, y: 0, width: 36, height: m.barH)
        feedbackButton.frame = CGRect(x: 78, y: 0, width: 34, height: m.barH)
        aimButton.isHidden = !tools
        let ax: CGFloat = feedbackButton.isHidden ? 80 : 112
        aimButton.frame = CGRect(x: ax, y: 0, width: 34, height: m.barH)
        let sx: CGFloat = !tools ? 0 : ax + 38
        suggestionStrip.frame = CGRect(x: sx, y: 0, width: width - sx, height: m.barH)
        layoutSuggestions()
        toast.frame = CGRect(x: 82, y: 4, width: width - 86, height: m.barH - 8)
        if let panel = feedbackPanel {
            panel.frame = CGRect(x: 0, y: 2, width: width, height: m.barH - 4)
            bar.bringSubviewToFront(panel)
            bar.bringSubviewToFront(toast)
        }
        y += m.barH + m.gap

        if !hotkeyViews.isEmpty {
            layoutRow(hotkeyViews, widths: hotkeyViews.map { _ in 1 }, y: y, height: m.hotH, left: left, width: width, gap: m.gap - 1)
            y += m.hotH + m.gap
        }
        if let panel = selectPanel {
            // Over the letter rows; the bottom row (space, return) stays usable
            panel.frame = CGRect(x: left, y: y, width: width, height: 3 * m.rowH + 2 * m.gap)
            bringSubviewToFront(panel)
        }
        if let panel = emojiPanel {
            // The emoji grid takes the key rows' place
            panel.frame = CGRect(x: left, y: y, width: width, height: 4 * m.rowH + 3 * m.gap)
        }
        // The Gestures layout: three letter rows and a short action row in the height of
        // four rows, so the letters are taller; delete is a tall key at the right edge
        let gestures = usesGestureLayout && rowViews.count == 4
        let actionScale = CGFloat(Layouts.gestureActionRowScale)
        let letterH = gestures ? 4 * m.rowH / (3 + actionScale) : m.rowH
        for (r, views) in rowViews.enumerated() {
            let rowH = gestures && r == 3 ? letterH * actionScale : letterH
            var inset: CGFloat = currentLayer == .letters && r == 1 ? width * 0.05 : 0
            // Z-M alone on its row: a little wider than the other letters, close to their
            // usual reach
            if gestures && r == 2 { inset = width * 0.08 }
            layoutRow(views, widths: rowDefs[r].map { $0.width }, y: y, height: rowH, left: left + inset, width: width - 2 * inset, gap: m.gap - 2)
            y += rowH + m.gap
        }
        morph.setKeys(letterViews.map { c, v in
            let f = v.frame
            return KeyTarget(char: c, rect: KTRect(x: Double(f.minX), y: Double(f.minY), w: Double(f.width), h: Double(f.height)))
        })
    }

    private func layoutRow(_ views: [KeyView], widths: [Double], y: CGFloat, height: CGFloat, left: CGFloat, width: CGFloat, gap: CGFloat) {
        guard !views.isEmpty else { return }
        let gaps = gap * CGFloat(views.count - 1)
        let total = widths.reduce(0, +)
        let unit = (width - gaps) / CGFloat(total)
        var x = left
        for (k, w) in zip(views, widths) {
            let kw = unit * CGFloat(w)
            k.frame = CGRect(x: x, y: y, width: kw, height: height)
            x += kw + gap
        }
    }

    // MARK: Select mode

    @objc private func tapSelect() {
        UIDevice.current.playInputClick()
        if feedbackHost != nil { return }
        if selectSession != nil { closeSelect() } else { openSelect() }
    }

    // MARK: Feedback

    @objc private func tapFeedback() {
        UIDevice.current.playInputClick()
        if feedbackHost != nil { closeFeedback() } else { openFeedback() }
    }

    /// Open a note: the keys type into it until Save or ✕. What was happening is taken
    /// now, before the note's own typing.
    private var feedbackContext: FeedbackNote?

    private func openFeedback() {
        if selectSession != nil { closeSelect() }
        let h = host
        feedbackContext = FeedbackNote(
            text: "",
            before: h.map { String($0.contextBefore.suffix(120)) },
            after: h.map { String($0.contextAfter.prefix(60)) },
            field: field.kind.rawValue,
            profile: activeProfile.name,
            recent: FeedbackNote.recent(from: recentKeys, last: 40),
            logTime: typingLog.map { Date().timeIntervalSince($0.file.started) })
        let fh = FeedbackTextHost()
        let panel = FeedbackPanelView()
        fh.onChange = { [weak panel] t in panel?.show(t) }
        panel.onCancel = { [weak self] in self?.closeFeedback() }
        panel.onSave = { [weak self] in self?.saveFeedback() }
        bar.addSubview(panel)
        feedbackPanel = panel
        feedbackHost = fh
        appHost = host
        brain.session.reset()
        if currentLayer != .letters { currentLayer = .letters; rebuild() }
        host = fh
        setNeedsLayout()
    }

    private func saveFeedback() {
        guard let fh = feedbackHost, var note = feedbackContext else { return }
        let text = fh.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        note.text = text
        note.date = Date()
        note.appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        let saved = onFeedback?(note) ?? false
        typingLog?.record(KeystrokeEvent(kind: .feedback, typed: text))
        closeFeedback()
        showToast(saved ? "Feedback saved" : "Kept on the keyboard: the app can't see it yet")
    }

    private func closeFeedback() {
        feedbackPanel?.removeFromSuperview()
        feedbackPanel = nil
        feedbackHost = nil
        feedbackContext = nil
        brain.session.reset()
        host = appHost
        appHost = nil
        setNeedsLayout()
    }

    /// A short confirmation over the bar.
    /// A short message over the bar, for the host (a save that failed).
    public func showNotice(_ text: String) { showToast(text) }

    private func showToast(_ text: String) {
        toast.text = "  \(text)  "
        bar.bringSubviewToFront(toast)
        toast.layer.removeAllAnimations()
        toast.alpha = 1
        UIView.animate(withDuration: 0.3, delay: 1.8, options: [.allowUserInteraction]) {
            self.toast.alpha = 0
        }
    }

    private func openSelect() {
        guard let host, field.isLanguage || !(host.selectedText ?? "").isEmpty else { return }
        let session = SelectSession(before: host.contextBefore, after: host.contextAfter, systemSelection: host.selectedText)
        selectSession = session
        let panel = selectPanel ?? SelectPanelView()
        if selectPanel == nil {
            panel.onScope = { [weak self] scope in
                self?.selectSession?.setScope(scope)
                self?.redrawSelect()
            }
            panel.onToggleEdge = { [weak self] in
                self?.selectSession?.toggleEdge()
                self?.redrawSelect()
            }
            panel.onAdjust = { [weak self] words in
                self?.selectSession?.drag(words: words)
                self?.redrawSelect()
            }
            panel.onSlide = { [weak self] steps in self?.dragSelection(steps) }
            panel.onAction = { [weak self] action in self?.performSelect(action) }
            panel.onSystemPaste = { [weak self] in
                guard let self, let text = self.host?.clipboardText, !text.isEmpty else { return }
                self.performSelect(.paste(text))
            }
            panel.onDone = { [weak self] in self?.closeSelect() }
            addSubview(panel)
            selectPanel = panel
        }
        UIDevice.current.playInputClick()
        redrawSelect()
        setNeedsLayout()
    }

    private func dragSelection(_ steps: Int) {
        guard let s = selectSession else { return }
        // Sliding away from the moving edge grows the selection: left for the start, right for the end
        s.drag(words: s.edge == .start ? -steps : steps)
        redrawSelect()
    }

    private func redrawSelect() {
        guard let s = selectSession, let panel = selectPanel else { return }
        panel.show(s, clips: clips.clips, canPasteSystem: host?.hasFullAccess ?? false)
    }

    private func performSelect(_ action: SelectSession.Action) {
        guard let host, let s = selectSession else { return }
        let result = s.perform(action, fixer: brain.fixer)
        for e in result.edits { host.perform(e) }
        if let copied = result.copied {
            clips.add(copied)
            if let d = try? JSONEncoder().encode(clips) { UserDefaults.standard.set(d, forKey: "clips") }
            if host.hasFullAccess { host.copyToClipboard(copied) }
        }
        // Say what happened: copying in particular shows nothing in the app
        let fullAccess = host.hasFullAccess
        switch action {
        case .copy: showToast(fullAccess ? "Copied" : "Copied to Clips: tap ⌶ then Clips to paste")
        case .cut: showToast(fullAccess ? "Cut" : "Cut to Clips: tap ⌶ then Clips to paste")
        case .delete: showToast("Deleted")
        case .fix: showToast(result.edits.isEmpty ? "Nothing to fix" : "Fixed")
        case .paste: showToast("Pasted")
        case .changeCase: break
        }
        if !result.edits.isEmpty {
            brain.session.noteExternalInsert()
            afterEdit()
        }
        if result.staysOpen { redrawSelect() } else { closeSelect() }
    }

    private func closeSelect() {
        selectSession = nil
        selectPanel?.removeFromSuperview()
        selectPanel = nil
        setNeedsLayout()
    }

    // MARK: Emoji

    private func showEmojiPanel(_ index: EmojiIndex) {
        let panel = emojiPanel ?? EmojiPanelView()
        if emojiPanel == nil {
            panel.onEmoji = { [weak self] e in self?.typeEmoji(e) }
            panel.onBackspace = { [weak self] in self?.backspace() }
            panel.onLetters = { [weak self] in
                guard let self else { return }
                self.currentLayer = .letters
                self.rebuild()
            }
            addSubview(panel)
            emojiPanel = panel
        }
        panel.show(index: index, recents: emojiRecents.list)
    }

    private func typeEmoji(_ e: String) {
        guard let host else { return }
        host.perform(Edit(insert: e))
        brain.session.noteExternalInsert()
        emojiRecents.use(e)
        log(KeystrokeEvent(kind: .emoji, typed: e))
        if let d = try? JSONEncoder().encode(emojiRecents) { UserDefaults.standard.set(d, forKey: "emojiRecents") }
        afterEdit()
    }

    // MARK: Touch targets

    /// No dead space: a touch anywhere in the key area belongs to the nearest key, so
    /// the gaps between keys (and the edges) still type instead of dropping the tap.
    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // Select mode's panel covers the letter rows: its touches are its own, not the keys' below
        if let panel = selectPanel, panel.frame.contains(point) {
            return panel.hitTest(convert(point, to: panel), with: event) ?? panel
        }
        let keys = hotkeyViews + rowViews.flatMap { $0 }
        guard bounds.contains(point), !isHidden, isUserInteractionEnabled,
              let top = keys.map({ $0.frame.minY }).min(), point.y >= top - 3 else {
            return super.hitTest(point, with: event)
        }
        var best: KeyView?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for k in keys {
            let f = k.frame
            let dx = max(f.minX - point.x, 0, point.x - f.maxX)
            let dy = max(f.minY - point.y, 0, point.y - f.maxY)
            let d = dx * dx + dy * dy
            if d < bestDistance { bestDistance = d; best = k }
        }
        // Between two letter keys, the next-letter prior can move the boundary a little
        // (never the middle of a key, never into or out of an action key)
        if let raw = best, letterOf[ObjectIdentifier(raw)] != nil {
            // Aim: fingers land a little below where the eye aims, so a touch on the letters
            // counts as a little higher (only among letters, never onto an action key)
            let original = point
            let point = CGPoint(x: point.x, y: point.y - CGFloat(keyMorph.aimShift) * raw.frame.height)
            var b = raw
            var near = CGFloat.greatestFiniteMagnitude
            for v in letterViews.values {
                let f = v.frame
                let dx = max(f.minX - point.x, 0, point.x - f.maxX)
                let dy = max(f.minY - point.y, 0, point.y - f.maxY)
                if dx * dx + dy * dy < near { near = dx * dx + dy * dy; b = v }
            }
            var chosen = b
            if let r = morph.resolve(x: Double(point.x), y: Double(point.y)), let v = letterViews[r.char] { chosen = v }
            // Where the finger landed, so autocorrect can weigh a slip by its distance
            touchAt[ObjectIdentifier(chosen)] = point
            if let c = letterOf[ObjectIdentifier(raw)] { hitUnder[ObjectIdentifier(chosen)] = (c, raw.frame, original) }
            return chosen
        }
        return best ?? super.hitTest(point, with: event)
    }

    // MARK: Typing

    private var before: String { host?.contextBefore ?? "" }

    /// A letter key: capital only while shift is on (and only on the letters layer).
    private func typeKey(_ ch: String) {
        let isLetter = ch.count == 1 && ch.first!.isLetter
        var event = KeystrokeEvent(kind: isLetter ? .letter : .punctuation, typed: isLetter ? ch.lowercased() : ch,
                                   landscape: bounds.width > bounds.height * 2.2)
        if currentLayer == .letters, ch.count == 1, let c = ch.lowercased().first, let v = letterViews[c] {
            let id = ObjectIdentifier(v)
            if let p = touchAt.removeValue(forKey: id) {
                brain.session.noteTouch(x: Double(p.x), y: Double(p.y), keys: morph.keys)
                let under = hitUnder.removeValue(forKey: id) ?? (c, v.frame, p)
                let f = under.frame
                // The log keeps where the finger really landed (before the aim shift), on
                // the key geometrically under it
                event.key = String(under.char)
                event.dx = round3(Double((under.raw.x - f.midX) / max(f.width, 1)))
                event.dy = round3(Double((under.raw.y - f.midY) / max(f.height, 1)))
                event.keyW = round3(Double(f.width))
                event.keyH = round3(Double(f.height))
            }
        }
        let capital = currentLayer == .letters && shift != .off && ch.count == 1
        typeCharacter(capital ? ch.uppercased() : ch, event: event)
    }

    private func round3(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }

    /// Record a keystroke (when the log is on and the field is language), and the
    /// autocorrection it set off, if any.
    private func log(_ event: KeystrokeEvent, correctionBefore: (original: String, corrected: String)? = nil) {
        // Not the note's own typing, and never in web address, email or number fields
        guard feedbackHost == nil, field.isLanguage else { return }
        var events = [event]
        if let c = brain.session.lastCorrection, correctionBefore.map({ $0 != c }) ?? true, event.kind != .backspace {
            events.append(KeystrokeEvent(kind: .autocorrect, from: c.original, to: c.corrected))
        }
        // The last few keystrokes are kept in memory for a feedback note
        events.forEach { recentKeys.record($0) }
        guard let typingLog else { return }
        events.forEach { typingLog.record($0) }
        onTypingLogged?()
    }

    private func typeCharacter(_ ch: String, event: KeystrokeEvent? = nil) {
        guard let host else { return }
        let had = brain.session.lastCorrection
        host.perform(brain.session.character(ch, before: host.contextBefore))
        log(event ?? KeystrokeEvent(kind: ch.count == 1 && ch.first!.isLetter ? .letter : .punctuation, typed: ch),
            correctionBefore: had)
        if shift == .once {
            shift = .off
            // the keys show capitals while shift is on: show lowercase again
            relabelShift()
        }
        afterEdit(.letter)
    }

    private func space() {
        guard let host else { return }
        if selectSession != nil { closeSelect(); return }
        let had = brain.session.lastCorrection
        host.perform(brain.session.space(before: host.contextBefore))
        log(KeystrokeEvent(kind: .space), correctionBefore: had)
        if currentLayer != .letters {
            currentLayer = .letters
            rebuild()
        }
        afterEdit()
    }

    private func returnKey() {
        guard let host else { return }
        if feedbackHost != nil { saveFeedback(); return }
        let had = brain.session.lastCorrection
        host.perform(brain.session.returnKey(before: host.contextBefore))
        log(KeystrokeEvent(kind: .returnKey), correctionBefore: had)
        afterEdit()
    }

    /// With text selected, delete takes the selection away: the system deletes it for one
    /// `deleteBackward`. The engine can't be asked: with everything selected there is no
    /// text before the caret, so it would think there is nothing to delete.
    private func deleteSelection() -> Bool {
        guard let host, host.hasSelection else { return false }
        host.perform(Edit(delete: 1))
        brain.session.noteExternalInsert()
        afterEdit()
        return true
    }

    private func backspace() {
        guard let host else { return }
        if deleteSelection() { return }
        let had = brain.session.lastCorrection
        let edit = brain.session.backspace(before: host.contextBefore)
        host.perform(edit)
        if let w = edit.learned { host.didLearn(w) }
        if let had, edit.insert == had.original, edit.delete > 1 {
            log(KeystrokeEvent(kind: .undoAutocorrect, from: had.original, to: had.corrected))
        } else {
            log(KeystrokeEvent(kind: .backspace))
        }
        afterEdit(.backspace)
    }

    /// Delete the last word (swipe left on delete, or holding it a while).
    private func deleteWord() {
        guard let host else { return }
        if deleteSelection() { return }
        let n = WordDelete.count(before: host.contextBefore)
        guard n > 0 else { return }
        host.perform(Edit(delete: n))
        brain.session.noteExternalInsert()
        log(KeystrokeEvent(kind: .wordDelete))
        afterEdit(.backspace)
    }

    private func run(insert: String?, action: String?) {
        guard let host else { return }
        if let action {
            host.perform(brain.run(action: action, before: host.contextBefore))
        } else if let insert {
            let x = Template.expand(insert)
            host.perform(Edit(insert: x.text, cursorBack: x.cursorBack))
        }
        brain.session.noteExternalInsert()
        afterEdit()
    }

    private func tapShift() {
        let now = Date()
        if now.timeIntervalSince(lastShiftTap) < 0.32 {
            shift = .lock
        } else {
            shift = shift == .off ? .once : .off
        }
        lastShiftTap = now
        relabelShift()
    }

    private var shiftGlyph: String { shift == .lock ? "⇪" : (shift == .once ? "⬆︎" : "⇧") }

    /// Shift changed: show capitals or lowercase on the keys that are already there. Rebuilding
    /// the keys instead would remove one a second finger is still holding: its lift would
    /// never arrive (a lost letter) and its pop-up would stay on screen.
    private func relabelShift() {
        guard currentLayer == .letters else { return }
        for (r, row) in rowDefs.enumerated() where r < rowViews.count {
            for (i, def) in row.enumerated() where i < rowViews[r].count {
                if def.action == .shift {
                    rowViews[r][i].setText(shiftGlyph)
                } else if let ch = def.char {
                    rowViews[r][i].setText(shift != .off ? ch.uppercased() : ch)
                }
            }
        }
    }

    private enum EditKind { case letter, backspace, other }

    private func afterEdit(_ kind: EditKind = .other) {
        updateAutoShift()
        refreshSuggestions()
        switch kind {
        case .letter: morph.letterTyped(before: before)
        case .backspace: morph.didBackspace(before: before)
        case .other: morph.textChanged(before: before)
        }
    }

    /// A new profile has new words and phrases: a new prior.
    private func profileDidChange() {
        morph.warm()
        morph.textChanged(before: before)
    }

    private func updateAutoShift() {
        guard shift != .lock else { return }
        let want: Shift = brain.session.shouldCapitalize(before: before) ? .once : .off
        if want != shift {
            shift = want
            relabelShift()
        } else if currentLayer == .letters && shift == .off {
            // labels are already lowercase
        }
    }

    // MARK: Suggestions and profile

    /// The text field changed under us (a selection moved, another app typed): re-read it.
    public func refresh() {
        let f = host?.fieldTraits ?? FieldTraits()
        if f != field { applyField(f) }
        updateAutoShift()
        refreshSuggestions()
        morph.textIsLanguage = host?.textIsLanguage ?? true
        morph.refresh(before: before)
        updateLearning()
    }

    /// A new kind of field: its layout (letters, numbers first, or the pad), its return
    /// key label, and autocorrect and capitals only where the text is ordinary language.
    private func applyField(_ f: FieldTraits) {
        field = f
        brain.session.autocorrect = f.autocorrect
        brain.session.autoCapitalize = f.autocapitalize
        currentLayer = f.usesPad ? .pad : (f.startsOnNumbers ? .numbers : .letters)
        if shift != .lock { shift = .off }
        rebuild()
    }

    private func updateLearning() {
        // A feedback note isn't the person's writing: nothing is learned from it
        brain.session.learning = learnsTyping && feedbackHost == nil && (host?.textIsLanguage ?? true)
    }

    private func refreshSuggestions() {
        // Word suggestions only where the text is language: not in web addresses, email or numbers
        suggestions = field.isLanguage ? brain.session.suggestions(before: before, limit: Self.suggestionLimit) : []
        for (i, b) in suggestionButtons.enumerated() {
            if i < suggestions.count {
                let s = suggestions[i]
                b.setTitle(s.label, for: .normal)
                b.titleLabel?.font = s.primary ? .systemFont(ofSize: 16, weight: .semibold) : .systemFont(ofSize: 16)
                b.isHidden = false
            } else {
                b.setTitle("", for: .normal)
                b.isHidden = true
            }
        }
        layoutSuggestions()
        suggestionStrip.setContentOffset(.zero, animated: false)
    }

    /// Each suggestion as wide as its word (at least a third of the strip, so three fill
    /// it as before); more than fit scroll sideways.
    private func layoutSuggestions() {
        let w = suggestionStrip.bounds.width, h = suggestionStrip.bounds.height
        guard w > 0 else { return }
        let minW = floor(w / 3)
        var x: CGFloat = 0
        for b in suggestionButtons where !b.isHidden {
            let text = (b.title(for: .normal) ?? "") as NSString
            let font = b.titleLabel?.font ?? .systemFont(ofSize: 16)
            let tw = ceil(text.size(withAttributes: [.font: font]).width) + 24
            let bw = min(max(minW, tw), w * 0.8)
            b.frame = CGRect(x: x, y: 0, width: bw, height: h)
            x += bw
        }
        suggestionStrip.contentSize = CGSize(width: max(x, w), height: h)
    }

    /// The Gestures letters: the bar holds only suggestions.
    private var barIsSuggestionsOnly: Bool { usesGestureLayout }

    @objc private func tapSuggestion(_ sender: UIButton) {
        guard let host, sender.tag < suggestions.count else { return }
        UIDevice.current.playInputClick()
        let s = suggestions[sender.tag]
        let word = TextHelpers.trailingToken(host.contextBefore)
        let edit = brain.session.accept(s, before: host.contextBefore, after: host.contextAfter)
        host.perform(edit)
        log(KeystrokeEvent(kind: s.kind == .emoji ? .emoji : .suggestion, typed: s.value, from: word.isEmpty ? nil : word),
            correctionBefore: brain.session.lastCorrection)
        if let w = edit.learned { host.didLearn(w) }
        afterEdit()
    }

    // MARK: Gestures layout

    /// A long stroke across the letters: down space (down twice quickly: return), right
    /// period, up "?" (up twice quickly: "!"). Left: a short swipe deletes a letter, a
    /// long one the word.
    private func stroke(_ s: Stroke) {
        guard let host else { return }
        UIDevice.current.playInputClick()
        switch s {
        case .down:
            switch punctuationStrokes.down(at: Date(), before: host.contextBefore) {
            case .space:
                space()
            case .returnReplacingSpace:
                // The second of two quick downs: the space becomes what return does
                host.perform(Edit(delete: 1))
                brain.session.noteExternalInsert()
                returnKey()
            }
        case .right:
            typeCharacter(".")
        case .left:
            backspace()
        case .wordLeft:
            deleteWord()
        case .up:
            switch punctuationStrokes.up(at: Date(), before: host.contextBefore) {
            case .type(let q):
                typeCharacter(q)
            case .replace(let delete, let insert):
                host.perform(Edit(delete: delete, insert: insert))
                brain.session.noteExternalInsert()
                afterEdit()
            }
        }
    }

    @objc private func tapAim() {
        UIDevice.current.playInputClick()
        keyMorph = keyMorph.next
        onKeyMorphChanged?(keyMorph)
        showToast("Adaptive keys: \(keyMorph.title)")
    }

    @objc private func toggleGestureSpace(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began else { return }
        UIDevice.current.playInputClick()
        gestureSpace.toggle()
        showToast(gestureSpace ? "Gestures: swipe down for space" : "Space bar")
    }

    @objc private func cycleProfile() {
        guard profiles.count > 1 else { return }
        activeProfileIndex = (activeProfileIndex + 1) % profiles.count
        brain.activate(profiles[activeProfileIndex])
        profileDidChange()
        rebuild()
        refresh()
        onProfileChanged?(profiles[activeProfileIndex])
    }
}
#endif
