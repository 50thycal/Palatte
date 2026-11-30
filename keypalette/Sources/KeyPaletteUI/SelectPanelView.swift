#if canImport(UIKit)
import UIKit
import KeyPaletteCore

/// Select mode's panel (docs/SELECT_MODE.md): it sits over the letter rows while the
/// space row stays. A preview of what is selected, the scopes (Word, Sentence, Paragraph,
/// All) with the edge a drag moves, and the actions. Its clip tray lists the keyboard's
/// own clipboard. All state lives in `SelectSession` and `ClipStore`; this only draws.
final class SelectPanelView: UIView {
    var onScope: ((SelectScope) -> Void)?
    var onToggleEdge: (() -> Void)?
    var onAction: ((SelectSession.Action) -> Void)?
    var onDone: (() -> Void)?
    /// Paste from the system clipboard (only offered with Full Access).
    var onSystemPaste: (() -> Void)?

    private let preview = UILabel()
    private let hint = UILabel()
    private let scopes = UIStackView()
    private let actions = UIStackView()
    private let tray = UIScrollView()
    private let trayStack = UIStackView()
    private var scopeButtons: [SelectScope: UIButton] = [:]
    private let edgeButton = UIButton(type: .system)
    private var showingTray = false
    private var clips: [String] = []
    private var canPasteSystem = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.background

        preview.numberOfLines = 3
        preview.font = .systemFont(ofSize: 15)
        preview.textColor = Theme.text
        preview.lineBreakMode = .byTruncatingMiddle
        addSubview(preview)
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = Theme.muted
        hint.text = "Hold space and slide to grow or shrink"
        addSubview(hint)

        for s in [scopes, actions] {
            s.axis = .horizontal
            s.distribution = .fillEqually
            s.spacing = 4
            addSubview(s)
        }
        for scope in SelectScope.allCases {
            let b = pill(scope.title)
            b.addAction(UIAction { [weak self] _ in self?.onScope?(scope) }, for: .touchUpInside)
            scopes.addArrangedSubview(b)
            scopeButtons[scope] = b
        }
        style(edgeButton, title: "◀ start")
        edgeButton.addAction(UIAction { [weak self] _ in self?.onToggleEdge?() }, for: .touchUpInside)
        scopes.addArrangedSubview(edgeButton)

        tray.showsHorizontalScrollIndicator = false
        tray.isHidden = true
        trayStack.axis = .horizontal
        trayStack.spacing = 6
        tray.addSubview(trayStack)
        addSubview(tray)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func pill(_ title: String) -> UIButton {
        let b = UIButton(type: .system)
        style(b, title: title)
        return b
    }

    private func style(_ b: UIButton, title: String, accent: Bool = false) {
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        b.titleLabel?.adjustsFontSizeToFitWidth = true
        b.titleLabel?.minimumScaleFactor = 0.7
        b.setTitleColor(accent ? .white : Theme.text, for: .normal)
        b.backgroundColor = accent ? .systemBlue : Theme.keyAction
        b.layer.cornerRadius = 7
    }

    /// Draw the session's state, and the clips for the tray.
    func show(_ session: SelectSession, clips: [String], canPasteSystem: Bool) {
        self.clips = clips
        self.canPasteSystem = canPasteSystem
        let text = session.selection.text
        if session.selection.isSystem {
            preview.text = "“\(text)” (your selection)"
        } else if text.isEmpty {
            preview.text = "Nothing selected: slide right on space to grow it"
        } else {
            preview.text = "“\(text)”"
        }
        for (scope, b) in scopeButtons {
            let on = !session.selection.isSystem && scope == session.scope
            b.backgroundColor = on ? .systemBlue : Theme.keyAction
            b.setTitleColor(on ? .white : Theme.text, for: .normal)
        }
        edgeButton.setTitle(session.edge == .start ? "◀ start" : "end ▶", for: .normal)
        scopes.isHidden = session.selection.isSystem
        hint.isHidden = session.selection.isSystem
        rebuildActions(hasSelection: !text.isEmpty)
        rebuildTray()
    }

    private func rebuildActions(hasSelection: Bool) {
        actions.arrangedSubviews.forEach { $0.removeFromSuperview() }
        func add(_ title: String, enabled: Bool = true, accent: Bool = false, _ action: @escaping () -> Void) {
            let b = UIButton(type: .system)
            style(b, title: title, accent: accent)
            b.isEnabled = enabled
            b.alpha = enabled ? 1 : 0.4
            b.addAction(UIAction { _ in
                UIDevice.current.playInputClick()
                action()
            }, for: .touchUpInside)
            actions.addArrangedSubview(b)
        }
        add("Copy", enabled: hasSelection) { [weak self] in self?.onAction?(.copy) }
        add("Cut", enabled: hasSelection) { [weak self] in self?.onAction?(.cut) }
        add("Delete", enabled: hasSelection) { [weak self] in self?.onAction?(.delete) }
        add("Fix", enabled: hasSelection) { [weak self] in self?.onAction?(.fix) }
        add("Aa", enabled: hasSelection) { [weak self] in self?.onAction?(.changeCase) }
        if canPasteSystem {
            add("Paste") { [weak self] in self?.onSystemPaste?() }
        }
        add(showingTray ? "Hide" : "Clips \(clips.count)", enabled: !clips.isEmpty) { [weak self] in
            guard let self else { return }
            self.showingTray.toggle()
            self.rebuildActions(hasSelection: hasSelection)
            self.rebuildTray()
        }
        add("Done", accent: true) { [weak self] in self?.onDone?() }
    }

    private func rebuildTray() {
        trayStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        tray.isHidden = !showingTray || clips.isEmpty
        for clip in clips {
            let b = UIButton(type: .system)
            style(b, title: " " + ClipStore.preview(clip) + " ")
            b.addAction(UIAction { [weak self] _ in
                UIDevice.current.playInputClick()
                self?.onAction?(.paste(clip))
            }, for: .touchUpInside)
            trayStack.addArrangedSubview(b)
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        let row = min(38, (h - 8) / 3.4)
        let gap: CGFloat = 4
        // Bottom up: actions, then the clip tray or the scopes, then the preview
        actions.frame = CGRect(x: 0, y: h - row, width: w, height: row)
        let middle = CGRect(x: 0, y: h - 2 * row - gap, width: w, height: row)
        scopes.frame = middle
        tray.frame = middle
        scopes.alpha = tray.isHidden ? 1 : 0
        trayStack.frame = CGRect(origin: .zero, size: trayStack.systemLayoutSizeFitting(CGSize(width: 0, height: row)))
        trayStack.frame.size.height = row
        tray.contentSize = trayStack.frame.size
        let top = middle.minY - gap
        hint.frame = CGRect(x: 6, y: top - 14, width: w - 12, height: 14)
        preview.frame = CGRect(x: 6, y: 2, width: w - 12, height: max(0, hint.frame.minY - 4))
    }
}
#endif
