//
//  TerminalKeyDecoder.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  Turns the bytes a terminal sends for key presses, pastes and the scroll wheel into events.
//

import Foundation

/// A key, or something that arrives like one.
nonisolated enum TerminalKey: Equatable, Sendable {
    /// Characters the user typed
    case text(String)
    /// Text the user pasted, which may contain newlines
    case paste(String)
    case enter
    case tab
    case backTab
    case backspace
    case delete
    case escape
    case up
    case down
    case left
    case right
    case home
    case end
    case pageUp
    case pageDown
    /// A letter typed with the control key, e.g. `control("a")` for ^A
    case control(Character)
    /// The mouse's scroll wheel moved up
    case scrollUp
    /// The mouse's scroll wheel moved down
    case scrollDown
}

/// Keys held down with a key.
nonisolated struct TerminalKeyModifiers: OptionSet, Equatable, Sendable {
    let rawValue: Int

    static let shift = TerminalKeyModifiers(rawValue: 1)
    static let option = TerminalKeyModifiers(rawValue: 2)
    static let control = TerminalKeyModifiers(rawValue: 4)
}

/// A key press, or a paste or scroll.
nonisolated struct TerminalKeyEvent: Equatable, Sendable {
    let key: TerminalKey
    let modifiers: TerminalKeyModifiers

    init(_ key: TerminalKey, modifiers: TerminalKeyModifiers = []) {
        self.key = key
        self.modifiers = modifiers
    }
}

/// Decodes the bytes a terminal sends into events.
///
/// The bytes for one key can arrive split across reads, so whatever is incomplete is kept until
/// more arrive. A lone escape byte can't be told apart from the start of an escape sequence until
/// more bytes arrive or none do; `flushPendingEscape()` treats it as the Escape key.
nonisolated struct TerminalKeyDecoder {
    private static let escape: UInt8 = 0x1B
    private static let pasteEnd: [UInt8] = Array("\u{1B}[201~".utf8)

    /// Bytes not decoded yet
    private var pending: [UInt8] = []
    /// What's been pasted so far, while a bracketed paste is arriving
    private var paste: [UInt8]?

    /// Whether the last byte was an escape that may or may not start an escape sequence.
    ///
    /// Never during a bracketed paste: there, an escape byte is the start of the end marker, still
    /// to arrive, and taking it as the Escape key would leave the paste with no end.
    var hasPendingEscape: Bool {
        paste == nil && pending == [Self.escape]
    }

    /// Decodes the next bytes from the terminal.
    /// - Parameter bytes: The bytes
    /// - Returns: The events they complete
    mutating func decode(_ bytes: some Sequence<UInt8>) -> [TerminalKeyEvent] {
        pending.append(contentsOf: bytes)
        var events: [TerminalKeyEvent] = []
        var index = 0
        while index < pending.count {
            guard let (consumed, event) = decodeOne(at: index) else { break }
            if let event { events.append(event) }
            index += consumed
        }
        pending.removeSubrange(..<index)
        return events
    }

    /// Treats a lone escape byte as the Escape key, once it's clear nothing else is coming.
    /// - Returns: The Escape key's event, if there was a lone escape byte
    mutating func flushPendingEscape() -> [TerminalKeyEvent] {
        guard hasPendingEscape else { return [] }
        pending.removeAll()
        return [TerminalKeyEvent(.escape)]
    }

    /// Decodes what starts at the given index of the pending bytes.
    /// - Returns: How many bytes it took up and its event if it has one, or nil if it's incomplete
    private mutating func decodeOne(at index: Int) -> (Int, TerminalKeyEvent?)? {
        if paste != nil {
            return decodePaste(at: index)
        }
        let byte = pending[index]
        switch byte {
        case Self.escape:
            return decodeEscape(at: index)
        case 0x0D, 0x0A:
            return (1, TerminalKeyEvent(.enter))
        case 0x09:
            return (1, TerminalKeyEvent(.tab))
        case 0x7F, 0x08:
            return (1, TerminalKeyEvent(.backspace))
        case 0x01...0x1A:
            let letter = Character(UnicodeScalar(byte + 0x60))
            return (1, TerminalKeyEvent(.control(letter)))
        case 0x00, 0x1C...0x1F:
            // ^Space, ^\ and the like: nothing the console uses
            return (1, nil)
        default:
            return decodeText(at: index)
        }
    }

    /// Decodes a run of typed characters.
    private func decodeText(at start: Int) -> (Int, TerminalKeyEvent?)? {
        var end = start
        while end < pending.count {
            let byte = pending[end]
            if byte < 0x20 || byte == 0x7F { break }
            let length = Self.utf8Length(leadingByte: byte)
            // A character split across reads waits for the rest of its bytes.
            if end + length > pending.count {
                break
            }
            end += length
        }
        guard end > start else { return nil }
        let text = String(decoding: pending[start..<end], as: UTF8.self)
        return (end - start, TerminalKeyEvent(.text(text)))
    }

    /// Decodes what starts with an escape byte: a control sequence, or a key typed with Option.
    private mutating func decodeEscape(at start: Int) -> (Int, TerminalKeyEvent?)? {
        guard start + 1 < pending.count else { return nil }
        let next = pending[start + 1]
        switch next {
        case UInt8(ascii: "["):
            return decodeControlSequence(at: start)
        case UInt8(ascii: "O"):
            guard start + 2 < pending.count else { return nil }
            let third = pending[start + 2]
            // Something else arriving, such as ^C, means the sequence was never finished.
            if third < 0x20 || third == 0x7F { return (2, nil) }
            let key: TerminalKey? = switch third {
            case UInt8(ascii: "A"): .up
            case UInt8(ascii: "B"): .down
            case UInt8(ascii: "C"): .right
            case UInt8(ascii: "D"): .left
            case UInt8(ascii: "H"): .home
            case UInt8(ascii: "F"): .end
            default: nil
            }
            return (3, key.map { TerminalKeyEvent($0) })
        case Self.escape:
            // Escape pressed twice; the second may start something else.
            return (1, TerminalKeyEvent(.escape))
        case 0x7F, 0x08:
            return (2, TerminalKeyEvent(.backspace, modifiers: .option))
        case 0x0D:
            return (2, TerminalKeyEvent(.enter, modifiers: .option))
        case 0x20..<0x7F:
            // Terminals send Option+key as escape then the key, when Option is set to act as Meta.
            let text = String(UnicodeScalar(next))
            return (2, TerminalKeyEvent(.text(text), modifiers: .option))
        default:
            return (1, TerminalKeyEvent(.escape))
        }
    }

    /// Decodes a control sequence: escape, "[", parameters, then a final byte.
    private mutating func decodeControlSequence(at start: Int) -> (Int, TerminalKeyEvent?)? {
        var end = start + 2
        while end < pending.count, (0x20...0x3F).contains(pending[end]) {
            end += 1
        }
        guard end < pending.count else { return nil }
        let final = pending[end]
        // Something else arriving, such as ^C, means the sequence was never finished.
        guard (0x40...0x7E).contains(final) else { return (end - start, nil) }
        let length = end - start + 1
        let parameters = String(decoding: pending[(start + 2)..<end], as: UTF8.self)

        if parameters.hasPrefix("<") {
            return (length, Self.mouseEvent(parameters: parameters.dropFirst(), final: final))
        }

        let fields = parameters.split(separator: ";", omittingEmptySubsequences: false)
        let modifiers = Self.modifiers(fields.count > 1 ? fields[1] : nil)

        let key: TerminalKey?
        switch final {
        case UInt8(ascii: "A"): key = .up
        case UInt8(ascii: "B"): key = .down
        case UInt8(ascii: "C"): key = .right
        case UInt8(ascii: "D"): key = .left
        case UInt8(ascii: "H"): key = .home
        case UInt8(ascii: "F"): key = .end
        case UInt8(ascii: "Z"): key = .backTab
        case UInt8(ascii: "~"):
            switch fields.first.flatMap({ Int($0) }) {
            case 1, 7: key = .home
            case 4, 8: key = .end
            case 3: key = .delete
            case 5: key = .pageUp
            case 6: key = .pageDown
            case 200:
                paste = []
                return (length, nil)
            default: key = nil
            }
        default:
            key = nil
        }
        return (length, key.map { TerminalKeyEvent($0, modifiers: modifiers) })
    }

    /// Collects pasted bytes until the paste's end marker arrives.
    private mutating func decodePaste(at start: Int) -> (Int, TerminalKeyEvent?)? {
        let remaining = pending[start...]
        if let markerStart = remaining.firstRange(of: Self.pasteEnd) {
            paste?.append(contentsOf: pending[start..<markerStart.lowerBound])
            let text = String(decoding: paste ?? [], as: UTF8.self)
            paste = nil
            return (markerStart.upperBound - start, TerminalKeyEvent(.paste(text)))
        }
        // Keep back what could be the start of the end marker, in case the rest is still to come.
        let keep = min(remaining.count, Self.pasteEnd.count - 1)
        let take = remaining.count - keep
        guard take > 0 else { return nil }
        paste?.append(contentsOf: pending[start..<(start + take)])
        return (take, nil)
    }

    /// The scroll wheel event an SGR mouse report describes, if it's one.
    ///
    /// Wheel reports are 64 (up), 65 (down), 66 (left) and 67 (right), plus 4, 8 and 16 for
    /// modifier keys. Trackpads send sideways ones during mostly vertical scrolls, so those have
    /// to be told apart.
    private static func mouseEvent(parameters: Substring, final: UInt8) -> TerminalKeyEvent? {
        guard final == UInt8(ascii: "M"),
              let button = parameters.split(separator: ";").first.flatMap({ Int($0) }) else { return nil }
        switch button & ~0b11100 {
        case 64: return TerminalKeyEvent(.scrollUp)
        case 65: return TerminalKeyEvent(.scrollDown)
        default: return nil
        }
    }

    /// The modifiers a control sequence's modifier parameter describes: 1 plus a bit mask.
    private static func modifiers(_ field: Substring?) -> TerminalKeyModifiers {
        guard let field, let value = Int(field), value > 1 else { return [] }
        return TerminalKeyModifiers(rawValue: (value - 1) & 0b111)
    }

    /// How many bytes a UTF-8 character takes, from its first byte.
    private static func utf8Length(leadingByte byte: UInt8) -> Int {
        switch byte {
        case 0xF0...0xF7: return 4
        case 0xE0...0xEF: return 3
        case 0xC0...0xDF: return 2
        default: return 1
        }
    }
}
