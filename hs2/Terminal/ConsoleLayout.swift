//
//  ConsoleLayout.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  Lays out the interactive console's screen: its output above, then a divider, the input line
//  and a status line.
//

import Foundation

/// One entry in the console's output.
nonisolated struct ConsoleLine {
    enum Kind: Equatable {
        /// A log message, with its level's label and the colour it's shown in
        case log(label: String, color: TerminalColor)
        /// The user's input, echoed back
        case input
        /// An evaluation's result
        case result
        /// A JavaScript error, or a failure to reach Hammerspoon 2
        case error
        /// A message from hs2 itself, e.g. that Hammerspoon 2 disconnected
        case notice
    }

    /// Identifies the line; later lines have larger IDs
    let id: Int
    let kind: Kind
    let text: String
    /// A thumbnail to show beneath the text, when an evaluation's result is an image
    let thumbnail: TerminalThumbnail?
}

/// One row of the console's output on screen.
nonisolated enum ConsoleRow {
    /// A row of text
    case text(StyledText)
    /// One of the rows of cells a thumbnail takes up
    case image(TerminalThumbnail, row: Int)
}

/// Where a thumbnail goes on screen.
nonisolated struct ImagePlacement: Equatable {
    let thumbnail: TerminalThumbnail
    /// The screen row its first visible row goes on, counting from 0 at the top
    let screenRow: Int
    /// Which of its rows of cells are on screen
    let visibleRows: Range<Int>

    static func == (lhs: ImagePlacement, rhs: ImagePlacement) -> Bool {
        lhs.thumbnail === rhs.thumbnail && lhs.screenRow == rhs.screenRow && lhs.visibleRows == rhs.visibleRows
    }

    /// The screen rows it covers
    var screenRows: Range<Int> {
        screenRow..<(screenRow + visibleRows.count)
    }
}

/// What the console shows on screen at a moment.
nonisolated struct ConsoleFrame {
    /// Each screen row's text, from the top
    var rows: [StyledText]
    /// The thumbnails to draw over the rows, when the terminal has an image protocol
    var images: [ImagePlacement]
    /// Where the cursor goes, counting from 0
    var cursor: (row: Int, column: Int)
}

/// A menu to choose from, drawn over the output just above the input line, e.g. Tab completions.
nonisolated struct ConsolePopup: Equatable {
    /// The choices
    var items: [String]
    /// Which item is highlighted
    var highlighted: Int
    /// The character in the input that the items line up under
    var anchor: Int
    /// Which characters of each item to show in bold, e.g. because they've been typed. An item cut
    /// short to fit drops characters from its start if that's what it takes to show them.
    var matches: [Range<Int>]
    /// What the status line says while the popup's shown
    var hints: String

    /// Creates a popup.
    /// - Parameters:
    ///   - items: The choices
    ///   - highlighted: Which item is highlighted
    ///   - anchor: The character in the input that the items line up under
    ///   - matches: Which characters of each item to show in bold
    ///   - hints: What the status line says while it's shown
    init(items: [String], highlighted: Int, anchor: Int, matches: [Range<Int>], hints: String = ConsoleLayout.popupHints) {
        self.items = items
        self.highlighted = highlighted
        self.anchor = anchor
        self.matches = matches
        self.hints = hints
    }

    /// Creates a popup whose items all start with what's been typed, e.g. completions.
    /// - Parameters:
    ///   - items: The choices
    ///   - highlighted: Which item is highlighted
    ///   - anchor: The character in the input that the items line up under
    ///   - matchLength: How many characters at the start of each item to show in bold
    init(items: [String], highlighted: Int, anchor: Int, matchLength: Int) {
        self.init(items: items, highlighted: highlighted, anchor: anchor,
                  matches: Array(repeating: 0..<max(matchLength, 0), count: items.count))
    }
}

/// What the console's status line says.
nonisolated struct ConsoleStatus: Equatable {
    /// Whether Hammerspoon 2 is connected to the broker
    var isConnected = true
    /// Whether it's taking a while to evaluate something
    var isWaiting = false
    /// A message replacing the key hints for now, e.g. how to quit
    var message: String?
}

/// Lays out the console's screen, keeping each output line's wrapped rows until the width changes.
nonisolated final class ConsoleLayout {
    static let prompt = "hs2> "
    static let placeholder = "JavaScript"
    static let hints = "Tab completes · ↑↓ ^R history · PgUp/PgDn scroll · ^L clears · ^D quits"
    static let scrolledHints = "Esc returns to the bottom"
    static let popupHints = "Tab or ↑↓ chooses · Return accepts · Esc closes"
    /// The prompt while searching the history backward, as ^R does
    static let backwardSearchPrompt = "bck-i-search> "
    /// The prompt while searching the history forward, as ^S does
    static let forwardSearchPrompt = "fwd-i-search> "
    static let searchPlaceholder = "Search history"
    static let searchHints = "^R older · ^S newer · Return accepts · Esc cancels"
    /// The most items a popup shows at once
    static let popupMaxItems = 10

    let graphics: TerminalGraphics
    let colorDepth: TerminalColorDepth

    /// The width rows were last wrapped to
    private var cachedWidth = 0
    /// Each output line's rows, by its ID
    private var cachedRows: [Int: [ConsoleRow]] = [:]
    /// How far the input line is scrolled across, in cells, to keep the cursor in view
    private var inputScroll = 0
    /// How far the popup's items are scrolled, to keep the highlighted one in view
    private var popupScroll = 0

    init(graphics: TerminalGraphics, colorDepth: TerminalColorDepth) {
        self.graphics = graphics
        self.colorDepth = colorDepth
    }

    /// How many output rows the console has room for on a screen of a given height.
    static func outputHeight(screenHeight: Int) -> Int {
        max(screenHeight - 3, 0)
    }

    /// How many of a popup's items show at once, at most, on a screen of a given height.
    static func popupVisibleItems(screenHeight: Int) -> Int {
        // The popup is drawn over the output, with a border above and below its items.
        max(min(popupMaxItems, outputHeight(screenHeight: screenHeight) - 2), 0)
    }

    /// Lays out the screen.
    /// - Parameters:
    ///   - lines: The output
    ///   - editor: The input line
    ///   - prompt: What the input line starts with
    ///   - placeholder: What the input line shows while it's empty
    ///   - status: What the status line says
    ///   - scrollOffset: How many rows the output is scrolled back from the bottom
    ///   - newLinesBelow: How many lines have arrived below what's shown, when scrolled back
    ///   - popup: A menu to show above the input line, if there is one
    ///   - width: The screen's width, in cells
    ///   - height: The screen's height, in cells
    func frame(lines: [ConsoleLine],
               editor: LineEditor,
               prompt: String = ConsoleLayout.prompt,
               placeholder: String = ConsoleLayout.placeholder,
               status: ConsoleStatus,
               scrollOffset: Int,
               newLinesBelow: Int,
               popup: ConsolePopup? = nil,
               width: Int,
               height: Int) -> ConsoleFrame {
        let width = max(width, 1)
        let height = max(height, 1)

        var rows: [StyledText] = []
        var images: [ImagePlacement] = []

        let outputHeight = Self.outputHeight(screenHeight: height)
        let (inputRow, cursorColumn, anchorColumn) = inputLine(editor: editor, prompt: prompt, placeholder: placeholder, anchor: popup?.anchor, width: width)
        if outputHeight > 0 {
            let output = outputRows(lines: lines, width: width)
            let scroll = min(scrollOffset, max(output.count - outputHeight, 0))
            let start = max(output.count - outputHeight - scroll, 0)
            let visible = output[start..<min(start + outputHeight, output.count)]
            for (screenRow, row) in visible.enumerated() {
                switch row {
                case .text(let text):
                    rows.append(text)
                case .image(let thumbnail, let imageRow):
                    if graphics == .halfBlocks {
                        rows.append(thumbnail.halfBlocks(colorDepth: colorDepth)[imageRow].truncated(toWidth: width))
                    } else {
                        rows.append(StyledText())
                        if let last = images.last, last.thumbnail === thumbnail,
                           last.visibleRows.upperBound == imageRow {
                            images[images.count - 1] = ImagePlacement(thumbnail: thumbnail,
                                                                      screenRow: last.screenRow,
                                                                      visibleRows: last.visibleRows.lowerBound..<(imageRow + 1))
                        } else {
                            images.append(ImagePlacement(thumbnail: thumbnail,
                                                         screenRow: screenRow,
                                                         visibleRows: imageRow..<(imageRow + 1)))
                        }
                    }
                }
            }
            rows += Array(repeating: StyledText(), count: outputHeight - visible.count)
            if let popup, let anchorColumn {
                drawPopup(popup, anchorColumn: anchorColumn, over: &rows, images: &images, width: width)
            } else {
                popupScroll = 0
            }
            rows.append(StyledText(String(repeating: "─", count: width), style: .secondary))
        }

        let cursorRow = rows.count
        rows.append(inputRow)
        if height >= 2 {
            rows.append(statusLine(status,
                                   scrollOffset: scrollOffset,
                                   newLinesBelow: newLinesBelow,
                                   popupHints: popup?.hints,
                                   width: width))
        }
        // A screen too short for everything shows the input line first.
        if rows.count > height {
            rows = Array(rows[cursorRow..<(cursorRow + height)])
            images = []
            return ConsoleFrame(rows: rows, images: images, cursor: (0, cursorColumn))
        }
        return ConsoleFrame(rows: rows, images: images, cursor: (cursorRow, cursorColumn))
    }

    /// How many rows the output takes up at a width.
    func outputRowCount(lines: [ConsoleLine], width: Int) -> Int {
        outputRows(lines: lines, width: max(width, 1)).count
    }

    /// How many rows some lines take up at a width.
    func rowCount(of lines: some Sequence<ConsoleLine>, width: Int) -> Int {
        let width = max(width, 1)
        prepareCache(width: width)
        return lines.reduce(0) { $0 + rows(for: $1).count }
    }

    // MARK: Output

    private func prepareCache(width: Int) {
        if width != cachedWidth {
            cachedRows.removeAll()
            cachedWidth = width
        }
    }

    private func outputRows(lines: [ConsoleLine], width: Int) -> [ConsoleRow] {
        prepareCache(width: width)
        // Forget lines that have gone, e.g. been cleared.
        if cachedRows.count > lines.count * 2 {
            let ids = Set(lines.map(\.id))
            cachedRows = cachedRows.filter { ids.contains($0.key) }
        }
        return lines.flatMap { rows(for: $0) }
    }

    private func rows(for line: ConsoleLine) -> [ConsoleRow] {
        if let rows = cachedRows[line.id] { return rows }

        let text: StyledText
        var indent = 0
        switch line.kind {
        case .log(let label, let color):
            let prefix = "[\(label)] "
            text = StyledText(prefix, style: TextStyle(foreground: color, bold: true)) + StyledText(line.text)
            indent = prefix.count
        case .input:
            text = StyledText("> ", style: TextStyle(foreground: .blue, bold: true)) + StyledText(line.text)
            indent = 2
        case .result:
            text = StyledText(line.text)
        case .error:
            text = StyledText(line.text, style: TextStyle(foreground: .red))
        case .notice:
            text = StyledText(line.text, style: TextStyle(foreground: .blue))
        }
        // A hanging indent only helps when there's plenty of room beside it.
        if indent * 3 > cachedWidth {
            indent = 0
        }

        var rows = text.wrapped(toWidth: cachedWidth, indent: indent).map { ConsoleRow.text($0) }
        if let thumbnail = line.thumbnail {
            rows += (0..<thumbnail.rows).map { ConsoleRow.image(thumbnail, row: $0) }
        }
        cachedRows[line.id] = rows
        return rows
    }

    // MARK: Input line

    /// The input line, the column the cursor goes in, and the column a character is shown in.
    /// - Parameters:
    ///   - editor: The input
    ///   - prompt: What the line starts with
    ///   - placeholder: What the line shows while the input's empty
    ///   - anchor: A character to find the column of, if any
    ///   - width: The screen's width
    /// - Returns: The row, the cursor's column, and the anchor's column, or nil if there's no anchor
    ///   or no room for the input. If the anchor's scrolled out of view, it's the nearest column.
    private func inputLine(editor: LineEditor,
                           prompt: String,
                           placeholder: String,
                           anchor: Int?,
                           width: Int) -> (StyledText, Int, Int?) {
        var row = StyledText(prompt, style: TextStyle(foreground: .blue, bold: true))
        let promptWidth = row.width
        let available = width - promptWidth
        guard available > 1 else {
            return (row.truncated(toWidth: width), min(promptWidth, width - 1), nil)
        }

        if editor.isEmpty {
            inputScroll = 0
            row.append(placeholder, style: .secondary)
            return (row.truncated(toWidth: width), promptWidth, anchor == 0 ? promptWidth : nil)
        }

        // Each character's cell; newlines in pasted code show as ⏎.
        let selectionStyle = TextStyle(inverse: true)
        let newlineStyle = TextStyle.secondary
        var cells: [(text: String, style: TextStyle, width: Int)] = []
        var cursorCell = 0
        var anchorCell: Int?
        var totalWidth = 0
        for (index, character) in editor.characters.enumerated() {
            if index == editor.cursor { cursorCell = totalWidth }
            if index == anchor { anchorCell = totalWidth }
            let isSelected = editor.selection?.contains(index) ?? false
            if character == "\n" || character == "\r\n" {
                cells.append(("⏎", isSelected ? selectionStyle : newlineStyle, 1))
            } else {
                // Measure what's shown: e.g. a tab is shown as several spaces.
                let text = StyledText(String(character))
                cells.append((text.plainText, isSelected ? selectionStyle : .plain, max(text.width, 1)))
            }
            totalWidth += cells[cells.count - 1].width
        }
        if editor.cursor >= editor.characters.count { cursorCell = totalWidth }
        if let anchor, anchor >= editor.characters.count { anchorCell = totalWidth }

        // Scroll just enough to keep the cursor in view, leaving its own cell at the end.
        if cursorCell < inputScroll {
            inputScroll = cursorCell
        } else if cursorCell >= inputScroll + available {
            inputScroll = cursorCell - available + 1
        }
        inputScroll = min(inputScroll, max(totalWidth + 1 - available, 0))

        var column = 0
        var used = 0
        for cell in cells {
            defer { column += cell.width }
            guard column >= inputScroll else {
                // A wide character partly scrolled out of view leaves spaces for the rest of it.
                let visibleWidth = column + cell.width - inputScroll
                if visibleWidth > 0 {
                    row.append(String(repeating: " ", count: visibleWidth), style: cell.style)
                    used += visibleWidth
                }
                continue
            }
            guard used + cell.width <= available else { break }
            row.append(cell.text, style: cell.style)
            used += cell.width
        }
        // An anchor scrolled out of view counts as being at the edge it's beyond, so a popup still shows.
        let anchorColumn = anchorCell.map { promptWidth + min(max($0 - inputScroll, 0), available) }
        return (row, promptWidth + cursorCell - inputScroll, anchorColumn)
    }

    // MARK: Popup

    /// Draws a popup over the bottom of the output, lining its items up under a column of the input.
    /// - Parameters:
    ///   - popup: What to draw
    ///   - anchorColumn: The column its items line up under
    ///   - rows: The output's rows, to draw over
    ///   - images: The thumbnails over the output's rows, which are cut short where they'd cover it
    ///   - width: The screen's width
    private func drawPopup(_ popup: ConsolePopup,
                           anchorColumn: Int,
                           over rows: inout [StyledText],
                           images: inout [ImagePlacement],
                           width: Int) {
        let visibleCount = min(popup.items.count, Self.popupMaxItems, rows.count - 2)
        // A border, a space each side, and room for something of each item.
        guard visibleCount > 0, width >= 8, popup.items.indices.contains(popup.highlighted) else { return }

        // Scroll just enough to keep the highlighted item in view.
        if popup.highlighted < popupScroll {
            popupScroll = popup.highlighted
        } else if popup.highlighted >= popupScroll + visibleCount {
            popupScroll = popup.highlighted - visibleCount + 1
        }
        popupScroll = min(max(popupScroll, 0), popup.items.count - visibleCount)

        let itemWidth = min(popup.items.map { StyledText($0).width }.max() ?? 0, width - 4)
        let boxWidth = itemWidth + 4
        // The items' text starts two cells in, after the border and a space.
        let left = min(max(anchorColumn - 2, 0), width - boxWidth)
        let top = rows.count - visibleCount - 2
        let borderStyle = TextStyle(foreground: .blue)

        var box: [StyledText] = [StyledText("┌" + String(repeating: "─", count: boxWidth - 2) + "┐", style: borderStyle)]
        for index in popupScroll..<(popupScroll + visibleCount) {
            var item = StyledText(" ")
            let characters = Array(StyledText(popup.items[index]).plainText)
            let match = popup.matches.indices.contains(index) ? popup.matches[index].clamped(to: 0..<characters.count) : 0..<0
            let start = Self.firstShownCharacter(of: characters, showing: match, inWidth: itemWidth)
            if start > 0 {
                item.append("…")
            }
            item.append(String(characters[start..<match.lowerBound]))
            item.append(String(characters[match]), style: TextStyle(bold: true))
            item.append(String(characters[match.upperBound...]))
            if item.width > itemWidth + 1 {
                item = item.truncated(toWidth: itemWidth)
                item.append("…")
            }
            item.append(String(repeating: " ", count: itemWidth + 2 - item.width))
            if index == popup.highlighted {
                item = item.restyled { TextStyle(bold: $0.isBold, inverse: true) }
            }
            box.append(StyledText("│", style: borderStyle) + item + StyledText("│", style: borderStyle))
        }
        // When the items don't all fit, the bottom border says where the highlighted one is.
        var bottom = String(repeating: "─", count: boxWidth - 2)
        let position = " \(popup.highlighted + 1)/\(popup.items.count) "
        if popup.items.count > visibleCount, position.count + 1 <= bottom.count {
            bottom = String(bottom.dropLast(position.count + 1)) + position + "─"
        }
        box.append(StyledText("└" + bottom + "┘", style: borderStyle))

        for (offset, boxRow) in box.enumerated() {
            rows[top + offset] = rows[top + offset].overlaying(boxRow, atColumn: left)
        }

        // Images in a layer above the text would cover the popup, so they stop above it.
        images = images.compactMap { image in
            guard left < image.thumbnail.columns, image.screenRows.upperBound > top else { return image }
            let rowsAbove = top - image.screenRow
            guard rowsAbove > 0 else { return nil }
            return ImagePlacement(thumbnail: image.thumbnail,
                                  screenRow: image.screenRow,
                                  visibleRows: image.visibleRows.lowerBound..<(image.visibleRows.lowerBound + rowsAbove))
        }
    }

    /// Where an item that's too long to show whole starts, so its match shows: at its start if the
    /// match fits there, and otherwise after "…", far enough along to show the match's end.
    /// - Parameters:
    ///   - characters: The item's characters
    ///   - match: The characters to show
    ///   - width: How many cells there are for the item, besides the space before it
    /// - Returns: The index of the first character to show
    private static func firstShownCharacter(of characters: [Character], showing match: Range<Int>, inWidth width: Int) -> Int {
        guard match.lowerBound > 0, !match.isEmpty else { return 0 }
        let cells = characters.map { StyledText(String($0)).width }
        // An item cut short ends in "…", so there's room for one cell less of it.
        guard cells.reduce(0, +) > width, cells[..<match.upperBound].reduce(0, +) > width - 1 else { return 0 }
        // Walk back from the match's end while there's room, leaving room for "…" at each end, and
        // at least the first character dropped to make room for the one at the start.
        var start = match.upperBound
        var used = 0
        while start > 1, used + cells[start - 1] <= width - 2 {
            start -= 1
            used += cells[start]
        }
        return min(start, match.lowerBound)
    }

    // MARK: Status line

    private func statusLine(_ status: ConsoleStatus,
                            scrollOffset: Int,
                            newLinesBelow: Int,
                            popupHints: String?,
                            width: Int) -> StyledText {
        var row = if !status.isConnected {
            StyledText("○ Disconnected", style: TextStyle(foreground: .red))
        } else if status.isWaiting {
            StyledText("◌ Waiting for a result", style: TextStyle(foreground: .yellow))
        } else {
            StyledText("● Connected", style: TextStyle(foreground: .green))
        }
        row.append("  ")
        if let message = status.message {
            row.append(message, style: TextStyle(foreground: .yellow))
        } else if scrollOffset > 0 {
            var text = "Scrolled back"
            if newLinesBelow > 0 {
                text += " · \(newLinesBelow) new line\(newLinesBelow == 1 ? "" : "s") below"
            }
            row.append(text + " · " + Self.scrolledHints, style: TextStyle(foreground: .yellow))
        } else if let popupHints {
            row.append(popupHints, style: .secondary)
        } else {
            row.append(Self.hints, style: .secondary)
        }
        return row.truncated(toWidth: width)
    }
}
