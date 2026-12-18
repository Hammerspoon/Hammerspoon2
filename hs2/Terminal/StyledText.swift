//
//  StyledText.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  Text with colours and attributes, measured and wrapped in terminal cells, for the
//  interactive console to draw.
//

import Foundation

/// A colour text can be drawn in.
nonisolated enum TerminalColor: Equatable, Hashable, Sendable {
    /// One of the 16 colours the user's terminal theme defines: 0–7, and their bright versions 8–15
    case standard(UInt8)
    /// One of the 256-colour palette's colours
    case palette(UInt8)
    /// A 24-bit colour
    case rgb(UInt8, UInt8, UInt8)

    static let red = TerminalColor.standard(1)
    static let green = TerminalColor.standard(2)
    static let yellow = TerminalColor.standard(3)
    /// Bright magenta, matching hs2's plain output
    static let magenta = TerminalColor.standard(13)
    /// Bright blue, since the standard blue is hard to read on dark backgrounds
    static let blue = TerminalColor.standard(12)

    /// The SGR parameters that select this colour
    /// - Parameter isForeground: Whether it's for the text rather than its background
    func sgrParameters(isForeground: Bool) -> String {
        switch self {
        case .standard(let index) where index < 8:
            return String((isForeground ? 30 : 40) + Int(index))
        case .standard(let index):
            return String((isForeground ? 90 : 100) + Int(index % 16) - 8)
        case .palette(let index):
            return "\(isForeground ? 38 : 48);5;\(index)"
        case .rgb(let red, let green, let blue):
            return "\(isForeground ? 38 : 48);2;\(red);\(green);\(blue)"
        }
    }
}

/// How text is drawn: its colours and attributes.
nonisolated struct TextStyle: Equatable, Hashable, Sendable {
    var foreground: TerminalColor?
    var background: TerminalColor?
    var isBold = false
    var isDim = false
    var isInverse = false

    static let plain = TextStyle()
    /// For text that matters less, e.g. key hints. It's the theme's own text colour, faded, rather
    /// than its "bright black", which many dark themes make nearly the same as the background.
    static let secondary = TextStyle(dim: true)

    init(foreground: TerminalColor? = nil,
         background: TerminalColor? = nil,
         bold: Bool = false,
         dim: Bool = false,
         inverse: Bool = false) {
        self.foreground = foreground
        self.background = background
        self.isBold = bold
        self.isDim = dim
        self.isInverse = inverse
    }

    /// The escape sequence that switches to this style, whatever the current one is
    var escapeSequence: String {
        var parameters = ["0"]
        if isBold { parameters.append("1") }
        if isDim { parameters.append("2") }
        if isInverse { parameters.append("7") }
        if let foreground { parameters.append(foreground.sgrParameters(isForeground: true)) }
        if let background { parameters.append(background.sgrParameters(isForeground: false)) }
        return "\u{1B}[" + parameters.joined(separator: ";") + "m"
    }
}

extension Character {
    /// How many terminal cells the character takes up: 2 for wide characters such as CJK
    /// ideographs and emoji, otherwise 1.
    nonisolated var terminalWidth: Int {
        guard let first = unicodeScalars.first else { return 0 }
        // An emoji presentation selector makes the character an emoji, e.g. ❤️
        if unicodeScalars.contains(where: { $0.value == 0xFE0F }) { return 2 }
        if first.properties.isEmojiPresentation { return 2 }
        switch first.value {
        case 0x1100...0x115F,       // Hangul Jamo
             0x2E80...0x303E,       // CJK radicals and punctuation
             0x3041...0x33FF,       // Kana, CJK compatibility
             0x3400...0x4DBF,       // CJK extension A
             0x4E00...0x9FFF,       // CJK unified ideographs
             0xA000...0xA4CF,       // Yi
             0xAC00...0xD7A3,       // Hangul syllables
             0xF900...0xFAFF,       // CJK compatibility ideographs
             0xFE30...0xFE4F,       // CJK compatibility forms
             0xFF00...0xFF60,       // Fullwidth forms
             0xFFE0...0xFFE6,
             0x20000...0x3FFFD:     // CJK extensions B onwards
            return 2
        default:
            return 1
        }
    }

    /// Whether drawing the character could change the terminal's state rather than show something,
    /// e.g. an escape character starting a control sequence.
    nonisolated var isTerminalControl: Bool {
        unicodeScalars.contains { scalar in
            scalar.value < 0x20 || (0x7F...0x9F).contains(scalar.value)
        }
    }
}

/// Text made of runs in different styles.
nonisolated struct StyledText: Equatable, Sendable {
    /// Some text in one style.
    struct Run: Equatable, Sendable {
        var text: String
        var style: TextStyle
    }

    private(set) var runs: [Run] = []

    init() {}

    /// Creates text in a single style.
    /// - Parameters:
    ///   - text: The text. Control characters are shown as "�", other than newlines, which
    ///     `wrapped(toWidth:)` breaks at.
    ///   - style: How it's drawn
    init(_ text: String, style: TextStyle = .plain) {
        append(text, style: style)
    }

    /// Adds text to the end.
    /// - Parameters:
    ///   - text: The text. Control characters are shown as "�", other than newlines.
    ///   - style: How it's drawn
    mutating func append(_ text: String, style: TextStyle = .plain) {
        let safeText = Self.sanitized(text)
        guard !safeText.isEmpty else { return }
        if let last = runs.last, last.style == style {
            runs[runs.count - 1].text += safeText
        } else {
            runs.append(Run(text: safeText, style: style))
        }
    }

    /// Adds other styled text to the end.
    mutating func append(_ other: StyledText) {
        for run in other.runs {
            append(run.text, style: run.style)
        }
    }

    static func + (lhs: StyledText, rhs: StyledText) -> StyledText {
        var result = lhs
        result.append(rhs)
        return result
    }

    /// The same text in different styles.
    /// - Parameter transform: Turns each run's style into its new one
    func restyled(_ transform: (TextStyle) -> TextStyle) -> StyledText {
        var result = StyledText()
        for run in runs {
            result.append(run.text, style: transform(run.style))
        }
        return result
    }

    /// The text without its styles
    var plainText: String {
        runs.map(\.text).joined()
    }

    /// How many terminal cells it takes up
    var width: Int {
        runs.reduce(0) { total, run in
            total + run.text.reduce(0) { $0 + $1.terminalWidth }
        }
    }

    /// The text, cut short if it's wider than the given width.
    /// - Parameter width: The most terminal cells it may take up
    func truncated(toWidth width: Int) -> StyledText {
        var result = StyledText()
        var remaining = width
        for run in runs {
            var text = ""
            for character in run.text {
                let characterWidth = character.terminalWidth
                guard characterWidth <= remaining else {
                    result.append(text, style: run.style)
                    return result
                }
                text.append(character)
                remaining -= characterWidth
            }
            result.append(text, style: run.style)
        }
        return result
    }

    /// The text with other text drawn over part of it, as a popup is drawn over what's beneath.
    /// - Parameters:
    ///   - other: The text to draw over it
    ///   - column: The cell `other` starts at. If this text is shorter, it's padded with spaces.
    /// - Returns: The text, with the cells `other` covers replaced. A wide character only partly
    ///   covered is replaced by spaces.
    func overlaying(_ other: StyledText, atColumn column: Int) -> StyledText {
        var result = truncated(toWidth: column)
        result.append(String(repeating: " ", count: column - result.width))
        result.append(other)
        result.append(droppingColumns(column + other.width))
        return result
    }

    /// The text after its first cells.
    /// - Parameter columns: How many cells to drop
    private func droppingColumns(_ columns: Int) -> StyledText {
        var result = StyledText()
        var position = 0
        for run in runs {
            var text = ""
            for character in run.text {
                let characterWidth = character.terminalWidth
                defer { position += characterWidth }
                if position >= columns {
                    text.append(character)
                } else if position + characterWidth > columns {
                    // Half of a wide character is left showing.
                    text += String(repeating: " ", count: position + characterWidth - columns)
                }
            }
            result.append(text, style: run.style)
        }
        return result
    }

    /// The escape sequences and text that draw it, ending in the default style.
    /// Newlines are drawn as spaces; wrap the text first to break lines at them.
    var rendered: String {
        var output = ""
        for run in runs {
            output += run.style.escapeSequence
            output += run.text.replacingOccurrences(of: "\n", with: " ")
        }
        if !runs.isEmpty {
            output += "\u{1B}[0m"
        }
        return output
    }

    /// Breaks the text into lines no wider than the given width: at newlines, after spaces where it
    /// can, and anywhere else where it must. Lines after the first can be indented, so wrapped text
    /// lines up under a label.
    /// - Parameters:
    ///   - width: The most terminal cells a line may take up
    ///   - indent: How many spaces to put at the start of each line after the first
    /// - Returns: The lines. Empty text is one empty line.
    func wrapped(toWidth width: Int, indent: Int = 0) -> [StyledText] {
        let width = max(width, 1)
        let indent = indent < width ? indent : 0
        var lines: [StyledText] = []

        /// The characters of the line being built, with their styles and widths
        var line: [(character: Character, style: TextStyle, width: Int)] = []
        var lineWidth = 0
        /// Where the line can be broken: the index just after its last space
        var breakIndex: Int?
        /// How many cells the line being built may take up
        var available: Int { lines.isEmpty ? width : width - indent }

        /// How many of the line's characters fit in it, for breaking it where there's no space.
        func fittingCount() -> Int {
            var total = 0
            let count = line.prefix { cell in
                total += cell.width
                return total <= available
            }.count
            return max(count, 1)
        }

        func finishLine(upTo end: Int) {
            var text = StyledText()
            if !lines.isEmpty, indent > 0 {
                text.append(String(repeating: " ", count: indent))
            }
            // Spaces at the end of a wrapped line would only push the cursor along.
            var lastIndex = end
            while lastIndex > 0, line[lastIndex - 1].character == " " { lastIndex -= 1 }
            for cell in line[..<lastIndex] {
                text.append(String(cell.character), style: cell.style)
            }
            lines.append(text)
            line.removeSubrange(..<end)
            lineWidth = line.reduce(0) { $0 + $1.width }
            breakIndex = nil
        }

        for run in runs {
            for character in run.text {
                if character == "\n" {
                    finishLine(upTo: line.count)
                    continue
                }
                let characterWidth = character.terminalWidth
                if character == " ", !line.isEmpty, lineWidth + characterWidth > available {
                    // A space where the line ends is the break itself.
                    finishLine(upTo: line.count)
                    continue
                }
                // What's left after a break can still be too long: lines after the first are
                // narrower when they're indented.
                while !line.isEmpty, lineWidth + characterWidth > available {
                    finishLine(upTo: breakIndex ?? fittingCount())
                }
                line.append((character, run.style, characterWidth))
                lineWidth += characterWidth
                if character == " " {
                    breakIndex = line.count
                }
            }
        }
        if !line.isEmpty || lines.isEmpty {
            finishLine(upTo: line.count)
        }
        return lines
    }

    /// The text, with characters that could change the terminal's state rather than show something
    /// replaced. Tabs become spaces, and Windows line endings become newlines.
    private static func sanitized(_ text: String) -> String {
        guard text.contains(where: \.isTerminalControl) else { return text }
        var result = ""
        for character in text {
            switch character {
            case "\n", "\r\n":
                result.append("\n")
            case "\t":
                result += "    "
            case _ where character.isTerminalControl:
                result.append("\u{FFFD}")
            default:
                result.append(character)
            }
        }
        return result
    }
}
