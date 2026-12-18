//
//  HS2ConsoleTests.swift
//  Hammerspoon 2Tests
//
//  Runs hs2's interactive console in a stand-in terminal, with a stand-in for Hammerspoon 2: these
//  send it the bytes a real terminal would, and check what it shows. HS2TerminalTests covers the
//  pieces it's built from. Also covers hs2's plain mode, and runs hs2 itself.
//

import Foundation
import Testing
@testable import Hammerspoon_2

// MARK: - Stand-ins

private nonisolated let esc = "\u{1B}"
private nonisolated let up = "\(esc)[A"
private nonisolated let down = "\(esc)[B"
private nonisolated let pageUp = "\(esc)[5~"

@MainActor private final class FakeTerminal: ConsoleTerminal {
    var size = (width: 80, height: 10)
    private(set) var onInput: ((TerminalInput) -> Void)?
    private(set) var suspendCount = 0
    private(set) var output = ""

    func enter(onInput: @escaping @MainActor (TerminalInput) -> Void) {
        self.onInput = onInput
    }

    func leave() {
        onInput = nil
    }

    func suspend() {
        suspendCount += 1
    }

    func write(_ string: String) {
        output += string
    }
}

/// Evaluates code from a list of canned results. Code that isn't in it waits for `finish`.
@MainActor private final class FakeHammerspoon {
    var results: [String: EvaluationOutcome] = [:]
    private(set) var evaluated: [String] = []
    private var waiting: [String: CheckedContinuation<EvaluationOutcome, Never>] = [:]

    func evaluate(_ code: String) async -> EvaluationOutcome {
        if code.contains("Object.keys(globalThis)") {
            return results["globals"] ?? .value("[]", imagePNG: nil)
        }
        evaluated.append(code)
        if let result = results[code] { return result }
        return await withCheckedContinuation { waiting[code] = $0 }
    }

    func finish(_ code: String, _ outcome: EvaluationOutcome) {
        waiting.removeValue(forKey: code)?.resume(returning: outcome)
    }

    func finishAll() {
        waiting.keys.forEach { finish($0, .value("undefined", imagePNG: nil)) }
    }
}

/// Waits for something that happens in another task.
@MainActor private func waitUntil(_ what: String,
                                  sourceLocation: SourceLocation = #_sourceLocation,
                                  _ condition: () -> Bool) async {
    let deadline = ContinuousClock.now + .seconds(10)
    while !condition() {
        guard ContinuousClock.now < deadline else {
            Issue.record("Timed out waiting for \(what)", sourceLocation: sourceLocation)
            return
        }
        try? await Task.sleep(for: .milliseconds(2))
    }
}

/// A running console, in a terminal 80 cells wide with room for 7 rows of output.
@MainActor private final class RunningConsole {
    let terminal = FakeTerminal()
    let hammerspoon = FakeHammerspoon()
    let model: InteractiveConsoleModel
    let console: InteractiveConsole
    let events: AsyncStream<ConnectionEvent>.Continuation
    private(set) var hasQuit = false

    /// Runs a console while `body` uses it, then quits it.
    static func run(_ body: (RunningConsole) async throws -> Void) async throws {
        let running = RunningConsole()
        let task = Task {
            await running.console.run()
            running.hasQuit = true
        }
        await waitUntil("the console to start") { running.terminal.onInput != nil }
        defer {
            running.terminal.onInput?(.closed)
            running.hammerspoon.finishAll()
        }
        try await body(running)
        running.terminal.onInput?(.closed)
        await task.value
    }

    private init() {
        let (stream, continuation) = AsyncStream.makeStream(of: ConnectionEvent.self)
        events = continuation
        model = InteractiveConsoleModel(apiData: nil, evaluate: hammerspoon.evaluate)
        console = InteractiveConsole(model: model, events: stream, terminal: terminal, environment: [:])
    }

    /// Sends what a terminal does when keys are pressed.
    func send(_ keys: String) {
        terminal.onInput?(.bytes(Array(keys.utf8)))
    }

    /// The rows on screen
    var rows: [String] {
        console.render()
        return console.frame?.rows.map(\.plainText) ?? []
    }

    /// The rows above the divider that have something on them
    var output: [String] {
        rows.prefix(7).filter { !$0.isEmpty }
    }

    var inputLine: String { rows[8] }
    var statusLine: String { rows[9] }
}

// MARK: - Interactive console

@Suite("hs2's interactive console, running")
@MainActor struct HS2ConsoleTests {

    // MARK: Evaluating

    @Test("Return evaluates the input line and shows its result, and errors")
    func evaluates() async throws {
        try await RunningConsole.run { running in
            running.hammerspoon.results = [
                "1+1": .value("2", imagePNG: nil),
                "nope": .javaScriptError("ReferenceError: nope"),
                "void 0": .value("undefined", imagePNG: nil),
            ]
            running.send("1+1")
            #expect(running.inputLine == "hs2> 1+1")
            running.send("\rvoid 0\rnope\r")
            await waitUntil("the error") { running.output.count == 5 }
            // undefined isn't shown.
            #expect(running.output == ["> 1+1", "> void 0", "> nope", "2", "ReferenceError: nope"])
            #expect(running.inputLine == "hs2> JavaScript")
        }
    }

    @Test("Input submitted while something's being evaluated waits its turn")
    func evaluatesInOrder() async throws {
        try await RunningConsole.run { running in
            running.send("slow\rfast\r")
            await waitUntil("the first evaluation") { running.hammerspoon.evaluated == ["slow"] }
            running.hammerspoon.results["fast"] = .value("second", imagePNG: nil)
            running.hammerspoon.finish("slow", .value("first", imagePNG: nil))
            await waitUntil("both results") { running.output.count == 4 }
            #expect(running.output == ["> slow", "> fast", "first", "second"])
        }
    }

    @Test("The status line says when an evaluation is taking a while")
    func waiting() async throws {
        try await RunningConsole.run { running in
            #expect(running.statusLine.hasPrefix("● Connected"))
            running.send("slow\r")
            await waitUntil("the status line to say it's waiting") { running.statusLine.hasPrefix("◌ Waiting for a result") }
            running.hammerspoon.finish("slow", .value("done", imagePNG: nil))
            await waitUntil("the result") { running.output.last == "done" }
            #expect(running.statusLine.hasPrefix("● Connected"))
        }
    }

    @Test("Logs and the connection coming and going are shown")
    func connectionEvents() async throws {
        try await RunningConsole.run { running in
            running.events.yield(.broker(.log(level: HammerspoonLogType.Warning.rawValue, message: "careful")))
            running.events.yield(.broker(.hostStatus(connected: false)))
            await waitUntil("both events") { running.output.count == 2 }
            #expect(running.output == ["[WARNING] careful", "Hammerspoon 2 disconnected"])
            #expect(running.statusLine.hasPrefix("○ Disconnected"))

            running.events.yield(.connectionLost("gone"))
            await waitUntil("the lost connection") { running.output.contains { $0.contains("was lost: gone") } }
            #expect(!running.hasQuit)
        }
    }

    // MARK: Keys

    @Test("Up and down step through history")
    func history() async throws {
        try await RunningConsole.run { running in
            running.send("one\rtwo\r\(up)\(up)")
            #expect(running.inputLine == "hs2> one")
            running.send(down)
            #expect(running.inputLine == "hs2> two")
            running.send(down)
            #expect(running.inputLine == "hs2> JavaScript")
        }
    }

    @Test("Pasted newlines stay in the input, rather than submitting it")
    func paste() async throws {
        try await RunningConsole.run { running in
            running.send("\(esc)[200~a\r\nb\rc\(esc)[201~")
            #expect(running.model.editor.text == "a\nb\nc")
            #expect(running.hammerspoon.evaluated.isEmpty)
        }
    }

    @Test("Editing keys edit the input", arguments: [
        ("ab\u{2}c", "acb"),           // ^B
        ("ab\u{1}c", "cab"),           // ^A
        ("ab\(esc)[Dc", "acb"),        // Left
        ("one two\u{17}", "one "),     // ^W
        ("one two\(esc)bX", "one Xtwo"), // Option-B
        ("ab\u{1}\u{B}", ""),          // ^K
        ("ab\u{7F}", "a"),             // Backspace
        ("ab\u{1}\u{4}", "b"),         // ^D deletes when there's something to
    ])
    func editing(keys: String, text: String) async throws {
        try await RunningConsole.run { running in
            running.send(keys)
            #expect(running.model.editor.text == text)
            #expect(!running.hasQuit)
        }
    }

    @Test("^Z suspends hs2, and draws everything again once it's resumed")
    func suspends() async throws {
        try await RunningConsole.run { running in
            running.model.append(.notice, "hello")
            _ = running.rows
            let before = running.terminal.output.count
            running.send("\u{1A}")
            _ = running.rows
            #expect(running.terminal.suspendCount == 1)
            #expect(running.terminal.output.dropFirst(before).contains("hello"))
        }
    }

    // MARK: Quitting

    @Test("^D on an empty line quits, as does the terminal going away", arguments: [TerminalInput.bytes([4]), .closed])
    func quits(input: TerminalInput) async throws {
        try await RunningConsole.run { running in
            running.terminal.onInput?(input)
            await waitUntil("the console to quit") { running.hasQuit }
            // The terminal was given back.
            #expect(running.terminal.onInput == nil)
        }
    }

    @Test("^C clears the input, and quits when pressed twice on an empty line")
    func controlC() async throws {
        try await RunningConsole.run { running in
            running.send("abc\u{3}")
            #expect(running.model.editor.isEmpty)
            running.send("\u{3}")
            #expect(running.statusLine.contains("Press ^C again to quit"))
            // Another key in between means it wasn't meant.
            running.send("a\u{7F}\u{3}")
            await Task.yield()
            #expect(!running.hasQuit)
            running.send("\u{3}")
            await waitUntil("the console to quit") { running.hasQuit }
        }
    }

    // MARK: Scrolling

    @Test("What's shown stays put when output arrives while scrolled back, until Escape")
    func scrolling() async throws {
        try await RunningConsole.run { running in
            (1...20).forEach { running.model.append(.result, "line \($0)") }
            #expect(running.output.last == "line 20")
            running.send(pageUp)
            #expect(running.output.first == "line 8")

            running.model.append(.result, "line 21")
            #expect(running.output.first == "line 8")
            #expect(running.statusLine.contains("1 new line below"))

            // A lone escape byte is only the Escape key once nothing has followed it.
            running.send(esc)
            await waitUntil("the output to be back at the bottom") { running.output.last == "line 21" }
            #expect(!running.statusLine.contains("Scrolled back"))
        }
    }

    @Test("The wheel scrolls a row at a time, and stops at the ends")
    func wheel() async throws {
        try await RunningConsole.run { running in
            (1...9).forEach { running.model.append(.result, "line \($0)") }
            running.send("\(esc)[<64;1;1M")
            #expect(running.output.first == "line 2")
            running.send(String(repeating: "\(esc)[<64;1;1M", count: 5))
            #expect(running.output.first == "line 1")
            running.send("\(esc)[<65;1;1M")
            #expect(running.output.first == "line 2")
        }
    }

    @Test("Resizing the window lays everything out again")
    func resizing() async throws {
        try await RunningConsole.run { running in
            running.terminal.size = (40, 6)
            running.terminal.onInput?(.resized)
            #expect(running.console.frame?.rows.count == 6)
        }
    }

    @Test("Making the window tall enough to show everything stops it being scrolled back")
    func resizingWhileScrolledBack() async throws {
        try await RunningConsole.run { running in
            (1...20).forEach { running.model.append(.result, "line \($0)") }
            running.send(pageUp)
            #expect(running.statusLine.contains("Scrolled back"))

            running.terminal.size = (80, 40)
            running.terminal.onInput?(.resized)
            #expect(running.rows.contains("line 20"))
            #expect(running.rows.last?.contains("Scrolled back") == false)

            // New output isn't counted as hidden below, and shows.
            running.model.append(.result, "line 21")
            let rows = running.rows
            #expect(rows.contains("line 21"))
            #expect(rows.last?.contains("Scrolled back") == false)
        }
    }

    // MARK: Completing

    private func offerGlobals(_ names: String, in running: RunningConsole) {
        running.hammerspoon.results["globals"] = .value(names, imagePNG: nil)
    }

    @Test("Tab opens a menu, which the arrows move in and Return accepts from")
    func completionMenu() async throws {
        try await RunningConsole.run { running in
            offerGlobals(#"["alpha1", "alpha2", "alpha3"]"#, in: running)
            running.send("al\t")
            await waitUntil("the menu") { running.model.completion.menu != nil }
            #expect(running.inputLine == "hs2> alpha")
            #expect(running.rows.contains { $0.contains("│ alpha2 │") })

            running.send("\(down)\(down)\(up)\r")
            #expect(running.inputLine == "hs2> alpha2")
            #expect(running.model.completion.menu == nil)
            #expect(running.hammerspoon.evaluated.isEmpty)
        }
    }

    @Test("Escape closes the menu, and so does moving the cursor", arguments: [esc, "\(esc)[D"])
    func closingMenu(key: String) async throws {
        try await RunningConsole.run { running in
            offerGlobals(#"["alpha1", "alpha2"]"#, in: running)
            running.send("al\t")
            await waitUntil("the menu") { running.model.completion.menu != nil }
            running.send(key)
            await waitUntil("the menu to close") { running.model.completion.menu == nil }
            #expect(running.model.editor.text == "alpha")
        }
    }

    @Test("A completion that arrives after the input's changed is dropped")
    func staleCompletion() async throws {
        try await RunningConsole.run { running in
            // Working out what follows "obj." asks Hammerspoon 2, which doesn't answer yet.
            running.send("obj.\t")
            await waitUntil("the question") { !running.hammerspoon.evaluated.isEmpty }
            running.send("x")
            // The first question is obj's type, and the second its names.
            running.hammerspoon.finish(running.hammerspoon.evaluated[0], .value("[]", imagePNG: nil))
            await waitUntil("the second question") { running.hammerspoon.evaluated.count == 2 }
            running.hammerspoon.finish(running.hammerspoon.evaluated[1], .value(#"["frame"]"#, imagePNG: nil))
            for _ in 0..<20 { await Task.yield() }
            #expect(running.model.editor.text == "obj.x")
            #expect(running.model.completion.menu == nil)
        }
    }

    @Test("Escape stops a completion that's still being worked out")
    func escapeWhileCompleting() async throws {
        try await RunningConsole.run { running in
            running.send("obj.\t")
            await waitUntil("the question") { !running.hammerspoon.evaluated.isEmpty }
            // Escape twice, as the first is known to be the Escape key straight away.
            running.send(esc + esc)
            running.hammerspoon.finish(running.hammerspoon.evaluated[0], .value("[]", imagePNG: nil))
            await waitUntil("the second question") { running.hammerspoon.evaluated.count == 2 }
            running.hammerspoon.finish(running.hammerspoon.evaluated[1], .value(#"["frame"]"#, imagePNG: nil))
            for _ in 0..<20 { await Task.yield() }
            #expect(running.model.editor.text == "obj.")
        }
    }

    @Test("Tab beeps, changing nothing, with the cursor away from the end or something selected")
    func tabAwayFromEnd() async throws {
        try await RunningConsole.run { running in
            running.send("obj.fr\(esc)[D\(esc)[D\t")
            await waitUntil("the beep") { running.terminal.output.contains("\u{7}") }
            #expect(running.model.editor.text == "obj.fr")
            #expect(running.model.editor.cursor == 4)
            #expect(running.hammerspoon.evaluated.isEmpty)
            #expect(running.model.completion.menu == nil)
        }
    }

    // MARK: Searching history

    private let controlR = "\u{12}"
    private let controlS = "\u{13}"

    @Test("^R searches history: typing narrows a menu with the newest at the bottom, and Return takes the highlighted one")
    func searchBackward() async throws {
        try await RunningConsole.run { running in
            running.send("alpha\rbeta\ralpine\r\(controlR)")
            #expect(running.inputLine == "bck-i-search> Search history")
            #expect(running.statusLine.contains("^R older · ^S newer"))

            running.send("AL")
            #expect(running.inputLine == "bck-i-search> AL")
            let rows = running.rows
            let alpha = try #require(rows.firstIndex { $0.contains("│ alpha  │") })
            let alpine = try #require(rows.firstIndex { $0.contains("│ alpine │") })
            #expect(alpha < alpine)
            #expect(!rows.contains { $0.contains("│ beta") })
            #expect(running.model.historySearch?.selected?.entry == "alpine")

            running.send("\(controlR)\r")
            #expect(running.inputLine == "hs2> alpha")
            #expect(running.model.historySearch == nil)

            // The arrows carry on through history from what was found.
            running.send(down)
            #expect(running.inputLine == "hs2> beta")
        }
    }

    @Test("^S searches forward from the oldest entry, beeps at the newest, and ^R turns back")
    func searchForward() async throws {
        try await RunningConsole.run { running in
            running.send("one\rtwo\r\(controlS)")
            #expect(running.inputLine == "fwd-i-search> Search history")
            #expect(running.model.historySearch?.selected?.entry == "one")
            running.send(controlS)
            #expect(running.model.historySearch?.selected?.entry == "two")
            running.send(controlS)
            await waitUntil("the beep") { running.terminal.output.contains("\u{7}") }
            running.send(controlR)
            #expect(running.inputLine == "bck-i-search> Search history")
            #expect(running.model.historySearch?.selected?.entry == "one")
        }
    }

    @Test("Escape ends a search, putting back what was typed before it")
    func cancelSearch() async throws {
        try await RunningConsole.run { running in
            running.send("one\rdraft\(controlR)o")
            running.send(esc)
            await waitUntil("the search to end") { running.model.historySearch == nil }
            #expect(running.inputLine == "hs2> draft")
        }
    }

    @Test("Other keys take the highlighted entry, then do what they usually do")
    func otherKeysAccept() async throws {
        try await RunningConsole.run { running in
            running.send("one\r\(controlR)\u{1}X")
            #expect(running.model.historySearch == nil)
            #expect(running.model.editor.text == "Xone")
        }
    }

    @Test("A search that finds nothing says so, and Return puts back what was typed before it")
    func searchFindsNothing() async throws {
        try await RunningConsole.run { running in
            running.send("one\rdraft\(controlR)zz")
            #expect(running.statusLine.contains("Nothing in history matches"))
            #expect(!running.rows.contains { $0.contains("│") })
            running.send("\r")
            #expect(running.inputLine == "hs2> draft")
        }
    }

    @Test("Searching with no history says there's nothing to search")
    func searchWithoutHistory() async throws {
        try await RunningConsole.run { running in
            running.send(controlR)
            #expect(running.statusLine.contains("Nothing's been evaluated yet"))
        }
    }

    @Test("Tab beeps when there's nothing to complete")
    func beeps() async throws {
        try await RunningConsole.run { running in
            running.send("zzz\t")
            await waitUntil("the beep") { running.terminal.output.contains("\u{7}") }
            #expect(running.model.editor.text == "zzz")
        }
    }
}

// MARK: - Plain mode

@Suite("hs2 evaluating a line at a time")
@MainActor struct HS2PlainModeTests {
    /// Runs plain mode with canned results.
    /// - Returns: Everything it printed, with where each line went, and the exit status
    private func run(_ lines: [String], isInteractive: Bool = false) async -> (printed: [String], status: Int32) {
        var printed: [String] = []
        var remaining = lines[...]
        let mode = PlainMode(isInteractive: isInteractive,
                             evaluate: { code in
                                 switch code {
                                 case "throw": .javaScriptError("Error: oops")
                                 case "lost": .transportError("not connected")
                                 default: .value(code, imagePNG: nil)
                                 }
                             },
                             printLine: { printed.append("out: \($0)") },
                             printError: { printed.append("error: \($0)") },
                             printFailure: { printed.append("stderr: \($0)") })
        let status = await mode.run { remaining.popFirst() }
        return (printed, status)
    }

    @Test("Results are printed, leaving out undefined and blank lines")
    func results() async {
        let (printed, status) = await run(["  1 ", "", "undefined", "2"])
        #expect(printed == ["out: 1", "out: 2"])
        #expect(status == 0)
    }

    @Test("A script's later lines still run after one throws, and the exit status is 65")
    func javaScriptErrors() async {
        let (printed, status) = await run(["throw", "2"])
        #expect(printed == ["error: Error: oops", "out: 2"])
        #expect(status == 65)
    }

    @Test("A script stops when Hammerspoon 2 can't be reached, and the exit status is 1")
    func transportErrors() async {
        let (printed, status) = await run(["1", "lost", "2"])
        #expect(printed == ["out: 1", "stderr: Error: not connected"])
        #expect(status == 1)
    }

    @Test("For a person, errors don't stop it or change the exit status")
    func interactive() async {
        let (printed, status) = await run(["throw", "lost", "2"], isInteractive: true)
        #expect(printed == ["error: Error: oops", "error: not connected", "out: 2"])
        #expect(status == 0)
    }
}

// MARK: - The hs2 tool

@Suite("The hs2 tool")
struct HS2ToolTests {
    @Test("hs2 runs from the app bundle", arguments: [
        ("--version", "hs2 ", Int32(0)),
        ("--help", "EXIT STATUS", 0),
        ("--bogus", "error: ", 1),
    ])
    func options(option: String, expected: String, status: Int32) throws {
        let process = Process()
        process.executableURL = Bundle.main.url(forAuxiliaryExecutable: "hs2")
        process.arguments = [option]
        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = try #require(try pipe.fileHandleForReading.readToEnd())
        process.waitUntilExit()
        #expect(String(decoding: output, as: UTF8.self).contains(expected))
        #expect(process.terminationStatus == status)
    }

    /// A new, empty folder for a test, removed when `body` returns
    private func withTemporaryFolder(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("HS2ToolTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    @Test("api.json is found in the app bundle, run directly or through a symlink like the one installBinary() makes")
    func findsAPIJSON() throws {
        let hs2 = try #require(Bundle.main.url(forAuxiliaryExecutable: "hs2"))
        let apiJSON = try #require(Bundle.main.url(forResource: "api", withExtension: "json"))
        #expect(findAPIJSON(executableURL: hs2)?.resolvingSymlinksInPath() == apiJSON.resolvingSymlinksInPath())

        try withTemporaryFolder { folder in
            let link = folder.appendingPathComponent("hs2")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: hs2)
            #expect(findAPIJSON(executableURL: link)?.resolvingSymlinksInPath() == apiJSON.resolvingSymlinksInPath())
        }
    }

    @Test("An app bundle without api.json has none")
    func noAPIJSON() throws {
        try withTemporaryFolder { folder in
            let macOS = folder.appendingPathComponent("Empty.app/Contents/MacOS")
            try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
            let hs2 = macOS.appendingPathComponent("hs2")
            try Data().write(to: hs2)
            #expect(findAPIJSON(executableURL: hs2) == nil)
        }
    }
}
