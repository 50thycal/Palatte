#if canImport(UIKit)
import UIKit
import KeyPaletteCore

/// The feedback note being written, over the suggestion bar: ✕ to cancel, the note as
/// it is typed (on the keyboard's own keys), and Save. The keys type into the note
/// instead of the app while it is open.
final class FeedbackPanelView: UIView {
    var onCancel: (() -> Void)?
    var onSave: (() -> Void)?

    private let cancel = UIButton(type: .system)
    private let label = UILabel()
    private let save = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.keyAction
        layer.cornerRadius = 8
        cancel.setImage(UIImage(systemName: "xmark"), for: .normal)
        cancel.tintColor = Theme.text
        cancel.accessibilityLabel = "Cancel feedback"
        cancel.addAction(UIAction { [weak self] _ in self?.onCancel?() }, for: .touchUpInside)
        addSubview(cancel)
        label.font = .systemFont(ofSize: 15)
        label.lineBreakMode = .byTruncatingHead
        addSubview(label)
        save.setTitle("Save", for: .normal)
        save.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        save.setTitleColor(.white, for: .normal)
        save.backgroundColor = .systemBlue
        save.layer.cornerRadius = 6
        save.addAction(UIAction { [weak self] _ in self?.onSave?() }, for: .touchUpInside)
        addSubview(save)
        show("")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ text: String) {
        if text.isEmpty {
            label.text = "Feedback: what should change?"
            label.textColor = Theme.muted
        } else {
            label.text = text + "▏"
            label.textColor = Theme.text
        }
        save.isEnabled = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        save.alpha = save.isEnabled ? 1 : 0.4
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height
        cancel.frame = CGRect(x: 0, y: 0, width: 36, height: h)
        save.frame = CGRect(x: bounds.width - 62, y: 4, width: 58, height: h - 8)
        label.frame = CGRect(x: 38, y: 0, width: bounds.width - 38 - 66, height: h)
    }
}

/// While a feedback note is open, the keys edit the note instead of the app's text.
final class FeedbackTextHost: KeyboardHost {
    var text = ""
    var onChange: ((String) -> Void)?
    var contextBefore: String { text }
    var contextAfter: String { "" }
    var showsGlobeKey: Bool { false }

    func perform(_ edit: Edit) {
        text = String(text.dropLast(edit.delete)) + edit.insert
        onChange?(text)
    }

    func moveCursor(by offset: Int) {}
    func switchKeyboard() {}
}
#endif
