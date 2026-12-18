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
    @State var history = JSInputHistory()

    /// Turns Tab presses into completions, shared with hs2's interactive mode.
    @State var completion = JSCompletionSession(engine: ConsoleCompletionEngine.shared)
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
        guard let entry = history.previous() else { return .ignored }
        evalString = entry
        // The system's default up-arrow action (move cursor to start) fires before this
        // handler runs. Override it by explicitly placing the cursor at the end.
        textSelection = TextSelection(range: evalString.endIndex..<evalString.endIndex)
        return .handled
    }

    fileprivate func handleDownArrow() -> KeyPress.Result {
        guard let entry = history.next() else { return .ignored }
        evalString = entry
        textSelection = entry.isEmpty ? nil : TextSelection(range: evalString.endIndex..<evalString.endIndex)
        return .handled
    }

    /// The input field, for completion to edit
    private var completionField: JSCompletionField {
        JSCompletionField(text: { evalString }, apply: apply)
    }

    /// Edits the input as completion says to.
    private func apply(_ edit: JSCompletionEdit) {
        switch edit {
        case .none:
            NSSound.beep()
        case .ignored:
            break
        case .complete(let text, let selection):
            evalString = text
            // Selecting the first parameter lets the user type its value straight away;
            // with no parameter to select, nil moves the cursor to the end.
            textSelection = selection.map { range in
                let start = text.index(text.startIndex, offsetBy: range.lowerBound)
                let end = text.index(text.startIndex, offsetBy: range.upperBound)
                return TextSelection(range: start..<end)
            }
        case .showMenu(let text):
            evalString = text
            textSelection = nil   // move cursor to end
        }
    }

    /// Handles the keys that work the completion menu while it's open: the arrows, PgUp, PgDn, Home
    /// and End move its highlight, Return accepts, and Escape closes it. Keys that move the cursor close it too,
    /// since completions go at the end.
    fileprivate func handleCompletionMenuKey(_ press: KeyPress) -> KeyPress.Result {
        guard completion.menu != nil else {
            // A completion could still be being worked out.
            if press.key == .escape { completion.cancel() }
            return .ignored
        }
        switch press.key {
        case .upArrow:
            completion.moveHighlight(by: -1)
        case .downArrow:
            completion.moveHighlight(by: 1)
        case .pageUp:
            completion.moveHighlight(by: 1 - ConsoleCompletionPopup.maxVisibleItems, wrapping: false)
        case .pageDown:
            completion.moveHighlight(by: ConsoleCompletionPopup.maxVisibleItems - 1, wrapping: false)
        case .home:
            completion.highlightFirst()
        case .end:
            completion.highlightLast()
        case .return where !press.modifiers.contains(.option):
            completion.accept(in: completionField)
        case .escape:
            completion.cancel()
        default:
            completion.cancel()
            return .ignored
        }
        return .handled
    }

    /// Whether a selection is just the cursor, at the end of the text
    /// - Parameters:
    ///   - selection: The selection. Nil puts the cursor at the end.
    ///   - text: The text it's in
    /// - Returns: Whether it's an empty selection at the end of `text`
    static func isInsertionPoint(_ selection: TextSelection?, atEndOf text: String) -> Bool {
        guard let selection else { return true }
        guard case .selection(let range) = selection.indices else { return false }
        return range.isEmpty && range.lowerBound == text.endIndex
    }

    /// How far across to put the completion menu, so its items line up under the name being
    /// completed, as near as can be told without the text field's own layout.
    private func completionPopupIndent(for menu: JSCompletionMenu) -> CGFloat {
        let textBefore = String(evalString.prefix(menu.stemOffset))
        // Text fields lay out in the system font. The field's text starts about 22 points in, and
        // the popup's items about 10 points into it.
        let width = (textBefore as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize)]).width
        return max(min(width + 12, 400), 0)
    }

    fileprivate func handleSubmit() {
        // Echo the command
        AKInfo("> \(evalString)")

        history.add(evalString)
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
                // The completion menu goes just above the input field, over the bottom of the log.
                .overlay(alignment: .bottomLeading) {
                    if let menu = completion.menu {
                        ConsoleCompletionPopup(menu: menu) { index in
                            completion.accept(in: completionField, highlighting: index)
                        }
                        .padding(.leading, completionPopupIndent(for: menu))
                    }
                }

            TextField(">", text: $evalString, selection: $textSelection, prompt: Text("Javascript: >"), axis: .vertical)
                .focused($evalFocused)
                .padding()
                .onKeyPress(keys: [.upArrow, .downArrow, .return, .escape, .leftArrow, .rightArrow,
                                   .pageUp, .pageDown, .home, .end],
                            phases: .down, action: handleCompletionMenuKey)
                .onKeyPress(keys: [.upArrow], phases: .up, action: { _ in
                    // The menu used the arrow on its way down.
                    guard completion.menu == nil else { return .handled }
                    return handleUpArrow()
                })
                .onKeyPress(keys: [.downArrow], phases: .up, action: { _ in
                    guard completion.menu == nil else { return .handled }
                    return handleDownArrow()
                })
                // Shift-Tab can arrive as the backtab character rather than Tab with Shift.
                .onKeyPress(keys: [.tab, KeyEquivalent("\u{19}")], phases: .down, action: { press in
                    let isBackTab = press.key != .tab || press.modifiers.contains(.shift)
                    // Completions go at the end, so with the cursor anywhere else, or something
                    // selected, Tab beeps rather than changing text away from the cursor.
                    if completion.menu == nil, !Self.isInsertionPoint(textSelection, atEndOf: evalString) {
                        guard !isBackTab else { return .ignored }
                        NSSound.beep()
                        return .handled
                    }
                    // Shift-Tab with no menu moves the focus, as usual.
                    return completion.pressTab(in: completionField, backwards: isBackTab) ? .handled : .ignored
                })
                .onChange(of: evalString) { _, newValue in
                    // The menu narrows to what's typed, or closes when the input no longer fits it.
                    completion.inputDidChange(newValue)
                }
                .onChange(of: textSelection) { _, newValue in
                    // Completions go at the end, so moving the cursor anywhere else, e.g. by
                    // clicking or dragging in the field, closes the menu, as the arrow keys do.
                    if !Self.isInsertionPoint(newValue, atEndOf: evalString) {
                        completion.cancel()
                    }
                }
                .onSubmit {
                    completion.cancel()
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
