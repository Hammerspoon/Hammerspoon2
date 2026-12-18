//
//  LineEditor.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  The text being typed into the interactive console's input line, with its cursor and selection.
//

import Foundation

/// Text being edited, with a cursor and possibly a selection, and the edits the input line's keys make.
///
/// Positions count characters, as `JSCompletionEdit`'s selections do.
nonisolated struct LineEditor: Equatable, Sendable {
    private(set) var characters: [Character]
    /// Where the cursor is, between 0 (before the first character) and the number of characters
    private(set) var cursor: Int
    /// The selected characters, which typing replaces
    private(set) var selection: Range<Int>?

    /// Creates an editor.
    /// - Parameters:
    ///   - text: The text
    ///   - selection: What to select. With no selection, the cursor goes at the end.
    init(text: String = "", selection: Range<Int>? = nil) {
        let characters = Array(text)
        let validSelection = selection.flatMap { range in
            range.upperBound <= characters.count && !range.isEmpty ? range : nil
        }
        self.characters = characters
        self.selection = validSelection
        cursor = validSelection?.upperBound ?? characters.count
    }

    var text: String {
        String(characters)
    }

    var isEmpty: Bool {
        characters.isEmpty
    }

    // MARK: Typing

    /// Inserts text at the cursor, replacing the selection.
    mutating func insert(_ text: String) {
        // Regrouped once the text is in, as removing the selection could join the characters
        // either side of it, and the text has to go between them.
        deleteSelection(regrouping: false)
        let inserted = Array(text)
        characters.insert(contentsOf: inserted, at: cursor)
        cursor += inserted.count
        regroup()
    }

    /// Deletes the selection, or the character before the cursor (Backspace).
    mutating func deleteBackward() {
        guard !deleteSelection(), cursor > 0 else { return }
        characters.remove(at: cursor - 1)
        cursor -= 1
        regroup()
    }

    /// Deletes the selection, or the character after the cursor (Delete).
    mutating func deleteForward() {
        guard !deleteSelection(), cursor < characters.count else { return }
        characters.remove(at: cursor)
        regroup()
    }

    /// Deletes back to the start of the word before the cursor (^W, Option-Backspace).
    mutating func deleteWordBackward() {
        guard !deleteSelection() else { return }
        let start = wordStart(before: cursor)
        characters.removeSubrange(start..<cursor)
        cursor = start
        regroup()
    }

    /// Deletes up to the end of the word after the cursor (Option-D).
    mutating func deleteWordForward() {
        guard !deleteSelection() else { return }
        characters.removeSubrange(cursor..<wordEnd(after: cursor))
        regroup()
    }

    /// Deletes from the cursor to the end (^K).
    mutating func deleteToEnd() {
        selection = nil
        characters.removeSubrange(cursor...)
        regroup()
    }

    /// Deletes from the start to the cursor (^U).
    mutating func deleteToStart() {
        selection = nil
        characters.removeSubrange(..<cursor)
        cursor = 0
        regroup()
    }

    // MARK: Moving

    /// Moves the cursor back a character, or to the start of the selection.
    mutating func moveLeft() {
        if let selection {
            cursor = selection.lowerBound
            self.selection = nil
        } else {
            cursor = max(cursor - 1, 0)
        }
    }

    /// Moves the cursor forward a character, or to the end of the selection.
    mutating func moveRight() {
        if let selection {
            cursor = selection.upperBound
            self.selection = nil
        } else {
            cursor = min(cursor + 1, characters.count)
        }
    }

    /// Moves the cursor to the start of the word before it.
    mutating func moveWordLeft() {
        selection = nil
        cursor = wordStart(before: cursor)
    }

    /// Moves the cursor to the end of the word after it.
    mutating func moveWordRight() {
        selection = nil
        cursor = wordEnd(after: cursor)
    }

    mutating func moveToStart() {
        selection = nil
        cursor = 0
    }

    mutating func moveToEnd() {
        selection = nil
        cursor = characters.count
    }

    /// Deselects the selection, leaving the cursor where it is.
    mutating func deselect() {
        selection = nil
    }

    // MARK: Helpers

    /// Deletes the selection, if there is one.
    /// - Parameter regrouping: Whether to work out the characters again afterwards
    /// - Returns: Whether there was one
    @discardableResult
    private mutating func deleteSelection(regrouping: Bool = true) -> Bool {
        guard let selection else { return false }
        characters.removeSubrange(selection)
        cursor = selection.lowerBound
        self.selection = nil
        if regrouping { regroup() }
        return true
    }

    /// Works out the characters again after an edit, keeping the cursor after the same text.
    ///
    /// An edit can join characters up: an accent typed on its own combines with the letter before
    /// it, and deleting what's between a `\r` and a `\n` leaves one character. Without this, the
    /// cursor would count the parts separately, while what's drawn has them in one cell.
    private mutating func regroup() {
        let regrouped = Array(String(characters))
        guard regrouped.count != characters.count else { return }
        let beforeCursor = String(characters[..<cursor])
        characters = regrouped
        cursor = min(beforeCursor.count, characters.count)
    }

    /// Whether a character is part of a JavaScript identifier, for moving and deleting by word
    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_" || character == "$"
    }

    /// The start of the word before a position, skipping anything between them that isn't a word.
    private func wordStart(before position: Int) -> Int {
        var index = position
        while index > 0, !Self.isWordCharacter(characters[index - 1]) { index -= 1 }
        while index > 0, Self.isWordCharacter(characters[index - 1]) { index -= 1 }
        return index
    }

    /// The end of the word after a position, skipping anything between them that isn't a word.
    private func wordEnd(after position: Int) -> Int {
        var index = position
        while index < characters.count, !Self.isWordCharacter(characters[index]) { index += 1 }
        while index < characters.count, Self.isWordCharacter(characters[index]) { index += 1 }
        return index
    }
}
