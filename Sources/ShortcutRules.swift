import Carbon
import Foundation

/// What the shortcut recorder on the Shortcuts page refuses besides "no modifier at all": a global shortcut that
/// would take a key away from every other app (⌘ plus a letter is Copy, Quit, …) or one macOS already uses.
extension KeyShortcut {
    /// Short words for the recorder's note; nil when the shortcut is fine to register.
    var problem: String? {
        // ⌘ and ⇧ alone belong to the front app. Needs ⌃ or ⌥ as well.
        if modifiers & (controlKey | optionKey) == 0 { return "Add ⌃ or ⌥ too" }
        if KeyShortcut.macOSOwned.contains(where: { $0.keyCode == keyCode && $0.modifiers == modifiers }) { return "Used by macOS" }
        // ⌃ with an arrow moves between Spaces and opens Mission Control, with or without ⇧.
        if modifiers & ~shiftKey == controlKey, [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow].contains(keyCode) { return "Used by macOS" }
        return nil
    }

    private static let macOSOwned: [(keyCode: Int, modifiers: Int)] = [
        (kVK_Space, controlKey),                     // previous input source
        (kVK_Space, controlKey | optionKey),         // next input source
        (kVK_Space, controlKey | cmdKey),            // emoji & symbols
        (kVK_Space, optionKey | cmdKey),             // Finder search
        (kVK_Escape, optionKey | cmdKey),            // Force Quit
        (kVK_ANSI_Q, controlKey | cmdKey),           // lock screen
        (kVK_ANSI_F, controlKey | cmdKey),           // full screen
        (kVK_Tab, controlKey),                       // next tab in nearly every app
    ]
}
