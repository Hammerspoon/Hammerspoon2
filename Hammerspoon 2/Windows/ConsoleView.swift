//
//  ConsoleView.swift
//  Hammerspoon 2
//
//  Created by Chris Jones on 07/10/2025.
//

import SwiftUI
import AppKit
import JavaScriptCore
import UniformTypeIdentifiers

class ConsoleViewModel: WindowAccessorDelegate {
    /// Applies `alpha` as soon as the window attaches, in case it becomes available
    /// after `alpha` has already been set (or vice versa).
    weak var window: NSWindow? {
        didSet {
            applyAlpha()
            AppWindows.shared.consoleWindow = window
        }
    }
    var alpha: CGFloat = 1.0 {
        didSet { applyAlpha() }
    }

    private func applyAlpha() {
        window?.alphaValue = alpha
    }
}

/// Focuses the console's search field. Wraps the closure so the focused value is Equatable:
/// a bare closure can't be compared, so SwiftUI would treat every update as a change. The
/// action always does the same thing, so any two instances compare equal.
@_documentation(visibility: private)
struct ConsoleSearchFocusAction: Equatable {
    let perform: () -> Void

    func callAsFunction() { perform() }

    static func == (lhs: Self, rhs: Self) -> Bool { true }
}

extension FocusedValues {
    /// Focuses the console's search field, while the console is the key window.
    @Entry var focusConsoleSearch: ConsoleSearchFocusAction?
}

/// Edit > Find…, which focuses the console's search field. It's disabled unless the console is the key window.
@_documentation(visibility: private)
struct ConsoleFindCommand: View {
    @FocusedValue(\.focusConsoleSearch) private var focusConsoleSearch

    var body: some View {
        Button("Find…") {
            focusConsoleSearch?()
        }
        .keyboardShortcut("f", modifiers: .command)
        .disabled(focusConsoleSearch == nil)
    }
}

@_documentation(visibility: private)
struct ConsoleView: View {
    @State private var settingsManager = SettingsManager.shared

    @State var evalString: String = ""
    @State var evalHistory: [String] = []
    @State var evalIndex: Int = -1

    /// Non-nil while a completion session is active (user keeps pressing Tab).
    @State var activeCompletion: ConsoleCompletionEngine.Result?
    @State var completionCycleIndex: Int = 0
    @State var textSelection: TextSelection?

    @State var searchString: String = ""
    @State var searchPresented: Bool = true
    @FocusState private var searchFocused: Bool
    @FocusState private var evalFocused: Bool

    @State var saveError: String?
    @State var showSaveError: Bool = false

    @Environment(\.dismissWindow) var dismissWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.locale) var locale
    @Environment(\.timeZone) var timeZone
    @Environment(\.calendar) var calendar

    @AppStorage("minimumLogLevel") var minimumLogLevel: HammerspoonLogType = .Debug

    // @State keeps this instance stable across body re-evaluations, which can otherwise
    // reconstruct ConsoleView (and a plain stored property along with it) while the
    // window accessor below keeps pointing at the original instance via its own @State.
    @State private var viewModel = ConsoleViewModel()

    /// The entries the log display is showing, for Copy Logs
    private var displayedEntries: [HammerspoonLogEntry] {
        ConsoleLogView.displayedEntries(minimumLevel: minimumLogLevel, searchString: searchString)
    }

    private var logFormat: ConsoleLogFormat {
        ConsoleLogFormat(locale: locale, timeZone: timeZone, calendar: calendar)
    }

    fileprivate func handleUpArrow() -> KeyPress.Result {
        guard !evalHistory.isEmpty else { return .ignored }
        switch evalIndex {
        case -1:
            // Start walking up the history
            evalIndex = evalHistory.count - 1
        case 0:
            // We can go no further, evalIndex has taken us to the start of history
            return .ignored
        default:
            evalIndex -= 1
        }
        evalString = evalHistory[evalIndex]
        // The system's default up-arrow action (move cursor to start) fires before this
        // handler runs. Override it by explicitly placing the cursor at the end.
        textSelection = TextSelection(range: evalString.endIndex..<evalString.endIndex)
        return .handled
    }

    fileprivate func handleDownArrow() -> KeyPress.Result {
        switch evalIndex {
        case -1:
            // We're not in history yet, pressing down here has no effect
            return .ignored
        case evalHistory.count - 1:
            // We've reached the end of history, return to emptiness
            evalString = ""
            evalIndex = -1
            textSelection = nil
            return .handled
        default:
            evalIndex += 1
        }
        evalString = evalHistory[evalIndex]
        textSelection = TextSelection(range: evalString.endIndex..<evalString.endIndex)
        return .handled
    }

    /// If `evalString` contains a call with parameters starting at `completionOffset`,
    /// selects the first parameter so the user can immediately type its value.
    /// Always writes to `textSelection` — sets nil when there is no parameter to select,
    /// which causes the cursor to move to the end of the new text.
    private func selectFirstParam(completionOffset: Int) {
        let s = evalString
        guard completionOffset < s.count,
              let openParen = s[s.index(s.startIndex, offsetBy: completionOffset)...].firstIndex(of: "(")
        else { textSelection = nil; return }
        let afterOpen = s.index(after: openParen)
        // Empty parens — nothing to select, move cursor to end.
        guard afterOpen < s.endIndex, s[afterOpen] != ")" else { textSelection = nil; return }
        let end = s[afterOpen...].firstIndex(where: { $0 == "," || $0 == ")" }) ?? s.endIndex
        textSelection = TextSelection(range: afterOpen..<end)
    }

    fileprivate func handleTab() -> KeyPress.Result {
        if let active = activeCompletion {
            // Subsequent Tab presses cycle through the candidate list.
            completionCycleIndex = (completionCycleIndex + 1) % active.candidates.count
            evalString = active.inputPrefix + active.prefix + active.candidates[completionCycleIndex].completion
            selectFirstParam(completionOffset: active.inputPrefix.count + active.prefix.count)
            return .handled
        }

        guard let result = ConsoleCompletionEngine.shared.complete(input: evalString) else {
            NSSound.beep()
            return .handled
        }

        if result.isUnique {
            evalString = result.inputPrefix + result.prefix + result.candidates[0].completion
            selectFirstParam(completionOffset: result.inputPrefix.count + result.prefix.count)
            // No cycling state needed for a unique match.
            return .handled
        }

        // Multiple candidates: fill to the longest common prefix and print all options.
        let lcp = result.longestCommonPrefix
        evalString = result.inputPrefix + result.prefix + lcp
        textSelection = nil   // move cursor to end

        AKAutocomplete(result.displayString)

        // Enter cycling state so the next Tab cycles through candidates.
        activeCompletion = result
        completionCycleIndex = -1
        return .handled
    }

    fileprivate func handleSubmit() {
        // Echo the command
        AKInfo("> \(evalString)")

        evalHistory.append(evalString)
        evalIndex = -1
        // Format with the same inspector console.log() uses, so results look the same either way.
        // undefined is skipped, as it's what statements and thrown exceptions evaluate to.
        if let result = JSEngine.shared.evalValue(evalString), !result.isUndefined {
            AKConsole(NodeUtil.inspect(result), imagePNG: Self.thumbnail(of: result))
        }
        evalString = ""
    }

    /// The largest thumbnail the Console shows for an image result, in pixels across or down.
    /// The log shows thumbnails at half their size in pixels, so they're sharp on Retina displays.
    static let resultThumbnailPixelSize = 128

    /// A thumbnail of an evaluation's result, if it's an image
    /// - Parameter result: The result
    /// - Returns: The thumbnail as PNG, or nil if the result isn't an image
    static func thumbnail(of result: JSValue) -> Data? {
        guard result.isObject, let image = result.toObjectOf(HSImage.self) as? HSImage else { return nil }
        return image.thumbnailPNGData(maxPixelSize: resultThumbnailPixelSize)
    }

    var body: some View {
        VStack {
            // This is just a neat place to hide a view that populates viewModel.window
            NSWindowAccessor(delegate: viewModel)
                .frame(width: 0, height: 0)

            ConsoleLogView(minimumLevel: minimumLogLevel, searchString: searchString)

            TextField(">", text: $evalString, selection: $textSelection, prompt: Text("Javascript: >"), axis: .vertical)
                .focused($evalFocused)
                .padding()
                .onKeyPress(keys: [.upArrow], phases: .up, action: { _ in
                    activeCompletion = nil
                    return handleUpArrow()
                })
                .onKeyPress(keys: [.downArrow], phases: .up, action: { _ in
                    activeCompletion = nil
                    return handleDownArrow()
                })
                .onKeyPress(keys: [.tab], phases: .down, action: { _ in
                    return handleTab()
                })
                .onChange(of: evalString) { _, newValue in
                    // Any edit that isn't a completion or the LCP fill cancels the cycling session.
                    if let active = activeCompletion {
                        let isCandidate = active.candidates.contains(where: {
                            active.inputPrefix + active.prefix + $0.completion == newValue
                        })
                        let isLCP = newValue == active.inputPrefix + active.prefix + active.longestCommonPrefix
                        if !isCandidate && !isLCP {
                            activeCompletion = nil
                        }
                    }
                }
                .onSubmit {
                    activeCompletion = nil
                    handleSubmit()
                }
        }
        .onAppear {
            // Focus the eval field each time the Console is opened. Otherwise a new window focuses the
            // log, and a reopened one whatever had focus when it was closed, as SwiftUI keeps the window.
            // This doesn't run when an open Console is brought forward, so that keeps its focus.
            //
            // It has to wait for the window to be shown, which happens later in the call that's running
            // now: AppKit then focuses the first view that accepts it (the log), which would override
            // this (and .defaultFocus).
            Task { @MainActor in
                evalFocused = true
            }
        }
        .onChange(of: settingsManager.consoleAlpha, initial: true) {
            // viewModel.alpha applies itself once the window attaches, so this is safe
            // even if the window accessor hasn't populated viewModel.window yet.
            viewModel.alpha = min(max(settingsManager.consoleAlpha, 0.2), 1.0)
        }
        .toolbar(id: "console-toolbar") {
            ToolbarItem(id: "minimumLogLevel") {
                Picker("Minimum log level", selection: $minimumLogLevel) {
                    ForEach(HammerspoonLogType.allCases.filter { $0 != .Autocomplete }) { item in
                        Text(item.asString)
                    }
                }
            }

            ToolbarSpacer(.flexible)

            ToolbarItem(id: "saveLogs") {
                Button("Save Logs", systemImage: "arrow.down.document") {
                    let savePanel = NSSavePanel()
                    savePanel.allowedContentTypes = [.plainText]
                    savePanel.nameFieldStringValue = "hammerspoon-console-\(Date().timeIntervalSince1970).txt"
                    savePanel.begin { response in
                        if response == .OK, let url = savePanel.url {
                            let format = logFormat
                            let logText = HammerspoonLog.shared.entries(minimumLevel: minimumLogLevel)
                                .filter { $0.logType != .Autocomplete }
                                .map { format.line(for: $0) }
                                .joined(separator: "\n")
                            do {
                                // NSSavePanel has already confirmed any overwrite with the user
                                try logText.write(to: url, atomically: true, encoding: .utf8)
                            } catch {
                                saveError = error.localizedDescription
                                showSaveError = true
                            }
                        }
                    }
                }
                .help("Save logs to file - ⌘S")
                .keyboardShortcut(.init("s"), modifiers: .command)
            }
            ToolbarItem(id: "copyVisibleLogs") {
                Button("Copy Logs", systemImage: "document.on.document") {
                    let format = logFormat
                    let logText = displayedEntries
                        .map { format.line(for: $0) }
                        .joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(logText, forType: .string)
                }
                .help("Copy logs - ⌘⇧C")
                .keyboardShortcut(.init("c"), modifiers: [.command, .shift])
            }
            ToolbarItem(id: "clearLogs") {
                Button("Clear Logs", systemImage: "trash") {
                    HammerspoonLog.shared.clearLog()
                }
                .help("Clear logs - ⌘K")
                .keyboardShortcut(.init("k"), modifiers: .command)
            }

            ToolbarSpacer(.flexible)

            ToolbarItem(id: "reload") {
                Button("Reload Config", systemImage: "arrow.clockwise") {
                    try? ManagerManager.shared.reload()
                }
                .help("Reload configuration - ⌘R")
                .keyboardShortcut(.init("r"), modifiers: .command)
            }
            ToolbarItem(id: "docs") {
                Button("Open Documentation", systemImage: "questionmark") {
                    JSEngine.shared.eval("hs.docs.show()")
                }
                .help("Open documentation - ⌘?")
                .keyboardShortcut(.init("?"), modifiers: .command)
            }
            ToolbarItem(id: "settings") {
                Button("Settings", systemImage: "gear") {
                    openSettings()
                }
                .help("Settings - ⌘,")
            }
        }
        .alert("Save Failed", isPresented: $showSaveError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(saveError ?? "Unknown error")
        }
        .searchable(text: $searchString, isPresented: $searchPresented, prompt: "Search - ⌘F")
        .searchFocused($searchFocused)
        // Lets Edit > Find… (ConsoleFindCommand) focus the search field. A scene value rather than
        // .focusedValue, so it's available whichever view in the console has focus.
        .focusedSceneValue(\.focusConsoleSearch, ConsoleSearchFocusAction {
            searchFocused = true
        })
        .handlesExternalEvents(preferring: ["closeConsole"], allowing: [])
        .onOpenURL { url in
            if let command = url.host(percentEncoded: false) {
                switch command {
                case "openConsole":
                    // SwiftUI opens the window for us, but leaves it behind other apps if
                    // activation is refused (e.g. `open hammerspoon2://openConsole` from a script)
                    AppWindows.shared.raiseConsole()
                case "closeConsole":
                    Task { @MainActor in
                        dismissWindow(id: "console")
                    }
                default:
                    AKError("Unknown command: \(command)")
                }
            } else {
                AKError("Unknown console event: \(url)")
            }
        }
    }
}

#Preview {
    ConsoleView()
}
