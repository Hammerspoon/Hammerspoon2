//
//  HS2TerminalTests.swift
//  Hammerspoon 2Tests
//
//  hs2's interactive console draws itself (hs2/Terminal/). Its pure parts are compiled into this
//  test target too, so they're tested here without a terminal: decoding keys, editing the input
//  line, wrapping text, thumbnails, laying out the screen, and the escape sequences that draw it.
//

import CoreGraphics
import Foundation
import ImageIO
import Testing

// MARK: - Helpers

private nonisolated let esc = "\u{1B}"

/// Draws an image and returns it as PNG.
/// - Parameters:
///   - width: Its width, in pixels
///   - height: Its height, in pixels
///   - draw: Draws it; the context's origin is at the bottom left
private func makePNG(width: Int, height: Int, draw: (CGContext) -> Void) throws -> [UInt8] {
    let context = try #require(CGContext(data: nil,
                                         width: width,
                                         height: height,
                                         bitsPerComponent: 8,
                                         bytesPerRow: 0,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    draw(context)
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return [UInt8](data as Data)
}

/// A square PNG, red on top and blue below.
private func redOverBluePNG(size: Int = 32) throws -> [UInt8] {
    try makePNG(width: size, height: size) { context in
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size / 2))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: size / 2, width: size, height: size / 2))
    }
}

private func line(_ id: Int, _ kind: ConsoleLine.Kind = .result, _ text: String, thumbnail: TerminalThumbnail? = nil) -> ConsoleLine {
    ConsoleLine(id: id, kind: kind, text: text, thumbnail: thumbnail)
}

@Suite("hs2's interactive console")
struct HS2TerminalTests {

    // MARK: - Keys

    @Suite("Decoding keys")
    struct KeyDecoding {
        private func decode(_ text: String) -> [TerminalKeyEvent] {
            var decoder = TerminalKeyDecoder()
            return decoder.decode(Array(text.utf8))
        }

        @Test("Typed characters arrive as text, however many there are")
        func typedText() {
            #expect(decode("hs.é😀") == [TerminalKeyEvent(.text("hs.é😀"))])
        }

        @Test("Control characters are keys", arguments: [
            ("\r", TerminalKey.enter),
            ("\n", .enter),
            ("\t", .tab),
            ("\u{7F}", .backspace),
            ("\u{01}", .control("a")),
            ("\u{04}", .control("d")),
            ("\u{0C}", .control("l")),
        ])
        func controlCharacters(input: String, key: TerminalKey) {
            #expect(decode(input) == [TerminalKeyEvent(key)])
        }

        @Test("Escape sequences are keys, with their modifiers", arguments: [
            ("\(esc)[A", TerminalKeyEvent(.up)),
            ("\(esc)OB", TerminalKeyEvent(.down)),
            ("\(esc)[1;3D", TerminalKeyEvent(.left, modifiers: .option)),
            ("\(esc)[1;5C", TerminalKeyEvent(.right, modifiers: .control)),
            ("\(esc)[1;2A", TerminalKeyEvent(.up, modifiers: .shift)),
            ("\(esc)[H", TerminalKeyEvent(.home)),
            ("\(esc)[4~", TerminalKeyEvent(.end)),
            ("\(esc)[3~", TerminalKeyEvent(.delete)),
            ("\(esc)[5~", TerminalKeyEvent(.pageUp)),
            ("\(esc)[6~", TerminalKeyEvent(.pageDown)),
            ("\(esc)[Z", TerminalKeyEvent(.backTab)),
            ("\(esc)b", TerminalKeyEvent(.text("b"), modifiers: .option)),
            ("\(esc)\u{7F}", TerminalKeyEvent(.backspace, modifiers: .option)),
        ])
        func escapeSequences(input: String, event: TerminalKeyEvent) {
            #expect(decode(input) == [event])
        }

        @Test("Keys split across reads wait for the rest of their bytes")
        func splitAcrossReads() {
            var decoder = TerminalKeyDecoder()
            #expect(decoder.decode(Array("x\(esc)[1;".utf8)) == [TerminalKeyEvent(.text("x"))])
            #expect(decoder.decode(Array("3D".utf8)) == [TerminalKeyEvent(.left, modifiers: .option)])

            let bytes = Array("é".utf8)
            #expect(decoder.decode(bytes[..<1]).isEmpty)
            #expect(decoder.decode(bytes[1...]) == [TerminalKeyEvent(.text("é"))])
        }

        @Test("A key that can't be part of an escape sequence ends one that was never finished")
        func unfinishedSequence() {
            var decoder = TerminalKeyDecoder()
            #expect(decoder.decode(Array("\(esc)[1;\u{3}a".utf8)) == [
                TerminalKeyEvent(.control("c")), TerminalKeyEvent(.text("a")),
            ])
            #expect(decoder.decode(Array("\(esc)O\u{3}a".utf8)) == [
                TerminalKeyEvent(.control("c")), TerminalKeyEvent(.text("a")),
            ])
        }

        @Test("A lone escape is the Escape key once nothing follows it")
        func loneEscape() {
            var decoder = TerminalKeyDecoder()
            #expect(decoder.decode([0x1B]).isEmpty)
            #expect(decoder.hasPendingEscape)
            #expect(decoder.flushPendingEscape() == [TerminalKeyEvent(.escape)])
            #expect(!decoder.hasPendingEscape)
            #expect(decoder.flushPendingEscape().isEmpty)
        }

        @Test("A bracketed paste arrives whole, even split across reads")
        func bracketedPaste() {
            var decoder = TerminalKeyDecoder()
            #expect(decoder.decode(Array("\(esc)[200~let a = 1;\nhs.".utf8)).isEmpty)
            // The end marker is split, so it mustn't end up in the paste.
            #expect(decoder.decode(Array("alert(a)\(esc)[20".utf8)).isEmpty)
            #expect(decoder.decode(Array("1~x".utf8)) == [
                TerminalKeyEvent(.paste("let a = 1;\nhs.alert(a)")),
                TerminalKeyEvent(.text("x")),
            ])
        }

        @Test("An escape byte in a paste waits for the rest of the end marker, rather than being the Escape key")
        func escapeInPaste() {
            var decoder = TerminalKeyDecoder()
            #expect(decoder.decode(Array("\(esc)[200~".utf8)).isEmpty)
            #expect(decoder.decode([0x1B]).isEmpty)
            #expect(!decoder.hasPendingEscape)
            #expect(decoder.flushPendingEscape().isEmpty)
            #expect(decoder.decode(Array("[201~x".utf8)) == [
                TerminalKeyEvent(.paste("")),
                TerminalKeyEvent(.text("x")),
            ])
        }

        @Test("The scroll wheel scrolls, and other mouse reports are ignored")
        func mouse() {
            #expect(decode("\(esc)[<64;10;5M") == [TerminalKeyEvent(.scrollUp)])
            #expect(decode("\(esc)[<65;10;5M") == [TerminalKeyEvent(.scrollDown)])
            // With Option held
            #expect(decode("\(esc)[<73;10;5M") == [TerminalKeyEvent(.scrollDown)])
            // Sideways
            #expect(decode("\(esc)[<66;10;5M\(esc)[<67;10;5M").isEmpty)
            #expect(decode("\(esc)[<0;10;5M\(esc)[<0;10;5m").isEmpty)
        }
    }

    // MARK: - Line editing

    @Suite("Editing the input line")
    struct LineEditing {
        @Test("Typing inserts at the cursor")
        func typing() {
            var editor = LineEditor(text: "hs.alert")
            editor.moveToStart()
            editor.insert("x = ")
            #expect(editor.text == "x = hs.alert")
            #expect(editor.cursor == 4)
        }

        @Test("Characters typed separately that make one, like a letter and its accent, are one character")
        func combiningCharacters() {
            var editor = LineEditor(text: "x")
            editor.moveToStart()
            editor.insert("e")
            editor.insert("\u{301}")
            #expect(editor.text == "e\u{301}x")
            #expect(editor.characters.count == 2)
            #expect(editor.cursor == 1)
            // The same as if it had been typed in one go
            var typedTogether = LineEditor(text: "e\u{301}x")
            typedTogether.moveToStart()
            typedTogether.moveRight()
            #expect(editor == typedTogether)
        }

        @Test("Deleting what's between two characters that make one joins them")
        func deletingJoinsCharacters() {
            var editor = LineEditor(text: "a\rx\nb")
            editor.moveToStart()
            (0..<3).forEach { _ in editor.moveRight() }
            editor.deleteBackward()
            #expect(editor.characters == ["a", "\r\n", "b"])
            #expect(editor.cursor == 2)
        }

        @Test("Typing over a selection between two characters that would make one puts the text between them")
        func replacingBetweenJoiningCharacters() {
            var editor = LineEditor(text: "a\rx\nb", selection: 2..<3)
            editor.insert("Y")
            #expect(editor.text == "a\rY\nb")
            #expect(editor.cursor == 3)
        }

        @Test("A selection, like a completed method's first parameter, is replaced by typing")
        func selectionIsReplaced() {
            var editor = LineEditor(text: "hs.alert.show(message)", selection: 14..<21)
            #expect(editor.cursor == 21)
            editor.insert("'hi'")
            #expect(editor.text == "hs.alert.show('hi')")
            #expect(editor.selection == nil)
            #expect(editor.cursor == 18)
        }

        @Test("Moving the cursor leaves the selection at its start or end")
        func movingLeavesSelection() {
            var editor = LineEditor(text: "f(a, b)", selection: 2..<3)
            editor.moveLeft()
            #expect(editor.cursor == 2)
            #expect(editor.selection == nil)

            editor = LineEditor(text: "f(a, b)", selection: 2..<3)
            editor.deleteBackward()
            #expect(editor.text == "f(, b)")
        }

        @Test("An out of range selection is ignored")
        func invalidSelection() {
            let editor = LineEditor(text: "abc", selection: 1..<9)
            #expect(editor.selection == nil)
            #expect(editor.cursor == 3)
        }

        @Test("Words are JavaScript identifiers")
        func words() {
            var editor = LineEditor(text: "hs.screen.main().frame")
            editor.moveWordLeft()
            #expect(editor.cursor == 17)
            editor.moveWordLeft()
            #expect(editor.cursor == 10)
            editor.moveWordRight()
            #expect(editor.cursor == 14)
            editor.moveToEnd()
            editor.deleteWordBackward()
            #expect(editor.text == "hs.screen.main().")
            editor.moveToStart()
            editor.deleteWordForward()
            #expect(editor.text == ".screen.main().")
        }

        @Test("^K and ^U delete to the end and the start")
        func killing() {
            var editor = LineEditor(text: "one two")
            editor.moveWordLeft()
            editor.deleteToEnd()
            #expect(editor.text == "one ")
            editor.moveLeft()
            editor.deleteToStart()
            #expect(editor.text == " ")
            #expect(editor.cursor == 0)
        }

        @Test("Backspace and Delete do nothing at the ends")
        func edges() {
            var editor = LineEditor(text: "a")
            editor.deleteForward()
            #expect(editor.text == "a")
            editor.moveToStart()
            editor.deleteBackward()
            #expect(editor.text == "a")
        }
    }

    // MARK: - Text

    @Suite("Styled text")
    struct Text {
        @Test("Wide characters take two cells", arguments: [
            ("a", 1), ("é", 1), ("語", 2), ("😀", 2), ("❤️", 2), ("한", 2),
        ])
        func widths(text: String, width: Int) {
            #expect(StyledText(text).width == width)
        }

        @Test("Styles are drawn with SGR sequences, ending in the default style")
        func rendering() {
            var text = StyledText("[INFO] ", style: TextStyle(foreground: .blue, bold: true))
            text.append("hi")
            #expect(text.rendered == "\(esc)[0;1;94m[INFO] \(esc)[0mhi\(esc)[0m")
            #expect(StyledText("x", style: TextStyle(foreground: .rgb(1, 2, 3), background: .palette(9))).rendered
                    == "\(esc)[0;38;2;1;2;3;48;5;9mx\(esc)[0m")
            #expect(StyledText().rendered.isEmpty)
        }

        @Test("Control characters can't reach the terminal")
        func controlCharacters() {
            let text = StyledText("a\(esc)[2Jb\tc\u{07}\u{9B}")
            #expect(text.plainText == "a\u{FFFD}[2Jb    c\u{FFFD}\u{FFFD}")
            #expect(!text.rendered.contains("\(esc)[2J"))
        }

        @Test("Wrapping breaks after spaces, and within words that don't fit")
        func wrapping() {
            let lines = StyledText("the quick brown fox").wrapped(toWidth: 10).map(\.plainText)
            #expect(lines == ["the quick", "brown fox"])
            #expect(StyledText("abcdefghij").wrapped(toWidth: 4).map(\.plainText) == ["abcd", "efgh", "ij"])
            #expect(StyledText("語語語").wrapped(toWidth: 5).map(\.plainText) == ["語語", "語"])
        }

        @Test("Wrapping breaks at newlines, without a blank line for a trailing one")
        func newlines() {
            #expect(StyledText("{\n  a: 1\n}\n").wrapped(toWidth: 20).map(\.plainText) == ["{", "  a: 1", "}"])
            #expect(StyledText("a\n\nb").wrapped(toWidth: 20).map(\.plainText) == ["a", "", "b"])
            #expect(StyledText().wrapped(toWidth: 20).map(\.plainText) == [""])
        }

        @Test("Wrapped lines can hang under a label, keeping their styles")
        func hangingIndent() {
            let label = TextStyle(foreground: .red, bold: true)
            let text = StyledText("[ERR] ", style: label) + StyledText("one two three")
            let lines = text.wrapped(toWidth: 12, indent: 6)
            #expect(lines.map(\.plainText) == ["[ERR] one", "      two", "      three"])
            #expect(lines[0].runs.first?.style == label)
        }

        @Test("What's left after breaking at a space is broken again when the indent makes it too long", arguments: [
            ("[INFO   ] abcdefghijklmnopqrstuvwxy", ["[INFO   ]", "          abcdefghijklmnopqrst", "          uvwxy"]),
            ("a bcdefghijklmnopqrstuvwxyzABCDEFGHI", ["a", "          bcdefghijklmnopqrstu", "          vwxyzABCDEFGHI"]),
        ])
        func hangingIndentWithLongWords(text: String, lines: [String]) {
            #expect(StyledText(text).wrapped(toWidth: 30, indent: 10).map(\.plainText) == lines)
        }

        @Test("Truncating stops before a character that doesn't fit")
        func truncating() {
            #expect(StyledText("ab語").truncated(toWidth: 3).plainText == "ab")
            #expect(StyledText("abc").truncated(toWidth: 9).plainText == "abc")
        }

        @Test("Overlaying replaces the cells covered, padding short text and splitting wide characters")
        func overlaying() {
            let bold = TextStyle(bold: true)
            let base = StyledText("abcdefgh", style: bold)
            let overlaid = base.overlaying(StyledText("XY"), atColumn: 3)
            #expect(overlaid.plainText == "abcXYfgh")
            #expect(overlaid.runs.map(\.style) == [bold, .plain, bold])

            #expect(StyledText("ab").overlaying(StyledText("X"), atColumn: 4).plainText == "ab  X")
            // A wide character is two cells, so one partly covered leaves a space for its other half.
            #expect(StyledText("語語語").overlaying(StyledText("X"), atColumn: 1).plainText == " X語語")
            #expect(StyledText("語語").overlaying(StyledText("X"), atColumn: 0).plainText == "X 語")
        }
    }

    // MARK: - Thumbnails

    @Suite("Thumbnails")
    struct Thumbnails {
        @Test("Thumbnails fit in 16x8 cells, keeping their shape", arguments: [
            (32, 32, 16, 8),
            (100, 10, 16, 1),
            (10, 100, 2, 8),
            (64, 16, 16, 2),
        ])
        func cellSize(width: Int, height: Int, columns: Int, rows: Int) {
            let size = TerminalThumbnail.cellSize(pixelWidth: width, pixelHeight: height)
            #expect(size.columns == columns)
            #expect(size.rows == rows)
        }

        @Test("Half blocks draw two pixels to a cell, top over bottom")
        func halfBlocks() throws {
            let thumbnail = try #require(TerminalThumbnail(png: try redOverBluePNG(), id: 1))
            let rows = thumbnail.halfBlocks(colorDepth: .trueColor)
            #expect(rows.count == 8)
            #expect(rows.allSatisfy { $0.width == 16 })
            #expect(rows[0].plainText == String(repeating: "▀", count: 16))
            let topStyle = try #require(rows[0].runs.first?.style)
            #expect(topStyle.foreground == .rgb(255, 0, 0))
            #expect(topStyle.background == .rgb(255, 0, 0))
            #expect(rows[7].runs.first?.style.foreground == .rgb(0, 0, 255))
            // In 256 colours, the cube's pure red and blue.
            #expect(thumbnail.halfBlocks(colorDepth: .palette256)[0].runs.first?.style.foreground == .palette(196))
        }

        @Test("Transparent pixels show the terminal's background")
        func transparency() throws {
            let png = try makePNG(width: 16, height: 16) { context in
                // Only the bottom half of the bottom row of cells is filled.
                context.setFillColor(red: 0, green: 1, blue: 0, alpha: 1)
                context.fill(CGRect(x: 0, y: 0, width: 16, height: 1))
            }
            let thumbnail = try #require(TerminalThumbnail(png: png, id: 1))
            let rows = thumbnail.halfBlocks(colorDepth: .trueColor)
            #expect(rows[0].plainText == String(repeating: " ", count: 16))
            #expect(rows[7].plainText == String(repeating: "▄", count: 16))
            #expect(rows[7].runs.first?.style.background == nil)
        }

        @Test("Something that isn't an image has no thumbnail")
        func notAnImage() {
            #expect(TerminalThumbnail(png: Array("not a png".utf8), id: 1) == nil)
        }

        @Test("The nearest 256-colour palette entry is from the cube or the greys", arguments: [
            (UInt8(255), UInt8(0), UInt8(0), UInt8(196)),
            (0, 0, 0, 16),
            (255, 255, 255, 231),
            (128, 128, 128, 244),
            (0, 95, 255, 27),
        ])
        func paletteColors(red: UInt8, green: UInt8, blue: UInt8, index: UInt8) {
            #expect(TerminalColorDepth.nearestPaletteIndex(red: red, green: green, blue: blue) == index)
        }

        @Test("Kitty's protocol gets the PNG in chunks, then places it by ID")
        func kitty() throws {
            // Noise doesn't compress, so it takes more than one chunk.
            var generator = SystemRandomNumberGenerator()
            let png = try makePNG(width: 64, height: 64) { context in
                for x in 0..<64 {
                    for y in 0..<64 {
                        context.setFillColor(red: .random(in: 0...1, using: &generator), green: .random(in: 0...1, using: &generator),
                                             blue: .random(in: 0...1, using: &generator), alpha: 1)
                        context.fill(CGRect(x: x, y: y, width: 1, height: 1))
                    }
                }
            }
            let thumbnail = try #require(TerminalThumbnail(png: png, id: 7))
            let chunks = thumbnail.kittyTransmission.components(separatedBy: "\(esc)\\").filter { !$0.isEmpty }
            #expect(chunks.count > 1)
            #expect(chunks.first?.hasPrefix("\(esc)_Ga=t,f=100,i=7,q=2,m=1;") == true)
            #expect(chunks.last?.hasPrefix("\(esc)_Gm=0,q=2;") == true)
            let encoded = chunks.map { $0.split(separator: ";", maxSplits: 1)[1] }.joined()
            #expect(Data(base64Encoded: encoded) == Data(png))

            #expect(thumbnail.kittyPlacement(visibleRows: 0..<8) == "\(esc)_Ga=p,i=7,p=1,c=16,r=8,C=1,q=2\(esc)\\")
            // Partly scrolled off the top: only the pixels behind the rows still showing.
            #expect(thumbnail.kittyPlacement(visibleRows: 6..<8) == "\(esc)_Ga=p,i=7,p=1,c=16,r=2,C=1,q=2,x=0,y=48,w=64,h=16\(esc)\\")
        }

        @Test("iTerm2's protocol gets the PNG inline, cropped to the rows showing")
        func iTerm() throws {
            let png = try redOverBluePNG()
            let thumbnail = try #require(TerminalThumbnail(png: png, id: 1))
            let whole = thumbnail.iTermImage(visibleRows: 0..<8)
            #expect(whole == "\(esc)]1337;File=inline=1;size=\(png.count);width=16;height=8;preserveAspectRatio=0:\(Data(png).base64EncodedString())\u{07}")

            let bottom = thumbnail.iTermImage(visibleRows: 4..<8)
            let encoded = try #require(bottom.split(separator: ":").last?.dropLast())
            let cropped = try #require(Data(base64Encoded: String(encoded)))
            let image = try #require(CGImageSourceCreateWithData(cropped as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
            #expect(image.width == 32)
            #expect(image.height == 16)
            // Only the blue half is left.
            let bottomRows = try #require(TerminalThumbnail(png: [UInt8](cropped), id: 2)).halfBlocks(colorDepth: .trueColor)
            #expect(bottomRows.allSatisfy { $0.runs.first?.style.foreground == .rgb(0, 0, 255) })
        }

        @Test("Image protocols are chosen from the terminal's environment", arguments: [
            (["TERM": "xterm-kitty"], TerminalGraphics.kitty),
            (["TERM_PROGRAM": "ghostty"], .kitty),
            (["TERM_PROGRAM": "iTerm.app"], .iTerm2),
            (["TERM_PROGRAM": "WezTerm"], .iTerm2),
            (["TERM_PROGRAM": "Apple_Terminal"], .halfBlocks),
            (["TERM_PROGRAM": "iTerm.app", "TMUX": "/tmp/tmux"], .halfBlocks),
            ([:], .halfBlocks),
        ])
        func graphicsDetection(environment: [String: String], graphics: TerminalGraphics) {
            #expect(TerminalGraphics.detect(environment: environment) == graphics)
        }

        @Test("Colour depth is chosen from the terminal's environment", arguments: [
            (["COLORTERM": "truecolor"], TerminalColorDepth.trueColor),
            (["TERM_PROGRAM": "iTerm.app"], .trueColor),
            (["TERM_PROGRAM": "Apple_Terminal"], .palette256),
            ([:], .palette256),
        ])
        func colorDepthDetection(environment: [String: String], depth: TerminalColorDepth) {
            #expect(TerminalColorDepth.detect(environment: environment) == depth)
        }
    }

    // MARK: - Layout

    @Suite("Laying out the screen")
    struct Layout {
        private let layout = ConsoleLayout(graphics: .halfBlocks, colorDepth: .trueColor)

        private func frame(_ lines: [ConsoleLine],
                           layout: ConsoleLayout? = nil,
                           editor: LineEditor = LineEditor(),
                           prompt: String = ConsoleLayout.prompt,
                           placeholder: String = ConsoleLayout.placeholder,
                           status: ConsoleStatus = ConsoleStatus(),
                           scrollOffset: Int = 0,
                           newLinesBelow: Int = 0,
                           popup: ConsolePopup? = nil,
                           width: Int = 40,
                           height: Int = 8) -> ConsoleFrame {
            (layout ?? self.layout).frame(lines: lines, editor: editor, prompt: prompt, placeholder: placeholder,
                                          status: status, scrollOffset: scrollOffset,
                                          newLinesBelow: newLinesBelow, popup: popup, width: width, height: height)
        }

        @Test("Output starts at the top, above a divider, the input line and the status line")
        func shortOutput() {
            let frame = frame([line(1, .notice, "Connected"), line(2, .result, "42")])
            #expect(frame.rows.count == 8)
            #expect(frame.rows[0..<7].map(\.plainText) == [
                "Connected", "42", "", "", "",
                String(repeating: "─", count: 40),
                "hs2> JavaScript",
            ])
            // The hints are cut short to fit.
            #expect(frame.rows[7].plainText.hasPrefix("● Connected  Tab completes · ↑↓ ^R"))
            #expect(frame.rows[7].width <= 40)
            #expect(frame.cursor == (6, 5))
        }

        @Test("Long output shows its end, and scrolling back shows earlier rows")
        func scrolling() {
            let lines = (1...10).map { line($0, .result, "line \($0)") }
            let bottom = frame(lines)
            #expect(bottom.rows[0..<5].map(\.plainText) == ["line 6", "line 7", "line 8", "line 9", "line 10"])

            let scrolled = frame(lines, scrollOffset: 3, newLinesBelow: 2, width: 80)
            #expect(scrolled.rows[0..<5].map(\.plainText) == ["line 3", "line 4", "line 5", "line 6", "line 7"])
            #expect(scrolled.rows[7].plainText.contains("Scrolled back · 2 new lines below"))

            // Scrolling can't go past the first row.
            #expect(frame(lines, scrollOffset: 99).rows[0].plainText == "line 1")
        }

        @Test("The status line shows the connection and messages")
        func status() {
            let disconnected = frame([], status: ConsoleStatus(isConnected: false, message: "Press ^C again to quit"))
            #expect(disconnected.rows[7].plainText == "○ Disconnected  Press ^C again to quit")
            let waiting = frame([], status: ConsoleStatus(isWaiting: true))
            #expect(waiting.rows[7].plainText.hasPrefix("◌ Waiting for a result"))
        }

        @Test("Log lines wrap under their label")
        func logLines() {
            let log = line(1, .log(label: "INFO   ", color: .blue), "hello there, this is a long message")
            let rows = frame([log], width: 30).rows.map(\.plainText)
            #expect(rows[0] == "[INFO   ] hello there, this is")
            #expect(rows[1] == "          a long message")
        }

        @Test("The input line scrolls across to keep the cursor in view")
        func inputScrolling() {
            let layout = ConsoleLayout(graphics: .halfBlocks, colorDepth: .trueColor)
            var editor = LineEditor(text: "abcdefghijklmnopqrstuvwxyz")
            var input = frame([], layout: layout, editor: editor, width: 15)
            #expect(input.rows[6].plainText == "hs2> rstuvwxyz")
            #expect(input.cursor == (6, 14))

            editor.moveToStart()
            input = frame([], layout: layout, editor: editor, width: 15)
            #expect(input.rows[6].plainText == "hs2> abcdefghij")
            #expect(input.cursor == (6, 5))
        }

        @Test("Tabs count as the spaces they're shown as, even partly scrolled out of view")
        func inputTabs() {
            let layout = ConsoleLayout(graphics: .halfBlocks, colorDepth: .trueColor)
            var input = frame([], layout: layout, editor: LineEditor(text: "\tab"), width: 15)
            #expect(input.rows[6].plainText == "hs2>     ab")
            #expect(input.cursor == (6, 11))

            input = frame([], layout: layout, editor: LineEditor(text: "\tabcdefgh"), width: 15)
            #expect(input.rows[6].plainText == "hs2>  abcdefgh")
            #expect(input.cursor == (6, 14))
        }

        @Test("The selection is drawn inverted, and newlines as ⏎")
        func inputSelection() {
            let editor = LineEditor(text: "f(a)\ng()", selection: 2..<3)
            let input = frame([], editor: editor).rows[6]
            #expect(input.plainText == "hs2> f(a)⏎g()")
            #expect(input.runs.contains { $0.text == "a" && $0.style.isInverse })
        }

        @Test("Thumbnails are half blocks, or blank rows with images placed over them")
        func thumbnails() throws {
            let png = try redOverBluePNG()
            let thumbnail = try #require(TerminalThumbnail(png: png, id: 2))
            let lines = [line(1, .result, "<HSImage: 32x32>", thumbnail: thumbnail)]

            let blocks = frame(lines, height: 12)
            #expect(blocks.rows[1].plainText == String(repeating: "▀", count: 16))
            #expect(blocks.images.isEmpty)

            let kitty = ConsoleLayout(graphics: .kitty, colorDepth: .trueColor)
            let placed = frame(lines, layout: kitty, height: 12)
            #expect(placed.rows[1].plainText.isEmpty)
            #expect(placed.images == [ImagePlacement(thumbnail: thumbnail, screenRow: 1, visibleRows: 0..<8)])

            // Scrolled so the image is cut off at the top: only its last rows are placed.
            let cut = frame(lines + (3...8).map { line($0, .result, "\($0)") }, layout: kitty, height: 12)
            #expect(cut.images == [ImagePlacement(thumbnail: thumbnail, screenRow: 0, visibleRows: 5..<8)])
        }

        @Test("Thumbnails are cut short on a screen narrower than they are")
        func narrowThumbnails() throws {
            let thumbnail = try #require(TerminalThumbnail(png: try redOverBluePNG(), id: 2))
            let rows = frame([line(1, .result, "img", thumbnail: thumbnail)], width: 10, height: 12).rows
            #expect(rows[1].plainText == String(repeating: "▀", count: 10))
        }

        @Test("A popup still shows when what it lines up under is scrolled out of view")
        func popupWithHiddenAnchor() {
            let layout = ConsoleLayout(graphics: .halfBlocks, colorDepth: .trueColor)
            let popup = ConsolePopup(items: ["aLongName1", "aLongName2"], highlighted: 0, anchor: 0, matchLength: 9)
            let rows = frame([], layout: layout, editor: LineEditor(text: "aLongName"), popup: popup, width: 14).rows
            #expect(rows[0..<5].map(\.plainText).contains("│ aLongName1 │"))
        }

        @Test("A popup is drawn over the bottom of the output, its items lined up under the input's anchor")
        func popup() {
            let lines = (1...6).map { line($0, .result, "output line \($0)") }
            let popup = ConsolePopup(items: ["all()", "find(hint)", "primary()"], highlighted: 1, anchor: 10, matchLength: 1)
            let editor = LineEditor(text: "hs.screen.f")
            let frame = frame(lines, editor: editor, popup: popup, width: 40, height: 10)
            let rows = frame.rows.map(\.plainText)
            // The items' text starts in column 15, under the "f" after "hs2> hs.screen.".
            #expect(rows[0..<7] == [
                "output line 1",
                "output line 2",
                "output line 3┌────────────┐",
                "output line 4│ all()      │",
                "output line 5│ find(hint) │",
                "output line 6│ primary()  │",
                "             └────────────┘",
            ])
            // The highlighted item is inverted, and what's been typed is bold.
            #expect(frame.rows[4].runs.contains { $0.text == "f" && $0.style.isBold && $0.style.isInverse })
            #expect(frame.rows[4].runs.contains { $0.text == "ind(hint) " && $0.style.isInverse })
            #expect(frame.rows[3].runs.contains { $0.text == "a" && $0.style.isBold && !$0.style.isInverse })
            #expect(rows[9].contains("Tab or ↑↓ chooses"))
            // The cursor stays in the input line.
            #expect(frame.cursor == (8, 16))
        }

        @Test("A popup with more items than fit scrolls to the highlighted one, and says where it is")
        func longPopup() {
            let layout = ConsoleLayout(graphics: .halfBlocks, colorDepth: .trueColor)
            let items = (1...20).map { "item\($0)" }
            let editor = LineEditor(text: "x")
            var popup = ConsolePopup(items: items, highlighted: 0, anchor: 0, matchLength: 0)
            var rows = frame([], layout: layout, editor: editor, popup: popup, width: 40, height: 10).rows.map(\.plainText)
            // Seven output rows: two borders and five items.
            #expect(rows[1].contains("│ item1 "))
            #expect(rows[6] == "   └─ 1/20 ─┘")

            popup.highlighted = 12
            rows = frame([], layout: layout, editor: editor, popup: popup, width: 40, height: 10).rows.map(\.plainText)
            #expect(rows[1].contains("│ item9 "))
            #expect(rows[5].contains("│ item13"))

            // Moving back up only scrolls once the highlight reaches the top.
            popup.highlighted = 10
            rows = frame([], layout: layout, editor: editor, popup: popup, width: 40, height: 10).rows.map(\.plainText)
            #expect(rows[1].contains("│ item9 "))
        }

        @Test("A popup's matches can be anywhere in its items, and long items are cut so the match shows")
        func popupMatches() {
            let popup = ConsolePopup(items: ["let a = 1; hs.alert('hello')", "a hello"],
                                     highlighted: 0,
                                     anchor: 0,
                                     matches: [21..<26, 2..<7],
                                     hints: "Hints")
            let frame = frame([], popup: popup, width: 20, height: 10)
            let rows = frame.rows.map(\.plainText)
            #expect(rows.contains("│ …s.alert('hello… │"))
            #expect(rows.contains("│ a hello          │"))
            #expect(frame.rows.contains { $0.runs.contains { $0.text == "hello" && $0.style.isBold && $0.style.isInverse } })
            #expect(frame.rows.contains { $0.runs.contains { $0.text == "hello" && $0.style.isBold && !$0.style.isInverse } })
            #expect(rows[9].hasSuffix("Hints"))
        }

        @Test("A long item with its match near the end is cut to show the match without measuring it over and over")
        func popupLongItem() {
            let item = String(repeating: "x", count: 20_000) + "needle"
            let popup = ConsolePopup(items: [item], highlighted: 0, anchor: 0,
                                     matches: [20_000..<20_006], hints: "Hints")
            let rows = frame([], popup: popup, width: 20, height: 10).rows.map(\.plainText)
            #expect(rows.contains("│ …xxxxxxxxneedle  │"))
        }

        @Test("The input line can have another prompt and placeholder")
        func otherPrompt() {
            let empty = frame([], prompt: "bck-i-search> ", placeholder: "Search history", width: 40)
            #expect(empty.rows[6].plainText == "bck-i-search> Search history")
            #expect(empty.cursor == (6, 14))
            let typed = frame([], editor: LineEditor(text: "al"), prompt: "bck-i-search> ", width: 40)
            #expect(typed.rows[6].plainText == "bck-i-search> al")
            #expect(typed.cursor == (6, 16))
        }

        @Test("Images beneath a popup stop above it")
        func popupOverImages() throws {
            let thumbnail = try #require(TerminalThumbnail(png: try redOverBluePNG(), id: 2))
            let kitty = ConsoleLayout(graphics: .kitty, colorDepth: .trueColor)
            let lines = [line(1, .result, "img", thumbnail: thumbnail)]
            let popup = ConsolePopup(items: ["a", "b"], highlighted: 0, anchor: 0, matchLength: 0)
            let placed = frame(lines, layout: kitty, editor: LineEditor(text: "x"), popup: popup, height: 13)
            // Ten output rows; the popup takes the last four, leaving the image's first five.
            #expect(placed.images == [ImagePlacement(thumbnail: thumbnail, screenRow: 1, visibleRows: 0..<5)])
        }

        @Test("A screen too short for everything keeps the input line")
        func tinyScreen() {
            let frame = frame([line(1, .result, "x")], height: 1)
            #expect(frame.rows.map(\.plainText) == ["hs2> JavaScript"])
            #expect(frame.cursor == (0, 5))
        }
    }

    // MARK: - Drawing

    @Suite("Drawing frames")
    struct Drawing {
        private func frame(_ lines: [ConsoleLine], graphics: TerminalGraphics = .halfBlocks) -> ConsoleFrame {
            ConsoleLayout(graphics: graphics, colorDepth: .trueColor)
                .frame(lines: lines, editor: LineEditor(), status: ConsoleStatus(), scrollOffset: 0,
                       newLinesBelow: 0, width: 40, height: 14)
        }

        @Test("The first frame clears the screen, and later ones redraw only rows that changed")
        func redrawsChanges() {
            let renderer = TerminalRenderer(graphics: .halfBlocks)
            let first = renderer.render(frame([line(1, .result, "one")]), width: 40, height: 14)
            #expect(first.contains("\(esc)[2J"))
            #expect(first.contains("\(esc)[1;1H\(esc)[0mone\(esc)[0m\(esc)[K"))
            #expect(first.hasPrefix("\(esc)[?2026h"))
            #expect(first.hasSuffix("\(esc)[13;6H\(esc)[?25h\(esc)[?2026l"))

            let same = renderer.render(frame([line(1, .result, "one")]), width: 40, height: 14)
            // Nothing changed, so nothing is sent: even moving the cursor makes some terminals flicker.
            #expect(same.isEmpty)

            let more = renderer.render(frame([line(1, .result, "one"), line(2, .result, "two")]), width: 40, height: 14)
            #expect(!more.contains("one"))
            #expect(more.contains("\(esc)[2;1H\(esc)[0mtwo"))

            renderer.invalidate()
            #expect(renderer.render(frame([line(1, .result, "one")]), width: 40, height: 14).contains("one"))
        }

        @Test("A row filling the screen's width isn't erased after, which would take its last character")
        func fullWidthRows() {
            let renderer = TerminalRenderer(graphics: .halfBlocks)
            let wide = String(repeating: "x", count: 40)
            let output = renderer.render(frame([line(1, .result, wide)]), width: 40, height: 14)
            #expect(output.contains("\(esc)[1;1H\(esc)[0m\(wide)\(esc)[0m"))
            #expect(!output.contains("\(wide)\(esc)[0m\(esc)[K"))
        }

        @Test("Kitty images are sent once, placed by ID, and removed when they go")
        func kittyImages() throws {
            let thumbnail = try #require(TerminalThumbnail(png: try redOverBluePNG(), id: 3))
            let withImage = [line(1, .result, "img", thumbnail: thumbnail)]
            let renderer = TerminalRenderer(graphics: .kitty)

            let first = renderer.render(frame(withImage, graphics: .kitty), width: 40, height: 14)
            #expect(first.contains("a=t,f=100,i=3"))
            #expect(first.contains("\(esc)[2;1H" + thumbnail.kittyPlacement(visibleRows: 0..<8)))

            let same = renderer.render(frame(withImage, graphics: .kitty), width: 40, height: 14)
            #expect(!same.contains("\(esc)_G"))

            let gone = renderer.render(frame([], graphics: .kitty), width: 40, height: 14)
            #expect(gone.contains(thumbnail.kittyRemoval))
            #expect(!gone.contains("a=t"))
        }

        @Test("Kitty frees the images shown longest ago, and is sent them again if they come back")
        func kittyStorage() throws {
            let png = try redOverBluePNG()
            let renderer = TerminalRenderer(graphics: .kitty)
            func show(_ id: Int) throws -> String {
                let thumbnail = try #require(TerminalThumbnail(png: png, id: UInt32(id)))
                return renderer.render(frame([line(id, .result, "img", thumbnail: thumbnail)], graphics: .kitty),
                                       width: 40, height: 14)
            }
            for id in 1...TerminalRenderer.maxStoredImages {
                #expect(try !show(id).contains("d=I"))
            }
            // Showing the first again makes the second the one shown longest ago.
            #expect(try !show(1).contains("a=t"))
            #expect(try show(TerminalRenderer.maxStoredImages + 1).contains(TerminalRenderer.kittyFree(id: 2)))
            #expect(try !show(1).contains("a=t"))
            #expect(try show(2).contains("a=t,f=100,i=2,"))
        }

        @Test("Kitty images are sent again once the screen's been cleared, as the terminal may have forgotten them")
        func kittyClearedScreen() throws {
            let thumbnail = try #require(TerminalThumbnail(png: try redOverBluePNG(), id: 3))
            let frame = frame([line(1, .result, "img", thumbnail: thumbnail)], graphics: .kitty)
            let renderer = TerminalRenderer(graphics: .kitty)
            #expect(renderer.render(frame, width: 40, height: 14).contains("a=t,f=100,i=3"))
            // The window was resized
            #expect(renderer.render(frame, width: 41, height: 14).contains("a=t,f=100,i=3"))
            // hs2 was suspended and resumed
            renderer.invalidate()
            #expect(renderer.render(frame, width: 41, height: 14).contains("a=t,f=100,i=3"))
        }

        @Test("iTerm2 images are drawn again when their rows are")
        func iTermImages() throws {
            let thumbnail = try #require(TerminalThumbnail(png: try redOverBluePNG(), id: 4))
            let withImage = [line(1, .result, "img", thumbnail: thumbnail)]
            let renderer = TerminalRenderer(graphics: .iTerm2)

            #expect(renderer.render(frame(withImage, graphics: .iTerm2), width: 40, height: 14).contains("1337;File="))
            #expect(!renderer.render(frame(withImage, graphics: .iTerm2), width: 40, height: 14).contains("1337;File="))

            // A new line above moves the image down a row.
            let moved = renderer.render(frame([line(0, .result, "new")] + withImage, graphics: .iTerm2), width: 40, height: 14)
            #expect(moved.contains("\(esc)[3;1H\(esc)]1337;File="))
        }
    }
}
