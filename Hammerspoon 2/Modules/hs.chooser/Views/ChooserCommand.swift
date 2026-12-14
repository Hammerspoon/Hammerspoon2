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
    ///
    /// - Parameter keyCode: The key code of the key press that produced the selector, if any.
    ///   Return with Cmd has no key binding, so it arrives as `noop:`, and only the key tells
    ///   it apart from any other unbound key.
    init?(selector: Selector, keyCode: UInt16? = nil) {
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
        // Return with any modifiers chooses the row, so onSelect can read
        // hs.eventtap.currentModifiers() to offer alternative actions. Shift-Return arrives as
        // insertNewline:, Option-Return as insertNewlineIgnoringFieldEditor:, and Cmd-Return
        // (which has no binding) as noop:. Ctrl-Return never reaches the field: see
        // init(keyEquivalentKeyCode:modifierFlags:).
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            self = .accept
        case Self.noopSelector where keyCode.map(Self.isReturnKey) == true:
            self = .accept
        case #selector(NSResponder.cancelOperation(_:)):
            self = .cancel
        default:
            return nil
        }
    }

    /// The command a key equivalent stands for. Key equivalents are offered to the panel before
    /// the key reaches the search field or an input method, so only keys that never get there,
    /// or that input methods don't use, belong here:
    ///
    /// - Cmd and one of the number row keys picks one of the first ten rows. These stay on the
    ///   number row whatever characters its keys type in the current layout.
    /// - Return with Ctrl (and any other modifiers) chooses the selected row. AppKit otherwise
    ///   takes Ctrl-Return as a key equivalent to show the field's context menu.
    init?(keyEquivalentKeyCode keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) {
        // Caps Lock (and the function/numeric-pad flags) are irrelevant here and must be
        // excluded, otherwise the exact matches below never succeed while it's on.
        let modifiers = modifierFlags.intersection([.command, .control, .option, .shift])
        if modifiers.contains(.control), Self.isReturnKey(keyCode) {
            self = .accept
        } else if modifiers == .command, let row = Self.numberKeyRowIndex[keyCode] {
            self = .chooseRow(row)
        } else {
            return nil
        }
    }

    /// `noop:`, which the key bindings send for a key press they have no binding for.
    private static let noopSelector = NSSelectorFromString("noop:")

    /// Whether the key code is Return or the keypad's Enter.
    private static func isReturnKey(_ keyCode: UInt16) -> Bool {
        keyCode == 36 || keyCode == 76 // kVK_Return, kVK_ANSI_KeypadEnter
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
