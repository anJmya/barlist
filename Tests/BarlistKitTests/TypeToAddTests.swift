import AppKit
import Testing
@testable import BarlistKit

/// S-034: which keys in the tree start a new task in «Новая задача».
struct TypeToAddTests {
    private func starts(_ characters: String?, command: Bool = false, control: Bool = false) -> Bool {
        TypeToAdd.startsTyping(characters: characters, command: command, control: control)
    }

    private func key(_ code: Int) -> String { String(UnicodeScalar(code)!) }

    @Test func lettersAndDigitsInAnyLayoutStartATask() {
        for typed in ["a", "Z", "п", "П", "ё", "Ё", "7", ".", "«", "—", "é"] {
            #expect(starts(typed), "\(typed)")
        }
    }

    @Test func spaceReturnTabEscAndDeleteDoNot() {
        for typed in [" ", "\r", "\n", "\t", "\u{1b}", "\u{7f}", "\u{3}", "\u{19}"] {
            #expect(!starts(typed), "\(typed.unicodeScalars.map(\.value))")
        }
    }

    @Test func arrowsAndFunctionKeysDoNot() {
        for code in [NSUpArrowFunctionKey, NSDownArrowFunctionKey, NSLeftArrowFunctionKey, NSRightArrowFunctionKey,
                     NSF1FunctionKey, NSHomeFunctionKey, NSEndFunctionKey, NSDeleteFunctionKey, NSPageDownFunctionKey] {
            #expect(!starts(key(code)), "\(code)")
        }
    }

    @Test func commandAndControlCombosDoNot() {
        #expect(!starts("f", command: true))
        #expect(!starts("а", command: true))
        #expect(!starts("k", control: true))
        #expect(!starts("z", command: true, control: true))
    }

    @Test func noCharactersDoNot() {
        #expect(!starts(nil))
        #expect(!starts(""))
    }
}
