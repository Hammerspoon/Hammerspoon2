//
//  TerminalOutput.swift
//  hs2
//
//  Serializes hs2's own terminal output with CommandLineKit's line editor.
//

import Dispatch
import Foundation
import CommandLineKit

/// Serializes writes to hs2's terminal with `LineReader`'s prompt and edit-buffer updates.
///
/// `LineReader` switches the terminal to raw mode, which disables `OPOST`: a bare `\n` no longer
/// returns the cursor to column 0. It also draws the prompt and edit buffer itself, and remembers
/// where it left the cursor. A log message written straight to stdout therefore appears indented,
/// and the next line-editor redraw lands on the wrong row.
///
/// hs2 points `LineReader`'s `outputFile` at a pipe instead of stdout. This class forwards that
/// output to stdout, remembering the last full redraw (prompt, edit buffer and hints) and its
/// trailing cursor movement. A message can then clear the prompt, print itself, and replay the
/// redraw and cursor exactly where the line editor expects them. Each `LineReader` redraw is
/// written in a single `write(2)` call, so redraws cannot interleave in the pipe.
final class TerminalOutput: @unchecked Sendable {
    /// The only instance: `printLogEntry` and the broker message handler run on XPC queues.
    static let shared = TerminalOutput()

    /// File descriptor to pass to `LineReader` as its `outputFile`.
    let writeFD: Int32

    private let readFD: Int32?
    private let isTTY: Bool
    private let queue = DispatchQueue(label: "net.tenshu.Hammerspoon-2.hs2.terminal-output")
    private var source: DispatchSourceRead?

    // The state below is only touched on `queue`.
    private var isEditing = false
    private var hasDrawnPrompt = false
    private var renderedPrompt = Data()
    private var promptWidth = 0
    private var frame: Data?
    private var cursorTail: Data?

    private let beginningOfLine = Data(AnsiCodes.beginningOfLine.utf8)
    private let clearToBottom = Data(AnsiCodes.clearCursorToBottom.utf8)
    private let endOfLine = Data(("\n" + AnsiCodes.setCursorColumn(0)).utf8)

    private init() {
        isTTY = isatty(STDOUT_FILENO) != 0

        // LineReader is only used when stdin is a terminal. Elsewhere stdout goes straight
        // through, so there is no prompt for this class to coordinate with.
        var fds: [Int32] = [0, 0]
        if isatty(STDIN_FILENO) != 0, pipe(&fds) == 0 {
            readFD = fds[0]
            writeFD = fds[1]

            _ = fcntl(fds[0], F_SETFL, O_NONBLOCK)
            let source = DispatchSource.makeReadSource(fileDescriptor: fds[0], queue: queue)
            source.setEventHandler { [weak self] in
                self?.drainPipe()
            }
            self.source = source
            source.resume()
        } else {
            readFD = nil
            writeFD = STDOUT_FILENO
        }
    }

    // MARK: - Line editor coordination

    /// Tells the output that `LineReader.readLine()` is about to draw `prompt`.
    func beginEditing(prompt: String, properties: TextProperties) {
        queue.sync {
            drainPipe()
            isEditing = true
            hasDrawnPrompt = false
            renderedPrompt = Data(properties.apply(to: prompt).utf8)
            promptWidth = prompt.count
            frame = nil
            cursorTail = nil
        }
    }

    /// Tells the output that `LineReader.readLine()` has returned.
    func endEditing() {
        queue.sync {
            drainPipe()
            isEditing = false
            hasDrawnPrompt = false
            frame = nil
            cursorTail = nil
        }
    }

    // MARK: - Writing

    /// Writes one line of output, on top of the prompt when the line editor is active.
    func writeLine(_ text: String) {
        queue.sync {
            drainPipe()
            if isEditing, isTTY {
                renderMessage(text)
            } else {
                write(text + "\n")
            }
        }
    }

    /// Writes a message from the broker, keeping the prompt underneath it intact.
    ///
    /// Safe to call from any thread, including while the user is editing a line. This is
    /// synchronous so a message is on screen before the caller can act on it (e.g. exit).
    func log(_ text: String) {
        queue.sync {
            drainPipe()
            renderMessage(text)
        }
    }

    private func renderMessage(_ text: String) {
        let rawMode = isEditing && isTTY
        let message = rawMode ? normalizedForRawMode(text) : text
        let lineEnding = rawMode ? "\r\n" : "\n"

        guard rawMode, hasDrawnPrompt, let frame, let cursorTail else {
            write(message + lineEnding)
            return
        }

        var output = Data()
        output.append(beginningOfLine)
        output.append(clearToBottom)
        output.append(Data(message.utf8))
        output.append(Data(lineEnding.utf8))
        output.append(frame)
        output.append(cursorTail)
        write(output)
    }

    /// With `OPOST` off, every newline needs an explicit carriage return.
    private func normalizedForRawMode(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "\r\n")
    }

    private func write(_ string: String) {
        write(Data(string.utf8))
    }

    private func write(_ data: Data) {
        data.withUnsafeBytes { buffer in
            guard let baseAddress = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let written = Darwin.write(STDOUT_FILENO,
                                           baseAddress.advanced(by: offset),
                                           buffer.count - offset)
                if written > 0 {
                    offset += written
                } else if written < 0 && errno == EINTR {
                    continue
                } else {
                    return
                }
            }
        }
    }

    // MARK: - Reading the line editor's output

    private func drainPipe() {
        guard let readFD else { return }
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = Darwin.read(readFD, &buffer, buffer.count)
            if count > 0 {
                process(Data(buffer[0..<count]))
            } else if count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) {
                return
            } else if count < 0 && errno == EINTR {
                continue
            } else {
                return
            }
        }
    }

    private func process(_ data: Data) {
        write(data)
        guard isEditing else { return }

        // readLine() ends with this sequence. At the start of the next read it may also send it
        // to get back to column 0, but there is no prompt to finish then.
        if data.count >= endOfLine.count, data.suffix(endOfLine.count) == endOfLine {
            if hasDrawnPrompt {
                isEditing = false
                hasDrawnPrompt = false
                frame = nil
                cursorTail = nil
            }
            return
        }

        // A full redraw ends with clearCursorToBottom followed by the cursor movement that
        // positions the edit cursor. Keep both halves so they can be replayed independently.
        // Start at the last beginningOfLine before the clear: a read can also contain the
        // prompt's first write (or an older redraw) ahead of the redraw we want.
        if let clearRange = data.range(of: clearToBottom, options: .backwards) {
            let start = data.range(of: beginningOfLine, options: .backwards,
                                   in: data.startIndex..<clearRange.lowerBound)?.lowerBound
                ?? data.startIndex
            frame = Data(data[start..<clearRange.upperBound])
            hasDrawnPrompt = true
            if let tailRange = data.range(of: beginningOfLine, options: .backwards,
                                          in: clearRange.upperBound..<data.endIndex) {
                cursorTail = Data(data[tailRange.lowerBound...])
            } else {
                cursorTail = Data()
            }
            return
        }

        // updateCursorPos() only moves the cursor; the redrawn frame underneath is unchanged.
        if data.starts(with: beginningOfLine) {
            cursorTail = data
            return
        }

        // The initial prompt is the first output after readLine() starts.
        if !hasDrawnPrompt, data.range(of: renderedPrompt) != nil {
            hasDrawnPrompt = true
            var frame = beginningOfLine
            frame.append(renderedPrompt)
            frame.append(Data(" ".utf8))
            frame.append(clearToBottom)
            self.frame = frame
            cursorTail = Data((AnsiCodes.beginningOfLine +
                               AnsiCodes.cursorForward(promptWidth)).utf8)
        }
    }
}
