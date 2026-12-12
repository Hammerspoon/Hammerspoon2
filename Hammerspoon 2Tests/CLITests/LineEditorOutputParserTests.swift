//
//  LineEditorOutputParserTests.swift
//  Hammerspoon 2Tests
//

import Foundation
import Testing

private let beginningOfLine = "\u{001B}[3000D\u{001B}[999D"
private let clearToBottom = "\u{001B}[0J"
private let endOfLine = "\n\u{001B}[0G"
private let prompt = "\u{001B}[94;1mhs2> \u{001B}[0m"
private let promptWidth = 5
private let promptData = Data(prompt.utf8)

private func makeFrame(buffer: String, hints: String = "", down: Int = 0, forward: Int = 5) -> Data {
    var text = beginningOfLine + prompt + buffer + (hints.isEmpty ? " " : hints) + clearToBottom
    text += beginningOfLine
    if down > 0 { text += "\u{001B}[\(down)B" }
    if forward > 0 { text += "\u{001B}[\(forward)C" }
    return Data(text.utf8)
}

private func framePart(_ frame: Data) -> Data {
    let range = frame.range(of: Data(clearToBottom.utf8))!
    return frame[..<range.upperBound]
}

private func cursorPart(_ frame: Data) -> Data {
    let range = frame.range(of: Data(clearToBottom.utf8))!
    return frame[range.upperBound...]
}

private func initialFrame() -> Data {
    var data = Data(beginningOfLine.utf8)
    data.append(promptData)
    data.append(Data(" ".utf8))
    data.append(Data(clearToBottom.utf8))
    return data
}

private func initialCursorTail() -> Data {
    Data((beginningOfLine + "\u{001B}[\(promptWidth)C").utf8)
}

/// A parser that has started a line edit and drawn the initial prompt.
private func parserAfterPrompt() -> LineEditorOutputParser {
    var parser = LineEditorOutputParser()
    parser.beginEditing(renderedPrompt: promptData, promptWidth: promptWidth)
    parser.consume(promptData)
    return parser
}

/// Unit tests for the parser that saves `LineReader`'s redraws for replay.
///
/// A pipe read can contain several redraws or stop in the middle of one. These tests feed
/// every possible split point through the parser, since a real pipe does not preserve the
/// line editor's write boundaries.
@Suite("hs2 line editor output parser tests")
struct LineEditorOutputParserTests {
    @Test("The initial prompt becomes a replayable frame")
    func initialPrompt() {
        let parser = parserAfterPrompt()
        #expect(parser.isEditing)
        #expect(parser.hasDrawnPrompt)
        #expect(parser.frame == initialFrame())
        #expect(parser.cursorTail == initialCursorTail())
    }

    @Test("The initial prompt can be split across reads")
    func initialPromptSplit() {
        for split in 0...promptData.count {
            var parser = LineEditorOutputParser()
            parser.beginEditing(renderedPrompt: promptData, promptWidth: promptWidth)

            parser.consume(Data(promptData.prefix(split)))
            if split < promptData.count {
                #expect(!parser.hasDrawnPrompt)
                #expect(parser.frame == nil)
            }

            parser.consume(Data(promptData.dropFirst(split)))
            #expect(parser.hasDrawnPrompt)
            #expect(parser.frame == initialFrame())
            #expect(parser.cursorTail == initialCursorTail())
        }
    }

    @Test("A combined read keeps only the last complete redraw")
    func combinedRedraws() {
        let first = makeFrame(buffer: "abc")
        let second = makeFrame(buffer: "abcd", down: 1, forward: 6)
        var parser = parserAfterPrompt()
        parser.consume(first + second)

        #expect(parser.frame == framePart(second))
        #expect(parser.cursorTail == cursorPart(second))
    }

    @Test("A redraw split at any byte is only saved once complete")
    func splitRedrawAtEveryByte() {
        let frame = makeFrame(buffer: "hs.i", hints: "\u{001B}[90mipc\u{001B}[0m", down: 1, forward: 9)

        for split in 0..<frame.count {
            var parser = parserAfterPrompt()
            parser.consume(Data(frame.prefix(split)))
            #expect(parser.frame == initialFrame())
            #expect(parser.cursorTail == initialCursorTail())

            parser.consume(Data(frame.dropFirst(split)))
            #expect(parser.frame == framePart(frame))
            #expect(parser.cursorTail == cursorPart(frame))
        }
    }

    @Test("A read split inside a combined pair of redraws keeps a complete redraw")
    func splitCombinedRedraws() {
        let first = makeFrame(buffer: "abc")
        let second = makeFrame(buffer: "abcd", down: 1, forward: 6)
        let combined = first + second

        for split in 1..<combined.count {
            var parser = parserAfterPrompt()
            parser.consume(Data(combined.prefix(split)))

            let saved = parser.frame
            #expect(saved == initialFrame() || saved == framePart(first))

            parser.consume(Data(combined.dropFirst(split)))
            #expect(parser.frame == framePart(second))
            #expect(parser.cursorTail == cursorPart(second))
        }
    }

    @Test("A cursor-only update is saved only once complete")
    func splitCursorOnlyUpdate() {
        let frame = makeFrame(buffer: "abc")
        let update = Data((beginningOfLine + "\u{001B}[2B" + "\u{001B}[7C").utf8)

        for split in 0..<update.count {
            var parser = parserAfterPrompt()
            parser.consume(frame)

            parser.consume(Data(update.prefix(split)))
            #expect(parser.frame == framePart(frame))
            #expect(parser.cursorTail == cursorPart(frame))

            parser.consume(Data(update.dropFirst(split)))
            #expect(parser.frame == framePart(frame))
            #expect(parser.cursorTail == update)
        }
    }

    @Test("An empty cursor update does not swallow the next redraw")
    func emptyCursorUpdateFollowedByRedraw() {
        let first = makeFrame(buffer: "abc")
        let second = makeFrame(buffer: "xyz")
        var parser = parserAfterPrompt()
        parser.consume(first)

        parser.consume(Data(beginningOfLine.utf8))
        #expect(parser.frame == framePart(first))
        #expect(parser.cursorTail == cursorPart(first))

        parser.consume(second)
        #expect(parser.frame == framePart(second))
        #expect(parser.cursorTail == cursorPart(second))
    }

    @Test("The finish sequence ends editing only once complete")
    func splitFinishSequence() {
        let frame = makeFrame(buffer: "abc")
        let finish = Data(endOfLine.utf8)

        for split in 0...finish.count {
            var parser = parserAfterPrompt()
            parser.consume(frame)

            parser.consume(Data(finish.prefix(split)))
            if split < finish.count {
                #expect(parser.isEditing)
                #expect(parser.frame == framePart(frame))
            }

            parser.consume(Data(finish.dropFirst(split)))
            #expect(!parser.isEditing)
            #expect(!parser.hasDrawnPrompt)
            #expect(parser.frame == nil)
            #expect(parser.cursorTail == nil)
        }
    }

    @Test("A finish sequence before the prompt does not end editing")
    func finishSequenceBeforePrompt() {
        var parser = LineEditorOutputParser()
        parser.beginEditing(renderedPrompt: promptData, promptWidth: promptWidth)

        parser.consume(Data(endOfLine.utf8))
        #expect(parser.isEditing)
        #expect(!parser.hasDrawnPrompt)

        parser.consume(promptData)
        #expect(parser.hasDrawnPrompt)
        #expect(parser.frame == initialFrame())
    }

    @Test("Bells between updates do not disturb the saved redraw")
    func bellBetweenUpdates() {
        let frame = makeFrame(buffer: "abc")
        var parser = parserAfterPrompt()
        parser.consume(frame)
        parser.consume(Data([0x07]))
        #expect(parser.frame == framePart(frame))
        #expect(parser.cursorTail == cursorPart(frame))
    }

    @Test("Ending the edit discards a partial update")
    func endEditingDiscardsPartialUpdate() {
        let frame = makeFrame(buffer: "abc")
        var parser = parserAfterPrompt()
        parser.consume(Data(frame.prefix(8)))
        parser.endEditing()

        parser.consume(frame)
        #expect(!parser.isEditing)
        #expect(!parser.hasDrawnPrompt)
        #expect(parser.frame == nil)
        #expect(parser.cursorTail == nil)
    }
}
