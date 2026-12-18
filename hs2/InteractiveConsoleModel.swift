//
//  InteractiveConsoleModel.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  What the interactive console shows: its output, the input line, and the state of the connection.
//  InteractiveConsole.swift turns keys into changes to it, and draws it.
//

import Foundation
#if HS2_TESTS
// The tests compile this file too, and get the types it shares with Hammerspoon 2 from the app.
@testable import Hammerspoon_2
#endif

/// Something that happened to hs2's connection.
nonisolated enum ConnectionEvent: Sendable {
    /// The broker pushed a message
    case broker(HSIPCBrokerToClient)
    /// The connection to the broker was lost, so nothing more can be evaluated
    case connectionLost(String)
}

/// What the interactive console shows, and what it does with the user's input.
@MainActor final class InteractiveConsoleModel {
    /// The most lines of output kept; older ones are dropped.
    static let maxLines = 2000
    /// How long an evaluation takes before the console says it's waiting for it
    static let waitingDelay = Duration.milliseconds(500)

    private(set) var lines: [ConsoleLine] = []
    /// What the user is typing.
    var editor = LineEditor() {
        didSet {
            if editor.text != oldValue.text {
                completion.inputDidChange(editor.text)
            }
            // Completions go at the end, so moving away from it closes their menu.
            if editor.cursor != editor.characters.count || editor.selection != nil {
                completion.cancel()
            }
            onChange?()
        }
    }
    private(set) var isHostConnected = true {
        didSet { onChange?() }
    }
    /// Whether an evaluation is taking long enough that the user should be told
    private(set) var isWaiting = false {
        didSet { onChange?() }
    }
    /// Tab completion of the input line, and its menu
    let completion: JSCompletionSession
    /// The search of the history that ^R or ^S started, while there is one
    private(set) var historySearch: JSHistorySearch? {
        didSet { onChange?() }
    }
    /// What's being searched for, typed into the input line in place of the input while searching
    private(set) var searchQuery = LineEditor()
    /// Called after anything the console shows changes.
    var onChange: (() -> Void)?
    /// Called when Tab finds nothing to complete.
    var onBeep: (() -> Void)?

    private var nextLineID = 0
    private var history = JSInputHistory()
    /// The input as it was before searching the history, which cancelling the search puts back
    private var inputBeforeSearch = LineEditor()
    private let evaluate: Evaluator
    /// Submitted input waiting to be evaluated, in order.
    private let submissions: AsyncStream<String>
    private let submissionsContinuation: AsyncStream<String>.Continuation

    /// Creates the model.
    /// - Parameters:
    ///   - apiData: What completion knows from api.json, if it could be read
    ///   - evaluate: Evaluates JavaScript in Hammerspoon 2
    init(apiData: APICompletionData?, evaluate: @escaping Evaluator) {
        self.evaluate = evaluate
        self.completion = JSCompletionSession(engine: JSCompletionEngine(reflector: RemoteCompletionReflector(evaluate: evaluate),
                                                                         apiData: apiData))
        (submissions, submissionsContinuation) = AsyncStream.makeStream(bufferingPolicy: .unbounded)
    }

    // MARK: Output

    func append(_ kind: ConsoleLine.Kind, _ text: String, imagePNG: Data? = nil) {
        // The ID doubles as the thumbnail's, which kitty's protocol needs to be at least 1.
        nextLineID += 1
        let thumbnail = imagePNG.flatMap { TerminalThumbnail(png: [UInt8]($0), id: UInt32(truncatingIfNeeded: nextLineID)) }
        lines.append(ConsoleLine(id: nextLineID, kind: kind, text: text, thumbnail: thumbnail))
        if lines.count > Self.maxLines {
            lines.removeFirst(lines.count - Self.maxLines)
        }
        onChange?()
    }

    /// Shows a log message, labelled with its level.
    func append(_ logType: HammerspoonLogType, _ text: String) {
        append(.log(label: logType.label, color: logType.color), text)
    }

    /// Clears the output, as the Console's Clear Logs does.
    func clear() {
        lines.removeAll()
        onChange?()
    }

    /// Shows something that happened to the connection.
    /// - Parameter event: What happened
    func handle(_ event: ConnectionEvent) {
        switch event {
        case .broker(.log(let level, let text)):
            guard let logType = HammerspoonLogType(rawValue: level) else { return }
            append(logType, text)
        case .broker(.hostStatus(let connected)):
            isHostConnected = connected
            append(.notice, connected ? "Hammerspoon 2 connected" : "Hammerspoon 2 disconnected")
        case .connectionLost(let reason):
            isHostConnected = false
            append(.error, "The connection to the Hammerspoon 2 IPC broker was lost: \(reason). Quit and run hs2 again to reconnect.")
        }
    }

    // MARK: Input

    /// Queues the input line for evaluation, as the Return key does.
    func submit() {
        completion.cancel()
        let code = editor.text.trimmingCharacters(in: .whitespacesAndNewlines)
        editor = LineEditor()
        guard !code.isEmpty else { return }
        history.add(code)
        append(.input, code)
        submissionsContinuation.yield(code)
    }

    /// Evaluates submitted input, one submission at a time so results arrive in order.
    /// Runs until the console closes.
    func evaluateSubmissions() async {
        for await code in submissions {
            let waiting = Task {
                try await Task.sleep(for: Self.waitingDelay)
                // The result can arrive just as the sleep ends.
                try Task.checkCancellation()
                isWaiting = true
            }
            let outcome = await evaluate(code)
            waiting.cancel()
            isWaiting = false

            switch outcome {
            case .value(let result, let imagePNG):
                // undefined is skipped, as the Console does, since it's what statements evaluate to.
                if result != "undefined" || imagePNG != nil {
                    append(.result, result, imagePNG: imagePNG)
                }
            case .javaScriptError(let message), .transportError(let message):
                append(.error, message)
            }
        }
    }

    /// Completes the input line, or while the completion menu is open, moves its highlight.
    ///
    /// Completions go at the end of the input, so with the cursor anywhere else, or something
    /// selected, Tab beeps rather than changing text away from the cursor.
    /// - Parameter backwards: Whether it's Shift-Tab, rather than Tab
    func tab(backwards: Bool = false) {
        if completion.menu == nil, editor.selection != nil || editor.cursor < editor.characters.count {
            if !backwards { onBeep?() }
            return
        }
        completion.pressTab(in: completionField, backwards: backwards)
    }

    /// Accepts the completion menu's highlighted item, as Return does while it's open.
    func acceptCompletion() {
        completion.accept(in: completionField)
    }

    /// The input line, for completion to edit
    private var completionField: JSCompletionField {
        JSCompletionField(text: { [self] in editor.text }, apply: { [self] edit in
            switch edit {
            case .none:
                onBeep?()
            case .ignored:
                break
            case .complete(let text, let selection):
                // As in the Console, a method's first parameter is selected, so typing replaces it.
                editor = LineEditor(text: text, selection: selection)
            case .showMenu(let text):
                editor = LineEditor(text: text)
            }
        })
    }

    /// Shows the previous history entry, as the up arrow does.
    func previousHistory() {
        completion.cancel()
        if let entry = history.previous() {
            editor = LineEditor(text: entry)
        }
    }

    /// Shows the next history entry, as the down arrow does.
    func nextHistory() {
        completion.cancel()
        if let entry = history.next() {
            editor = LineEditor(text: entry)
        }
    }

    // MARK: Searching history

    /// Starts searching the history, or while searching, steps to the next match one way, as ^R
    /// and ^S do. Each search starts with an empty query, matching everything.
    /// - Parameter direction: Which way to search: backward for ^R, forward for ^S
    func searchHistory(_ direction: JSHistorySearch.Direction) {
        guard historySearch != nil else {
            completion.cancel()
            inputBeforeSearch = editor
            searchQuery = LineEditor()
            historySearch = JSHistorySearch(history: history.entries, direction: direction)
            return
        }
        if historySearch?.step(direction) == false {
            onBeep?()
        }
    }

    /// Edits what's being searched for, as typing does while searching.
    /// - Parameter edit: The change to make to the query
    func editSearchQuery(_ edit: (inout LineEditor) -> Void) {
        guard historySearch != nil else { return }
        edit(&searchQuery)
        historySearch?.setQuery(searchQuery.text)
        onChange?()
    }

    /// Moves the search's highlight, as the arrow keys do while searching.
    /// - Parameter change: What to do to the search
    func moveSearchHighlight(_ change: (inout JSHistorySearch) -> Void) {
        guard var search = historySearch else { return }
        change(&search)
        historySearch = search
    }

    /// Ends the search, putting the highlighted match in the input line without evaluating it, as
    /// Return does while searching. Stepping through history with the arrows then carries on from
    /// it. With nothing matching, the input is put back as it was.
    func acceptHistorySearch() {
        guard let search = historySearch else { return }
        historySearch = nil
        if let match = search.selected {
            editor = LineEditor(text: match.entry)
            history.show(match.historyIndex)
        } else {
            editor = inputBeforeSearch
        }
    }

    /// Ends the search, putting the input back as it was before it, as Escape does while searching.
    func cancelHistorySearch() {
        guard historySearch != nil else { return }
        historySearch = nil
        editor = inputBeforeSearch
    }
}

/// Evaluates completion's JavaScript in Hammerspoon 2, over IPC.
@MainActor private struct RemoteCompletionReflector: JSCompletionReflecting {
    let evaluate: Evaluator

    func strings(evaluating javaScript: String) async -> [String]? {
        // hs.ipc sends non-string results as JSON.
        guard case .value(let json, _) = await evaluate(javaScript),
              let strings = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String] else { return nil }
        return strings
    }
}

// MARK: - Log levels

extension HammerspoonLogType {
    /// The level's name as hs2 shows it, padded so messages line up
    nonisolated var label: String {
        switch self {
        case .Garbage: return "GARBAGE"
        case .Debug:   return "DEBUG  "
        case .Info:    return "INFO   "
        case .Warning: return "WARNING"
        case .Error:   return "ERROR  "
        case .Console: return "JS     "
        case .Autocomplete: return "AUTOCMPL"
        }
    }

    /// The colour the level's label is shown in, matching hs2's plain output
    fileprivate var color: TerminalColor {
        switch self {
        case .Garbage, .Debug: return .magenta
        case .Info: return .blue
        case .Warning: return .yellow
        case .Error: return .red
        case .Console, .Autocomplete: return .green
        }
    }
}
