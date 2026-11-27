import Foundation

/// S-034: typing in the tree starts a new task. A key that types a
/// character (a letter, a digit, punctuation, in any layout, with or
/// without Shift or ⌥) moves the cursor to «Новая задача» and the character
/// goes into it. Space (it completes), Return, Tab, Esc, Delete, the arrows,
/// the function keys and anything with ⌘ or ⌃ keep their own meaning.
public enum TypeToAdd {
    /// `characters` is what the key types in the current layout (NSEvent.characters).
    public static func startsTyping(characters: String?, command: Bool, control: Bool) -> Bool {
        guard !command, !control, let characters, !characters.isEmpty else { return false }
        return characters.unicodeScalars.allSatisfy(isPrintable)
    }

    private static func isPrintable(_ scalar: Unicode.Scalar) -> Bool {
        // The arrows, F1–F35, Home, End, forward delete: AppKit's function keys.
        if (0xF700...0xF8FF).contains(scalar.value) { return false }
        if CharacterSet.whitespacesAndNewlines.contains(scalar) || CharacterSet.controlCharacters.contains(scalar) { return false }
        return true
    }
}
