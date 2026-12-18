//
//  InteractiveConsole.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  The full-screen console hs2 shows when a person is typing at it: a text version of
//  Hammerspoon 2's Console window. Output (logs, results, notices) scrolls in the upper part of
//  the screen, and the input line at the bottom belongs to the user.
//

import Foundation

#if HS2_TESTS
// The tests compile this file too, and get the types it shares with Hammerspoon 2 from the app.
@testable import Hammerspoon_2
#endif

/// Runs the interactive console in the terminal: reads keys, and draws the model.
@MainActor final class InteractiveConsole {
    /// How long to wait for the rest of an escape sequence before taking it as the Escape key
    private static let escapeTimeout: DispatchTimeInterval = .milliseconds(40)

    /// The least time between redraws, so a flood of logs doesn't become a flood of drawing
    private static let frameInterval: DispatchTimeInterval = .milliseconds(16)

    private let model: InteractiveConsoleModel
    private let events: AsyncStream<ConnectionEvent>
    private let terminal: any ConsoleTerminal
    private let layout: ConsoleLayout
    private let renderer: TerminalRenderer

    private var decoder = TerminalKeyDecoder()
    /// How many times keys have been read, so an escape byte's timeout can tell if more arrived
    private var readCount = 0
    private var quitContinuation: CheckedContinuation<Void, Never>?
    /// Whether the console has the terminal
    private var isRunning = false
    private var isRenderScheduled = false
    private var lastRenderTime = DispatchTime(uptimeNanoseconds: 0)
    /// What was last drawn
    private(set) var frame: ConsoleFrame?

    /// How many rows the output is scrolled back from the bottom; 0 follows new output
    private var scrollOffset = 0
    /// The last line shown, to tell which lines are new
    private var lastSeenLineID = 0
    /// How many lines have arrived while scrolled back
    private var newLinesBelow = 0
    /// A message replacing the status line's hints until the next key
    private var statusMessage: String?
    /// Whether ^C was just pressed on an empty line, so pressing it again quits
    private var isConfirmingQuit = false

    /// Creates the console.
    /// - Parameters:
    ///   - model: What it shows
    ///   - events: What happens to the connection
    ///   - terminal: Where to show it
    ///   - environment: The environment variables, which say what the terminal can do
    init(model: InteractiveConsoleModel,
         events: AsyncStream<ConnectionEvent>,
         terminal: any ConsoleTerminal,
         environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.model = model
        self.events = events
        self.terminal = terminal
        let graphics = TerminalGraphics.detect(environment: environment)
        layout = ConsoleLayout(graphics: graphics, colorDepth: TerminalColorDepth.detect(environment: environment))
        renderer = TerminalRenderer(graphics: graphics)
    }

    /// Runs the console until the user quits.
    func run() async {
        terminal.enter { [weak self] in self?.receive($0) }
        isRunning = true
        model.onChange = { [weak self] in self?.setNeedsRender() }
        model.onBeep = { [weak self] in self?.terminal.write("\u{7}") }

        let evaluation = Task { await model.evaluateSubmissions() }
        let connection = Task {
            for await event in events {
                model.handle(event)
            }
        }
        render()

        await withCheckedContinuation { continuation in
            quitContinuation = continuation
        }

        evaluation.cancel()
        connection.cancel()
        model.onChange = nil
        model.onBeep = nil
        if layout.graphics == .kitty {
            terminal.write(TerminalRenderer.kittyRemoveAll(freeingData: true))
        }
        terminal.leave()
    }

    private func quit() {
        isRunning = false
        quitContinuation?.resume()
        quitContinuation = nil
    }

    // MARK: Input

    private func receive(_ input: TerminalInput) {
        switch input {
        case .bytes(let bytes):
            readKeys(bytes)
        case .resized:
            // Everything is laid out again. A taller or wider window can need less scrolling back,
            // or none.
            scroll(by: 0)
            render()
        case .closed:
            quit()
        }
    }

    private func readKeys(_ bytes: [UInt8]) {
        readCount += 1
        decoder.decode(bytes).forEach(handle)
        guard decoder.hasPendingEscape else { return }
        let readCount = readCount
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.escapeTimeout) { [weak self] in
            MainActor.assumeIsolated {
                // If more has arrived, a pending escape is a newer one, with its own timeout.
                guard let self, self.readCount == readCount else { return }
                self.decoder.flushPendingEscape().forEach(self.handle)
            }
        }
    }

    private func handle(_ event: TerminalKeyEvent) {
        if event.key != .control("c") {
            isConfirmingQuit = false
        }
        statusMessage = nil
        defer { setNeedsRender() }

        if model.historySearch != nil, handleHistorySearchKey(event) {
            return
        }
        if model.completion.menu != nil, handleCompletionMenuKey(event) {
            return
        }

        // Option or Control with the arrows and Backspace work a word at a time.
        let byWord = event.modifiers.contains(.option) || event.modifiers.contains(.control)
        switch event.key {
        case .text(let text) where event.modifiers.contains(.option):
            // Option as Meta: emacs-style word movement.
            switch text {
            case "b": model.editor.moveWordLeft()
            case "f": model.editor.moveWordRight()
            case "d": model.editor.deleteWordForward()
            default: break
            }
        case .text(let text):
            model.editor.insert(text)
        case .paste(let text):
            model.editor.insert(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))
        case .enter where event.modifiers.contains(.option):
            model.editor.insert("\n")
        case .enter:
            model.submit()
            scrollToBottom()
        case .tab:
            model.tab()
        case .backTab:
            model.tab(backwards: true)
        case .backspace:
            if byWord { model.editor.deleteWordBackward() } else { model.editor.deleteBackward() }
        case .delete:
            model.editor.deleteForward()
        case .left:
            if byWord { model.editor.moveWordLeft() } else { model.editor.moveLeft() }
        case .right:
            if byWord { model.editor.moveWordRight() } else { model.editor.moveRight() }
        case .home:
            model.editor.moveToStart()
        case .end:
            model.editor.moveToEnd()
        case .up:
            if event.modifiers.contains(.shift) { scroll(by: 1) } else { model.previousHistory() }
        case .down:
            if event.modifiers.contains(.shift) { scroll(by: -1) } else { model.nextHistory() }
        case .pageUp:
            scroll(by: max(outputHeight - 1, 1))
        case .pageDown:
            scroll(by: -max(outputHeight - 1, 1))
        case .scrollUp:
            // Terminals report a trackpad's movement a row at a time, and a wheel's as several rows.
            scroll(by: 1)
        case .scrollDown:
            scroll(by: -1)
        case .escape:
            // A completion could still be being worked out.
            model.completion.cancel()
            if scrollOffset > 0 { scrollToBottom() } else { model.editor.deselect() }
        case .control(let letter):
            handleControl(letter)
        }
    }

    /// Handles the keys that work the completion menu while it's open.
    /// - Returns: Whether the key was one of them; other keys edit the input as usual, which narrows
    ///   or closes the menu
    private func handleCompletionMenuKey(_ event: TerminalKeyEvent) -> Bool {
        switch event.key {
        case .up where !event.modifiers.contains(.shift), .control("p"):
            model.completion.moveHighlight(by: -1)
        case .down where !event.modifiers.contains(.shift), .control("n"):
            model.completion.moveHighlight(by: 1)
        case .pageUp:
            model.completion.moveHighlight(by: -popupPage, wrapping: false)
        case .pageDown:
            model.completion.moveHighlight(by: popupPage, wrapping: false)
        case .home:
            model.completion.highlightFirst()
        case .end:
            model.completion.highlightLast()
        case .enter where !event.modifiers.contains(.option):
            model.acceptCompletion()
        case .escape:
            model.completion.cancel()
        default:
            return false
        }
        return true
    }

    /// Handles a key while searching the history: typing edits the query, and the popup's keys
    /// choose a match. Keys that scroll, clear or suspend leave the search open. Any other key
    /// accepts the highlighted match, then does what it usually does, as in shells.
    /// - Returns: Whether the key was dealt with; if not, it's handled as usual
    private func handleHistorySearchKey(_ event: TerminalKeyEvent) -> Bool {
        let byWord = event.modifiers.contains(.option) || event.modifiers.contains(.control)
        switch event.key {
        case .text(let text) where !event.modifiers.contains(.option):
            model.editSearchQuery { $0.insert(text) }
        case .paste(let text):
            model.editSearchQuery { $0.insert(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")) }
        case .backspace:
            model.editSearchQuery { if byWord { $0.deleteWordBackward() } else { $0.deleteBackward() } }
        case .control("w"):
            model.editSearchQuery { $0.deleteWordBackward() }
        case .control("u"):
            model.editSearchQuery { $0.deleteToStart() }
        case .control("r"):
            model.searchHistory(.backward)
        case .control("s"):
            model.searchHistory(.forward)
        case .up where !event.modifiers.contains(.shift), .control("p"):
            model.moveSearchHighlight { $0.moveHighlight(by: -1) }
        case .down where !event.modifiers.contains(.shift), .control("n"):
            model.moveSearchHighlight { $0.moveHighlight(by: 1) }
        case .pageUp:
            model.moveSearchHighlight { $0.moveHighlight(by: -popupPage) }
        case .pageDown:
            model.moveSearchHighlight { $0.moveHighlight(by: popupPage) }
        case .home:
            model.moveSearchHighlight { $0.highlightFirst() }
        case .end:
            model.moveSearchHighlight { $0.highlightLast() }
        case .enter where !event.modifiers.contains(.option):
            model.acceptHistorySearch()
        case .escape, .control("g"), .control("c"):
            model.cancelHistorySearch()
        case .up, .down, .scrollUp, .scrollDown, .control("l"), .control("z"):
            // Shift with the arrows, and the wheel, scroll the output.
            return false
        default:
            model.acceptHistorySearch()
            return false
        }
        return true
    }

    /// How many items PgUp and PgDn move by in the completion menu: one less than it shows
    private var popupPage: Int {
        max(ConsoleLayout.popupVisibleItems(screenHeight: terminal.size.height) - 1, 1)
    }

    /// Handles a letter typed with the control key, as shells' line editors do.
    private func handleControl(_ letter: Character) {
        switch letter {
        case "a": model.editor.moveToStart()
        case "e": model.editor.moveToEnd()
        case "b": model.editor.moveLeft()
        case "f": model.editor.moveRight()
        case "k": model.editor.deleteToEnd()
        case "u": model.editor.deleteToStart()
        case "w": model.editor.deleteWordBackward()
        case "p": model.previousHistory()
        case "n": model.nextHistory()
        case "r": model.searchHistory(.backward)
        case "s": model.searchHistory(.forward)
        case "l":
            model.clear()
            scrollToBottom()
        case "d":
            // Like a shell, ^D on an empty line quits.
            if model.editor.isEmpty { quit() } else { model.editor.deleteForward() }
        case "c":
            if !model.editor.isEmpty {
                model.editor = LineEditor()
            } else if isConfirmingQuit {
                quit()
            } else {
                isConfirmingQuit = true
                statusMessage = "Press ^C again to quit"
            }
        case "z":
            // As in a shell. This returns once hs2 is resumed, when the screen needs drawing again.
            terminal.suspend()
            renderer.invalidate()
        default:
            break
        }
    }

    // MARK: Scrolling

    private var outputHeight: Int {
        ConsoleLayout.outputHeight(screenHeight: terminal.size.height)
    }

    /// Scrolls the output.
    /// - Parameter rows: How many rows to scroll back; negative scrolls forward
    private func scroll(by rows: Int) {
        let size = terminal.size
        noteNewLines(width: size.width)
        let maxOffset = max(layout.outputRowCount(lines: model.lines, width: size.width) - outputHeight, 0)
        scrollOffset = min(max(scrollOffset + rows, 0), maxOffset)
        if scrollOffset == 0 {
            newLinesBelow = 0
        }
    }

    /// Keeps what's shown in place when new lines have arrived below it while scrolled back.
    private func noteNewLines(width: Int) {
        let newLines = model.lines.filter { $0.id > lastSeenLineID }
        guard let last = newLines.last else { return }
        lastSeenLineID = last.id
        if scrollOffset > 0 {
            scrollOffset += layout.rowCount(of: newLines, width: width)
            newLinesBelow += newLines.count
        }
    }

    private func scrollToBottom() {
        scrollOffset = 0
        newLinesBelow = 0
    }

    // MARK: Drawing

    private func setNeedsRender() {
        guard !isRenderScheduled else { return }
        isRenderScheduled = true
        // Draw once for everything that changes before then.
        DispatchQueue.main.asyncAfter(deadline: max(.now(), lastRenderTime + Self.frameInterval)) { [weak self] in
            MainActor.assumeIsolated {
                self?.render()
            }
        }
    }

    /// Draws the console now, rather than when it next gets round to it.
    func render() {
        isRenderScheduled = false
        lastRenderTime = .now()
        guard isRunning else { return }
        let size = terminal.size

        noteNewLines(width: size.width)

        let search = model.historySearch
        let status = ConsoleStatus(isConnected: model.isHostConnected,
                                   isWaiting: model.isWaiting,
                                   message: statusMessage ?? search.flatMap(Self.searchMessage))
        let popup: ConsolePopup?
        if let search {
            popup = Self.searchPopup(search)
        } else {
            popup = model.completion.menu.map { menu in
                ConsolePopup(items: menu.candidates.map(\.completion),
                             highlighted: menu.highlighted,
                             anchor: menu.stemOffset,
                             matchLength: menu.stem.count)
            }
        }
        let prompt = switch search?.direction {
        case nil: ConsoleLayout.prompt
        case .backward: ConsoleLayout.backwardSearchPrompt
        case .forward: ConsoleLayout.forwardSearchPrompt
        }
        let frame = layout.frame(lines: model.lines,
                                 editor: search == nil ? model.editor : model.searchQuery,
                                 prompt: prompt,
                                 placeholder: search == nil ? ConsoleLayout.placeholder : ConsoleLayout.searchPlaceholder,
                                 status: status,
                                 scrollOffset: scrollOffset,
                                 newLinesBelow: newLinesBelow,
                                 popup: popup,
                                 width: size.width,
                                 height: size.height)
        self.frame = frame
        terminal.write(renderer.render(frame, width: size.width, height: size.height))
    }

    /// The popup of a history search's matches, newest at the bottom, nearest the input line.
    /// Each match shows on one line, its newlines as ⏎. Nothing shows while nothing matches.
    private static func searchPopup(_ search: JSHistorySearch) -> ConsolePopup? {
        guard let highlighted = search.highlighted else { return nil }
        // One character for one character, so the matches' ranges stay the same.
        let items = search.matches.map { match in
            String(match.entry.map { character -> Character in
                switch character {
                case "\n", "\r\n": "⏎"
                case "\t": " "
                default: character
                }
            })
        }
        return ConsolePopup(items: items,
                            highlighted: highlighted,
                            anchor: 0,
                            matches: search.matches.map(\.range),
                            hints: ConsoleLayout.searchHints)
    }

    /// What the status line says while a search finds nothing.
    private static func searchMessage(_ search: JSHistorySearch) -> String? {
        guard search.matches.isEmpty else { return nil }
        return search.hasHistory ? "Nothing in history matches" : "Nothing's been evaluated yet to search"
    }
}
