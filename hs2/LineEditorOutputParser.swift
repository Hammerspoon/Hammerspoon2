//
//  LineEditorOutputParser.swift
//  hs2
//
//  Parses CommandLineKit's LineReader output into complete line-editor updates.
//

import Foundation

/// Tracks the line editor's last complete redraw from the byte stream it writes to hs2's pipe.
///
/// A pipe does not preserve `write(2)` boundaries: a read can contain several redraws, or stop
/// in the middle of one. This parser only replaces `frame` and `cursorTail` once it has seen a
/// whole update, so an incomplete read cannot leave replay state pointing into the middle of a
/// terminal escape sequence or a half-drawn prompt.
///
/// The stream is the one produced by `LineReader`:
/// - a redraw is `beginningOfLine`, the prompt, buffer and hints, `clearToBottom`, then
///   `beginningOfLine` and the cursor movement that puts the edit cursor in place;
/// - moving the cursor without redrawing is `beginningOfLine` and that movement;
/// - the first prompt is written on its own, with no `beginningOfLine`;
/// - `readLine()` finishes with a newline and `setCursorColumn(0)`.
struct LineEditorOutputParser {
    /// Whether `LineReader.readLine()` is running.
    private(set) var isEditing = false
    /// Whether the prompt has been drawn, so `frame` can be replayed.
    private(set) var hasDrawnPrompt = false
    /// The last complete redraw, up to and including `clearToBottom`.
    private(set) var frame: Data?
    /// The cursor movement that follows `frame`, or the last cursor-only update.
    private(set) var cursorTail: Data?

    private var renderedPrompt: [UInt8] = []
    private var promptWidth = 0
    private var pending: [UInt8] = []

    /// The sequences `LineReader` writes. These mirror `CommandLineKit.AnsiCodes`, but this
    /// type has no CommandLineKit dependency so it can be unit tested on its own.
    private static let beginningOfLine = Array("\u{001B}[3000D\u{001B}[999D".utf8)
    private static let clearToBottom = Array("\u{001B}[0J".utf8)
    private static let endOfLine = Array("\n\u{001B}[0G".utf8)
    private static let escape: UInt8 = 0x1B
    private static let bell: UInt8 = 0x07
    private static let space: UInt8 = 0x20

    /// Starts a new line edit. Any bytes left over from the previous read are discarded.
    mutating func beginEditing(renderedPrompt: Data, promptWidth: Int) {
        isEditing = true
        hasDrawnPrompt = false
        frame = nil
        cursorTail = nil
        self.renderedPrompt = Array(renderedPrompt)
        self.promptWidth = promptWidth
        pending.removeAll(keepingCapacity: true)
    }

    /// Ends the line edit and forgets the prompt. Bytes still arriving from the pipe are ignored.
    mutating func endEditing() {
        isEditing = false
        hasDrawnPrompt = false
        frame = nil
        cursorTail = nil
        renderedPrompt.removeAll(keepingCapacity: true)
        pending.removeAll(keepingCapacity: true)
    }

    /// Consumes a pipe read, updating the saved redraw whenever a complete update is available.
    mutating func consume(_ data: Data) {
        guard isEditing else { return }
        pending.append(contentsOf: data)
        parse()
    }

    // MARK: - Parsing

    private mutating func parse() {
        while !pending.isEmpty {
            // `readLine()` finishes with a newline and setCursorColumn(0). A read can also
            // start with that sequence to get back to column 0, but there is no prompt to
            // finish then.
            if pending[0] == Self.endOfLine[0] {
                if pending.count < Self.endOfLine.count,
                   Self.endOfLine.starts(with: pending) {
                    return
                }
                if pending.starts(with: Self.endOfLine) {
                    pending.removeFirst(Self.endOfLine.count)
                    if hasDrawnPrompt {
                        isEditing = false
                        hasDrawnPrompt = false
                        frame = nil
                        cursorTail = nil
                    }
                    continue
                }
                // Not a finish sequence: drop the stray newline rather than stalling.
                pending.removeFirst()
                continue
            }

            // `ringBell()` is a complete update on its own.
            if pending[0] == Self.bell {
                pending.removeFirst()
                continue
            }

            // A redraw or cursor-only update starts with beginningOfLine.
            if pending.count < Self.beginningOfLine.count,
               Self.beginningOfLine.starts(with: pending) {
                return
            }
            if pending.starts(with: Self.beginningOfLine) {
                switch parseBeginningOfLineUpdate() {
                case .incomplete:
                    return
                case .consumed(let count):
                    pending.removeFirst(count)
                    continue
                }
            }

            // The initial prompt is written without beginningOfLine.
            if !hasDrawnPrompt, !renderedPrompt.isEmpty {
                if pending.count < renderedPrompt.count,
                   renderedPrompt.starts(with: pending) {
                    return
                }
                if pending.starts(with: renderedPrompt) {
                    drawInitialPrompt()
                    pending.removeFirst(renderedPrompt.count)
                    continue
                }
            }

            // Unknown output: skip one byte so a malformed stream cannot stall.
            pending.removeFirst()
        }
    }

    private mutating func drawInitialPrompt() {
        hasDrawnPrompt = true

        var frame = Data(Self.beginningOfLine)
        frame.append(contentsOf: renderedPrompt)
        frame.append(Self.space) // refreshLine draws a space when there are no hints
        frame.append(contentsOf: Self.clearToBottom)
        self.frame = frame

        var tail = Data(Self.beginningOfLine)
        if promptWidth > 0 {
            tail.append(contentsOf: Data("\u{001B}[\(promptWidth)C".utf8))
        }
        cursorTail = tail
    }

    private enum ParseResult {
        case incomplete
        case consumed(Int)
    }

    /// Parses one update that starts with `beginningOfLine`: either a full redraw or a
    /// cursor-only update. Returns the number of bytes to consume, or `.incomplete` when
    /// more data is needed.
    private mutating func parseBeginningOfLineUpdate() -> ParseResult {
        let bodyStart = Self.beginningOfLine.count
        let suffix = pending[bodyStart...]

        // A redraw starts with the prompt. A cursor-only update starts with the cursor
        // movement instead, or is just the beginningOfLine when the movement is empty.
        if !renderedPrompt.isEmpty {
            if suffix.count < renderedPrompt.count, renderedPrompt.starts(with: suffix) {
                return .incomplete
            }
            if suffix.starts(with: renderedPrompt) {
                return parseFrameBody(from: bodyStart)
            }
        }

        switch scanMovement(from: bodyStart) {
        case .movement(let end):
            cursorTail = Data(pending[0..<end])
            return .consumed(end)
        case .incomplete:
            return .incomplete
        case .none:
            // An empty movement: the beginningOfLine on its own is the cursor update.
            cursorTail = Data(pending[0..<bodyStart])
            return .consumed(bodyStart)
        }
    }

    private mutating func parseFrameBody(from bodyStart: Int) -> ParseResult {
        // A redraw's body ends at clearToBottom. Wait until the whole body is here.
        guard let clearStart = indexOf(Self.clearToBottom, from: bodyStart) else {
            return .incomplete
        }
        let clearEnd = clearStart + Self.clearToBottom.count

        // The redraw ends with beginningOfLine and the cursor movement.
        let tailStart = clearEnd
        let tailEnd = tailStart + Self.beginningOfLine.count
        guard pending.count >= tailEnd else {
            if Self.beginningOfLine.starts(with: pending[tailStart...]) {
                return .incomplete
            }
            // Malformed: keep the redraw, but there is no cursor movement to replay.
            saveFrame(endingAt: clearEnd)
            return .consumed(clearEnd)
        }
        guard pending[tailStart..<tailEnd].elementsEqual(Self.beginningOfLine) else {
            saveFrame(endingAt: clearEnd)
            return .consumed(clearEnd)
        }

        if tailEnd == pending.count {
            // The movement may still be on its way.
            return .incomplete
        }
        switch scanMovement(from: tailEnd) {
        case .movement(let end):
            saveFrame(endingAt: clearEnd)
            cursorTail = Data(pending[tailStart..<end])
            return .consumed(end)
        case .incomplete:
            return .incomplete
        case .none:
            // An empty movement: the tail's beginningOfLine is the cursor update.
            saveFrame(endingAt: clearEnd)
            cursorTail = Data(pending[tailStart..<tailEnd])
            return .consumed(tailEnd)
        }
    }

    private mutating func saveFrame(endingAt end: Int) {
        frame = Data(pending[0..<end])
        hasDrawnPrompt = true
    }

    // MARK: - Cursor movement

    private enum MovementScan {
        case movement(end: Int)
        case none
        case incomplete
    }

    /// Scans the cursor movement at `start`: an optional cursorDown followed by an optional
    /// cursorForward. Anything else ends the movement.
    private func scanMovement(from start: Int) -> MovementScan {
        var index = start
        var sawDown = false

        while index < pending.count {
            guard pending[index] == Self.escape else {
                return sawDown ? .movement(end: index) : .none
            }
            switch scanCSI(from: index) {
            case .incomplete:
                return .incomplete
            case .none:
                return sawDown ? .movement(end: index) : .none
            case .complete(let kind, let end):
                switch kind {
                case .cursorDown where !sawDown:
                    sawDown = true
                    index = end
                    // A cursorForward may follow; if this is the end of the buffer, the
                    // loop below asks for more data.
                case .cursorForward:
                    return .movement(end: end)
                default:
                    return sawDown ? .movement(end: index) : .none
                }
            }
        }
        // Running out of bytes after a cursorDown is not the end of the movement.
        return sawDown ? .incomplete : .none
    }

    private enum CSIKind {
        case cursorDown
        case cursorForward
        case other
    }

    private enum CSIScan {
        case complete(kind: CSIKind, end: Int)
        case none
        case incomplete
    }

    /// Scans one ANSI CSI sequence (ESC, `[`, parameters, final byte).
    private func scanCSI(from start: Int) -> CSIScan {
        guard start < pending.count, pending[start] == Self.escape else { return .none }
        var index = start + 1
        guard index < pending.count else { return .incomplete }
        guard pending[index] == UInt8(ascii: "[") else { return .none }
        index += 1
        let parametersStart = index

        while index < pending.count {
            let byte = pending[index]
            if (0x40...0x7E).contains(byte) {
                let parameters = pending[parametersStart..<index]
                let kind: CSIKind
                if byte == UInt8(ascii: "B"), parameters.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) {
                    kind = .cursorDown
                } else if byte == UInt8(ascii: "C"), parameters.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) {
                    kind = .cursorForward
                } else {
                    kind = .other
                }
                return .complete(kind: kind, end: index + 1)
            }
            guard (0x20...0x3F).contains(byte) else { return .none }
            index += 1
        }
        return .incomplete
    }

    // MARK: - Byte helpers

    private func indexOf(_ pattern: [UInt8], from start: Int) -> Int? {
        guard !pattern.isEmpty, start >= 0, start + pattern.count <= pending.count else { return nil }
        let last = pending.count - pattern.count
        var index = start
        while index <= last {
            if pending[index..<(index + pattern.count)].elementsEqual(pattern) {
                return index
            }
            index += 1
        }
        return nil
    }
}
