//
//  ChooserCommand.swift
//  Hammerspoon 2
//

import AppKit

/// Something the user asked the chooser to do from the keyboard.
///
/// Most commands arrive as the text system's standard action selectors (`moveDown:`,
/// `insertNewline:`, `cancelOperation:`, ...), which the search field's field editor only
/// sends once an input method has passed on the key. That's what lets Return commit a
/// Japanese composition, Escape cancel it and the arrow keys move through its candidates,
/// instead of the chooser taking those keys for itself (#616). Going through the key
/// bindings also follows the user's own `DefaultKeyBinding.dict`, and the Emacs-style
/// Ctrl-N/Ctrl-P bindings, whatever the keyboard layout.
enum ChooserCommand: Equatable {
    case moveDown
    case moveUp
    case pageDown
    case pageUp
    case moveToFirst
    case moveToLast
    /// Choose the selected row (Return / Enter).
    case accept
    /// Dismiss the chooser (Escape).
    case cancel
    /// Choose one of the first ten rows directly (Cmd-1 ... Cmd-9, Cmd-0).
    case chooseRow(Int)

    /// The command a text-system action selector stands for, or `nil` if the search field
    /// should handle the selector itself (moving the caret, deleting text, and so on).
    init?(selector: Selector) {
        switch selector {
        case #selector(NSResponder.moveDown(_:)):
            self = .moveDown
        case #selector(NSResponder.moveUp(_:)):
            self = .moveUp
        case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)):
            self = .pageDown
        case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)):
            self = .pageUp
        case #selector(NSResponder.scrollToBeginningOfDocument(_:)), #selector(NSResponder.moveToBeginningOfDocument(_:)):
            self = .moveToFirst
        case #selector(NSResponder.scrollToEndOfDocument(_:)), #selector(NSResponder.moveToEndOfDocument(_:)):
            self = .moveToLast
        case #selector(NSResponder.insertNewline(_:)):
            self = .accept
        case #selector(NSResponder.cancelOperation(_:)):
            self = .cancel
        default:
            return nil
        }
    }

    /// The command a key equivalent stands for: Cmd and one of the number row keys picks
    /// one of the first ten rows. These stay on the number row whatever characters its keys
    /// type in the current layout, and input methods don't use them.
    init?(keyEquivalentKeyCode keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) {
        // Caps Lock (and the function/numeric-pad flags) are irrelevant here and must be
        // excluded, otherwise the exact match below never succeeds while it's on.
        guard modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
              let row = Self.numberKeyRowIndex[keyCode] else { return nil }
        self = .chooseRow(row)
    }

    /// Maps the ANSI number-row key codes to the row index they select (Cmd-1 → 0, ..., Cmd-9 → 8, Cmd-0 → 9).
    private static let numberKeyRowIndex: [UInt16: Int] = [
        18: 0, // kVK_ANSI_1
        19: 1, // kVK_ANSI_2
        20: 2, // kVK_ANSI_3
        21: 3, // kVK_ANSI_4
        23: 4, // kVK_ANSI_5
        22: 5, // kVK_ANSI_6
        26: 6, // kVK_ANSI_7
        28: 7, // kVK_ANSI_8
        25: 8, // kVK_ANSI_9
        29: 9  // kVK_ANSI_0
    ]
}
