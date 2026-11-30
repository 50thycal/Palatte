#if canImport(UIKit)
import UIKit
import KeyPaletteCore

/// What the keyboard view needs from wherever it lives: the real text field
/// (through a keyboard extension's `textDocumentProxy`) or the app's playground.
public protocol KeyboardHost: AnyObject {
    var contextBefore: String { get }
    var contextAfter: String { get }
    /// iOS asks every keyboard to offer a way to switch to the next one.
    var showsGlobeKey: Bool { get }
    func perform(_ edit: Edit)
    func moveCursor(by offset: Int)
    func switchKeyboard()
    /// The person un-corrected a word: it is theirs from now on.
    func didLearn(_ word: String)
    /// False where the text isn't language (URL, email and number fields): key morph
    /// then leaves every tap to plain geometry.
    var textIsLanguage: Bool { get }
    /// Text is selected (the system shows no text before the caret when everything is selected).
    var hasSelection: Bool { get }
    /// What kind of field this is: the layout, the return key's label, autocorrect.
    var fieldTraits: FieldTraits { get }
    /// The text the person selected with the system's handles, if any.
    var selectedText: String? { get }
    /// Full Access is on: the system clipboard can be used (select mode's copy and paste).
    var hasFullAccess: Bool { get }
    /// Put text on the system clipboard (only called with Full Access).
    func copyToClipboard(_ text: String)
    /// The system clipboard's text (only read with Full Access, when the person taps Paste).
    var clipboardText: String? { get }
}

public extension KeyboardHost {
    func didLearn(_ word: String) {}
    var textIsLanguage: Bool { true }
    var hasSelection: Bool { false }
    var fieldTraits: FieldTraits { FieldTraits() }
    var selectedText: String? { nil }
    var hasFullAccess: Bool { false }
    func copyToClipboard(_ text: String) {}
    var clipboardText: String? { nil }
}
#endif
