//
//  JSCompletion.swift
//  Hammerspoon 2
//
//  Tab completion and input history for the JavaScript prompts: the Console's input field,
//  and hs2's interactive mode.
//
//  This file is compiled into both Hammerspoon 2 and hs2, so it only uses Foundation (and
//  Observation, so SwiftUI can watch the completion menu), and spells out its isolation (the two
//  targets have different default isolation). Each side supplies a `JSCompletionReflecting` that
//  evaluates JavaScript in Hammerspoon 2: in-process for the Console, over IPC for hs2.
//

import Foundation
import Observation

private extension Character {
    /// Whether the character can be part of a JavaScript name
    nonisolated var isJavaScriptNameCharacter: Bool {
        isLetter || isNumber || self == "_" || self == "$"
    }
}

// MARK: - Evaluating JavaScript

/// Evaluates the JavaScript that completion uses to inspect live objects in Hammerspoon 2.
@MainActor protocol JSCompletionReflecting {
    /// Evaluates a JavaScript expression whose value is an array of strings.
    /// - Parameter javaScript: The expression to evaluate
    /// - Returns: The array's strings, or nil if it couldn't be evaluated or isn't an array
    func strings(evaluating javaScript: String) async -> [String]?
}

// MARK: - Results

/// The completions on offer for an input.
nonisolated struct JSCompletionResult: Equatable, Sendable {
    /// One completion on offer.
    struct Candidate: Equatable, Sendable {
        /// Bare name, used for stem filtering and LCP computation.
        let name: String
        /// What gets inserted into the input.
        let completion: String
    }

    /// Text that precedes the expression being completed (e.g. `"var x = "`).
    /// Must be prepended when writing back to the input.
    let inputPrefix: String
    /// The object expression plus a trailing dot (e.g. `"hs.screen."`).
    let prefix: String
    let stem: String
    let candidates: [Candidate]

    var isUnique: Bool { candidates.count == 1 }

    /// Longest common prefix across all candidate *names*, or the stem if that's longer: names
    /// match whatever their case, so `hs` and `HSColor` both match `hs` but share no prefix.
    var longestCommonPrefix: String {
        guard let first = candidates.first else { return stem }
        var lcp = first.name
        for c in candidates.dropFirst() {
            while !c.name.hasPrefix(lcp) { lcp = String(lcp.dropLast()) }
            if lcp.isEmpty { break }
        }
        return lcp.count < stem.count ? stem : lcp
    }

    /// The whole input with a candidate's completion in place of the stem.
    /// - Parameter candidate: The index of the candidate to use
    /// - Returns: The completed input
    func input(completingWith candidate: Int) -> String {
        inputPrefix + prefix + candidates[candidate].completion
    }

    /// The whole input with the candidates' longest common prefix in place of the stem.
    var inputCompletingCommonPrefix: String {
        inputPrefix + prefix + longestCommonPrefix
    }
}

// MARK: - Engine

/// Works out the completions for an input.
///
/// ## Completion strategy
///
/// | Input shape                    | Strategy                                          |
/// |-------------------------------|---------------------------------------------------|
/// | `scr`                         | JS reflection on the global object                |
/// | `hs.`                         | api.json members and sub-modules of `hs`          |
/// | `hs.screen.`                  | api.json module-level items for `hs.screen`       |
/// | `hs.screen.primary().`        | api.json return-type lookup → HSScreen instances  |
/// | `items[0].`                   | JS reflection on the object                       |
/// | `hs.screen.primary().next().` | No completion (nested call, too risky)            |
///
/// Expressions are only ever evaluated if they contain no calls or assignments, so completing doesn't
/// run the user's functions. Reading a property can still run its getter, e.g. load a module.
///
/// ## Formatting
///
/// Completions are formatted using api.json metadata:
/// - Properties → bare name (e.g. `frame`)
/// - 0-param methods → `name()` (e.g. `all()`)
/// - N-param methods → `name(p1, p2, …)` (e.g. `setMode(width, height, scale, frequency)`)
@MainActor final class JSCompletionEngine {
    /// The parsed api.json, or nil until it has loaded (completion then relies on reflection alone).
    var apiData: APICompletionData?

    private let reflector: any JSCompletionReflecting

    /// Creates an engine.
    /// - Parameters:
    ///   - reflector: Evaluates JavaScript in Hammerspoon 2
    ///   - apiData: The parsed api.json, if it's already loaded
    init(reflector: any JSCompletionReflecting, apiData: APICompletionData? = nil) {
        self.reflector = reflector
        self.apiData = apiData
    }

    /// Works out the completions for an input.
    /// - Parameter input: Everything in the input field
    /// - Returns: The completions, or nil if none can be offered
    func complete(input: String) async -> JSCompletionResult? {
        guard let dotIdx = input.lastIndex(of: ".") else {
            return await completeGlobalVariable(input: input)
        }

        let stem = String(input[input.index(after: dotIdx)...])

        // Extract only the expression fragment that ends at the last dot. This lets completion
        // work when the input contains a larger statement like "var x = hs.screen.pri".
        let beforeDot = input[..<dotIdx]
        let exprStart = Self.expressionStart(in: beforeDot)
        let inputPrefix = String(beforeDot[..<exprStart])
        let objectExpr = String(beforeDot[exprStart...])

        // Stem must look like a partial identifier — no brackets.
        guard !stem.contains("("), !stem.contains(")") else { return nil }
        // Starting with an index means there was nothing recognisable being indexed.
        guard !objectExpr.isEmpty, !objectExpr.hasPrefix("[") else { return nil }

        if !objectExpr.contains("(") {
            // Pure property chain: `hs.screen` etc.
            return await completePropertyChain(objectExpr: objectExpr, stem: stem, inputPrefix: inputPrefix)
        } else if objectExpr.hasSuffix("()") {
            // Ends with a single no-argument call: `hs.screen.primary()`
            let calleeExpr = String(objectExpr.dropLast(2))
            if !calleeExpr.contains("(") {
                // Callee is itself a pure property chain — safe to look up statically.
                return completeAfterCall(calleeExpr: calleeExpr,
                                         objectExpr: objectExpr,
                                         stem: stem,
                                         inputPrefix: inputPrefix)
            }
        }
        // Nested calls, calls with arguments, etc. — don't complete.
        return nil
    }

    // MARK: Completion strategies

    /// Handles bare identifier input with no dot (e.g. `"scr"` → `"screen"`).
    ///
    /// Enumerates user-defined globals in the JS context and filters by stem.
    private func completeGlobalVariable(input: String) async -> JSCompletionResult? {
        let stem: String
        let inputPrefix: String
        if let lastSep = input.lastIndex(where: { !$0.isJavaScriptNameCharacter }) {
            inputPrefix = String(input[...lastSep])
            stem = String(input[input.index(after: lastSep)...])
        } else {
            inputPrefix = ""
            stem = input
        }
        // Always include "hs", which may not be enumerable on globalThis, and "console".
        // api.json's other roots (e.g. "util") aren't globals: they have to be required.
        let names = Set(await reflectedGlobalNames() ?? [])
            .filter { !$0.hasPrefix("_jsCoreExtras") }
            .union(["console", "hs"])
        // Names in the same case as the stem come before others: "hs" means hs, not HSColor and
        // the app's other types.
        let sameCase = names.filter { $0.hasPrefix(stem) }
        let candidates = (sameCase.isEmpty ? names : sameCase).sorted().compactMap { name -> JSCompletionResult.Candidate? in
            guard Self.matches(name, stem: stem) else { return nil }
            // As with a module's sub-modules, a dot leads on to its members.
            let isModule = name == "hs" || name == "console"
            return JSCompletionResult.Candidate(name: name, completion: isModule ? name + "." : name)
        }
        guard !candidates.isEmpty else { return nil }
        return JSCompletionResult(inputPrefix: inputPrefix, prefix: "", stem: stem, candidates: candidates)
    }

    /// Handles pure property chains (no `()` in the expression).
    ///
    /// Uses api.json for known modules (authoritative, no prototype noise).
    /// Falls back to JS reflection for anything else (e.g. a user variable holding an HS object).
    private func completePropertyChain(objectExpr: String, stem: String, inputPrefix: String) async -> JSCompletionResult? {
        // api.json path — preferred. A module's own members plus its sub-modules
        // (e.g. `hs.` offers both `reload()` and `screen.`).
        if let apiData, apiData.moduleNames.contains(objectExpr) {
            var containers = apiData.subModuleNames(of: objectExpr)
            // Loaded Spoons are attached to hs.spoons at runtime, so api.json can't list them.
            if objectExpr == "hs.spoons" {
                containers += await reflector.strings(evaluating: APICompletionData.loadedSpoonNamesJS) ?? []
            }
            let members = Self.candidates(from: apiData.moduleItems[objectExpr] ?? [], stem: stem)
            let candidates = (members + containers
                .filter { Self.matches($0, stem: stem) }
                .map { JSCompletionResult.Candidate(name: $0, completion: $0 + ".") })
                .sorted { $0.name < $1.name }
            if !candidates.isEmpty {
                return JSCompletionResult(inputPrefix: inputPrefix, prefix: objectExpr + ".", stem: stem, candidates: candidates)
            }
        }

        // If the expression evaluates to a known HS type, use api.json for proper formatting.
        if let typeName = await reflectedTypeName(of: objectExpr),
           let items = apiData?.instanceItems[typeName] {
            let candidates = Self.candidates(from: items, stem: stem)
            if !candidates.isEmpty {
                return JSCompletionResult(inputPrefix: inputPrefix, prefix: objectExpr + ".", stem: stem, candidates: candidates)
            }
        }

        // JS reflection fallback for objects api.json doesn't describe.
        guard let names = await reflectedNames(of: objectExpr) else { return nil }
        let candidates = names.compactMap { name -> JSCompletionResult.Candidate? in
            guard Self.matches(name, stem: stem) else { return nil }
            // If this name is itself a known module, append "." so the user lands
            // directly in module-completion on the next Tab press.
            let isModule = apiData?.moduleNames.contains(objectExpr + "." + name) ?? false
            return JSCompletionResult.Candidate(name: name, completion: isModule ? name + "." : name)
        }
        guard !candidates.isEmpty else { return nil }
        return JSCompletionResult(inputPrefix: inputPrefix, prefix: objectExpr + ".", stem: stem, candidates: candidates)
    }

    /// Handles a single no-argument call at the end, e.g. `hs.screen.primary()`.
    ///
    /// Looks up the method's return type in api.json, then returns the instance-level
    /// items for that type.  Never evaluates JavaScript.
    private func completeAfterCall(calleeExpr: String,
                                   objectExpr: String,
                                   stem: String,
                                   inputPrefix: String) -> JSCompletionResult? {
        // calleeExpr: "hs.screen.primary" → split into module + method
        guard let dotIdx = calleeExpr.lastIndex(of: ".") else { return nil }
        let moduleName = String(calleeExpr[calleeExpr.startIndex..<dotIdx])
        let methodName = String(calleeExpr[calleeExpr.index(after: dotIdx)...])

        let lookupKey = "\(moduleName).\(methodName)"
        guard let returnType = apiData?.returnTypes[lookupKey],
              let items = apiData?.instanceItems[returnType] else { return nil }

        let candidates = Self.candidates(from: items, stem: stem)
        guard !candidates.isEmpty else { return nil }
        return JSCompletionResult(inputPrefix: inputPrefix, prefix: objectExpr + ".", stem: stem, candidates: candidates)
    }

    // MARK: Helpers

    /// Finds where the expression chain at the end of some code starts.
    ///
    /// Walks backward over names, `.`, `(`, `)` and simple indexes (`[0]`, `["key"]`,
    /// `[name]`), stopping at anything else.
    /// - Parameter code: The code before the dot being completed after
    /// - Returns: The start of the chain, or the code's end if it doesn't end with one
    private static func expressionStart(in code: Substring) -> Substring.Index {
        var start = code.endIndex
        while start > code.startIndex {
            let previous = code.index(before: start)
            let character = code[previous]
            if character.isJavaScriptNameCharacter || ".()".contains(character) {
                start = previous
            } else if character == "]",
                      let open = code[..<previous].lastIndex(of: "["),
                      isSimpleIndex(code[code.index(after: open)..<previous]) {
                start = open
            } else {
                break
            }
        }
        return start
    }

    /// Whether the text between square brackets is a number, a name, a property chain or a plain
    /// string, so evaluating it can't call or assign anything.
    private static func isSimpleIndex(_ index: Substring) -> Bool {
        guard let first = index.first else { return false }
        if first == "\"" || first == "'" {
            let contents = index.dropFirst().dropLast()
            return index.count >= 2 && index.last == first && !contents.contains { $0 == first || $0 == "\\" }
        }
        return index.allSatisfy { $0.isJavaScriptNameCharacter || $0 == "." }
    }

    /// Whether a name starts with the stem, ignoring case
    private static func matches(_ name: String, stem: String) -> Bool {
        stem.isEmpty || name.range(of: stem, options: [.caseInsensitive, .anchored]) != nil
    }

    private static func candidates(from items: [APICompletionItem],
                                   stem: String) -> [JSCompletionResult.Candidate] {
        items
            .filter { matches($0.name, stem: stem) }
            .sorted { $0.name < $1.name }
            .map { JSCompletionResult.Candidate(name: $0.name, completion: $0.formattedCompletion) }
    }

    // MARK: JS reflection

    /// Returns the `typeName` property of the evaluated expression, or `nil` if unavailable.
    private func reflectedTypeName(of expression: String) async -> String? {
        let js = """
        (function() {
            try {
                var obj = \(expression);
                if (obj === null || obj === undefined) return [];
                var t = obj.typeName;
                return (typeof t === 'string' && t.length > 0) ? [t] : [];
            } catch (e) {
                return [];
            }
        })()
        """
        return await reflector.strings(evaluating: js)?.first
    }

    /// Returns user-defined global variable names from the JS context.
    private func reflectedGlobalNames() async -> [String]? {
        let js = """
        (function() {
            try {
                // JavaScript's own globals aren't enumerable, so this doesn't list them.
                return Object.keys(globalThis).filter(function(n) { return n.indexOf('__') !== 0; }).sort();
            } catch(e) { return []; }
        })()
        """
        guard let names = await reflector.strings(evaluating: js), !names.isEmpty else { return nil }
        return names
    }

    private func reflectedNames(of expression: String) async -> [String]? {
        let js = """
        (function() {
            try {
                var obj = \(expression);
                if (obj === null || obj === undefined) return [];
                var seen = Object.create(null);
                var cur = obj;
                while (cur !== null && cur !== undefined) {
                    Object.getOwnPropertyNames(cur).forEach(function(n) { seen[n] = true; });
                    var proto = Object.getPrototypeOf(cur);
                    if (!proto || proto === cur) break;
                    cur = proto;
                }
                // Names that can follow a dot, so not an array's indexes.
                return Object.keys(seen).filter(function(n) {
                    return /^[\\p{L}_$][\\p{L}\\p{N}_$]*$/u.test(n)
                        && n.indexOf('__') !== 0
                        && n !== 'constructor'
                        && n !== 'typeName';
                }).sort();
            } catch (e) {
                return [];
            }
        })()
        """
        guard let names = await reflector.strings(evaluating: js), !names.isEmpty else { return nil }
        return names
    }
}

// MARK: - Tab presses

/// What a Tab press does to the input.
nonisolated enum JSCompletionEdit: Equatable, Sendable {
    /// There's nothing to complete; the UI should say so (e.g. beep).
    case none
    /// Replace the input with `text`. `selection` is the range of the completion's first
    /// parameter, in characters, for the UI to select so the user can type over it; or nil
    /// to put the cursor at the end. If it ends with a dot, a module's name was
    /// completed, and the session goes on to offer its members.
    case complete(text: String, selection: Range<Int>?)
    /// There are several candidates: replace the input with `text` (their common prefix), with
    /// the cursor at the end, and show the session's ``JSCompletionSession/menu``.
    case showMenu(text: String)
    /// Do nothing, not even say so: the session was cancelled, or another Tab press deals with it.
    case ignored

    /// The new input, if it's ready for its members to be offered
    var inputAwaitingMember: String? {
        guard case .complete(let text, _) = self, text.hasSuffix(".") else { return nil }
        return text
    }
}

/// The menu of completions shown while the user chooses one.
///
/// The menu narrows as the user types more of the name, and closes when the input stops being
/// something its candidates could complete.
nonisolated struct JSCompletionMenu: Equatable, Sendable {
    /// The completions the menu was opened with, for the stem it was opened at
    let result: JSCompletionResult
    /// The candidates matching what's been typed since
    private(set) var candidates: [JSCompletionResult.Candidate]
    /// Which of `candidates` is highlighted, for Return to accept
    private(set) var highlighted = 0
    /// The partial name being completed, as typed so far
    private(set) var stem: String

    /// Creates a menu showing all of a result's candidates.
    /// - Parameter result: The completions on offer
    init(result: JSCompletionResult) {
        self.result = result
        self.candidates = result.candidates
        self.stem = result.stem
    }

    /// Where the name being completed starts in the input, in characters
    var stemOffset: Int {
        result.inputPrefix.count + result.prefix.count
    }

    /// Moves the highlight.
    /// - Parameters:
    ///   - offset: How many candidates to move down by; negative moves up
    ///   - wrapping: Whether to wrap round at either end, rather than stop there
    mutating func moveHighlight(by offset: Int, wrapping: Bool = true) {
        guard !candidates.isEmpty else { return }
        let target = highlighted + offset
        highlighted = wrapping
            ? (target % candidates.count + candidates.count) % candidates.count
            : min(max(target, 0), candidates.count - 1)
    }

    /// Highlights a candidate, e.g. one the user clicked.
    /// - Parameter index: The candidate's index in `candidates`
    mutating func highlight(_ index: Int) {
        guard candidates.indices.contains(index) else { return }
        highlighted = index
    }

    /// Narrows the menu to the candidates matching edited input.
    /// - Parameter input: Everything in the input field
    /// - Returns: Whether the menu still applies; if not, it should close
    mutating func update(for input: String) -> Bool {
        let base = result.inputPrefix + result.prefix
        guard input.hasPrefix(base) else { return false }
        let newStem = String(input.dropFirst(base.count))
        // Typing anything but more of a name, e.g. "(" or ".", means the user has moved on. So
        // does deleting into the stem the menu was opened at, whose candidates it doesn't have.
        guard newStem.allSatisfy(\.isJavaScriptNameCharacter),
              newStem.count >= result.stem.count else { return false }
        let matching = result.candidates.filter {
            // Nothing can be found with an empty string, which every name matches.
            newStem.isEmpty || $0.name.range(of: newStem, options: [.caseInsensitive, .anchored]) != nil
        }
        guard !matching.isEmpty else { return false }
        // Keep the same candidate highlighted, if it still matches.
        let highlightedName = candidates.indices.contains(highlighted) ? candidates[highlighted].name : nil
        candidates = matching
        stem = newStem
        highlighted = matching.firstIndex { $0.name == highlightedName } ?? 0
        return true
    }

    /// The edit that accepts the highlighted candidate
    var acceptingHighlighted: JSCompletionEdit {
        let text = result.inputPrefix + result.prefix + candidates[highlighted].completion
        return .complete(text: text, selection: JSCompletionSession.firstParameter(in: text, after: stemOffset))
    }
}

/// An input field being completed: how to read and edit it.
@MainActor struct JSCompletionField {
    /// Everything in the field
    let text: () -> String
    /// Edits the field, or for ``JSCompletionEdit/none``, says there's nothing to complete
    let apply: (JSCompletionEdit) -> Void
}

/// Turns Tab presses into edits of the input. A unique completion is made straight away; several
/// candidates fill in as much as they agree on and open a menu to choose from. Either way, completing
/// a module's name leads on to a menu of its members.
///
/// While the menu is open, the UI sends it the keys that move its highlight (Tab, Shift-Tab and
/// the arrows, PgUp, PgDn, Home and End), accept the highlighted candidate (Return) or close it (Escape), and tells it about
/// every edit so it can narrow or close.
@Observable @MainActor final class JSCompletionSession {
    @ObservationIgnored let engine: JSCompletionEngine

    /// The menu of candidates being chosen from, or nil when there isn't one.
    private(set) var menu: JSCompletionMenu?

    /// The Tab press being worked out, if one is.
    @ObservationIgnored private var pending: (id: Int, input: String, extraTabs: Int)?
    @ObservationIgnored private var nextRequestID = 0

    /// Creates a session.
    /// - Parameter engine: Works out the completions
    init(engine: JSCompletionEngine) {
        self.engine = engine
    }

    /// Handles Tab or Shift-Tab in an input field: completes what's in it, or while the menu is open,
    /// moves the highlight.
    /// - Parameters:
    ///   - field: The field to edit
    ///   - backwards: Whether it's Shift-Tab
    /// - Returns: Whether the key was used. Shift-Tab isn't when the menu's closed.
    @discardableResult
    func pressTab(in field: JSCompletionField, backwards: Bool = false) -> Bool {
        if menu != nil {
            if let edit = tabInMenu(backwards: backwards) {
                make(edit, in: field)
            }
            return true
        }
        guard !backwards else { return false }
        complete(field.text(), in: field) { await $0.tab($1) }
        return true
    }

    /// Accepts the menu's highlighted candidate, as Return does while it's open.
    /// - Parameters:
    ///   - field: The field to edit
    ///   - index: A candidate to highlight first, e.g. one the user clicked
    func accept(in field: JSCompletionField, highlighting index: Int? = nil) {
        if let edit = acceptHighlighted(highlighting: index) {
            make(edit, in: field)
        }
    }

    /// Edits a field, going on to offer a module's members if its name was completed.
    private func make(_ edit: JSCompletionEdit, in field: JSCompletionField) {
        field.apply(edit)
        if let input = edit.inputAwaitingMember {
            complete(input, in: field) { await $0.offerMembers($1) }
        }
    }

    /// Edits a field once the edit's been worked out, unless the user edited it first.
    private func complete(_ input: String, in field: JSCompletionField,
                          workingOut edit: @escaping @MainActor (JSCompletionSession, String) async -> JSCompletionEdit) {
        Task {
            let edit = await edit(self, input)
            guard edit != .ignored else { return }
            guard field.text() == input else {
                cancel()
                return
            }
            make(edit, in: field)
        }
    }

    /// Completes the input, as the Tab key does when the menu isn't open.
    ///
    /// Completing can involve evaluating JavaScript, so the input may have been edited by the time
    /// this returns. If it has, the caller should discard the edit and call ``cancel()``, unless
    /// the edit is ``JSCompletionEdit/ignored``.
    ///
    /// Tab may be pressed again before then too. With the same input, that moves the highlight of
    /// the menu once it opens, just as if it already had; with different input, it takes over.
    /// - Parameter input: Everything in the input field
    /// - Returns: How to edit the input
    func tab(_ input: String) async -> JSCompletionEdit {
        if pending?.input == input {
            pending?.extraTabs += 1
            return .ignored
        }
        return await complete(input, offeringMenuOnly: false)
    }

    /// Opens a menu of what could follow input that completion just ended with a dot, if there's
    /// more than one thing to choose from. As with ``tab(_:)``, the input may have been edited by
    /// the time this returns, and Tab may be pressed again before then.
    /// - Parameter input: Everything in the input field
    /// - Returns: How to edit the input
    func offerMembers(_ input: String) async -> JSCompletionEdit {
        await complete(input, offeringMenuOnly: true)
    }

    /// Works out the completions for some input, and opens a menu if there are several.
    /// - Parameters:
    ///   - input: Everything in the input field
    ///   - offeringMenuOnly: Whether to do nothing unless there are several
    /// - Returns: How to edit the input
    private func complete(_ input: String, offeringMenuOnly: Bool) async -> JSCompletionEdit {
        menu = nil
        nextRequestID += 1
        let id = nextRequestID
        pending = (id, input, extraTabs: 0)
        let completed = await engine.complete(input: input)
        guard let request = pending, request.id == id else { return .ignored }
        pending = nil
        guard let result = completed else { return offeringMenuOnly ? .ignored : .none }

        if result.isUnique {
            guard !offeringMenuOnly else { return .ignored }
            let text = result.input(completingWith: 0)
            let offset = result.inputPrefix.count + result.prefix.count
            return .complete(text: text, selection: Self.firstParameter(in: text, after: offset))
        }
        let text = result.inputCompletingCommonPrefix
        var menu = JSCompletionMenu(result: result)
        _ = menu.update(for: text)
        menu.moveHighlight(by: request.extraTabs)
        self.menu = menu
        return .showMenu(text: text)
    }

    /// Moves the menu's highlight, as the arrow keys, PgUp and PgDn do while it's open.
    /// - Parameters:
    ///   - offset: How many candidates to move down by; negative moves up
    ///   - wrapping: Whether to wrap round at either end, as the arrows do, rather than stop there
    func moveHighlight(by offset: Int, wrapping: Bool = true) {
        menu?.moveHighlight(by: offset, wrapping: wrapping)
    }

    /// Highlights the menu's first candidate, as Home does while it's open.
    func highlightFirst() {
        menu?.highlight(0)
    }

    /// Highlights the menu's last candidate, as End does while it's open.
    func highlightLast() {
        guard let menu else { return }
        self.menu?.highlight(menu.candidates.count - 1)
    }

    /// Handles Tab or Shift-Tab while the menu's open: moves the highlight, or when typing has
    /// narrowed the menu to one candidate, accepts it, as Tab would have with no menu.
    /// - Parameter backwards: Whether it's Shift-Tab, moving the highlight up
    /// - Returns: How to edit the input, if a candidate was accepted
    func tabInMenu(backwards: Bool = false) -> JSCompletionEdit? {
        guard let menu else { return nil }
        if menu.candidates.count == 1 {
            return acceptHighlighted()
        }
        moveHighlight(by: backwards ? -1 : 1)
        return nil
    }

    /// Accepts the menu's highlighted candidate and closes the menu, as Return does while it's open.
    /// - Parameter index: A candidate to highlight first, e.g. one the user clicked
    /// - Returns: How to edit the input, or nil if the menu isn't open
    func acceptHighlighted(highlighting index: Int? = nil) -> JSCompletionEdit? {
        guard var menu else { return nil }
        if let index {
            menu.highlight(index)
        }
        self.menu = nil
        return menu.acceptingHighlighted
    }

    /// Tells the session the input changed, so the menu narrows to what's been typed, or closes
    /// if the input no longer fits it.
    /// - Parameter input: Everything in the input field
    func inputDidChange(_ input: String) {
        guard var menu else { return }
        self.menu = menu.update(for: input) ? menu : nil
    }

    /// Closes the menu, and stops one that's being worked out from opening, e.g. because the user
    /// pressed Escape, moved the cursor or submitted the input.
    func cancel() {
        pending = nil
        menu = nil
    }

    /// The range of the first parameter of a call in `text`, if there is one.
    /// - Parameters:
    ///   - text: The input
    ///   - offset: Where the completion starts in `text`, in characters
    /// - Returns: The parameter's range in characters, or nil if there's no call or it has no parameters
    nonisolated static func firstParameter(in text: String, after offset: Int) -> Range<Int>? {
        let characters = Array(text)
        guard offset < characters.count,
              let openParen = characters[offset...].firstIndex(of: "(") else { return nil }
        let start = openParen + 1
        // Empty parens — nothing to select.
        guard start < characters.count, characters[start] != ")" else { return nil }
        let end = characters[start...].firstIndex { $0 == "," || $0 == ")" } ?? characters.count
        return start..<end
    }
}

// MARK: - History

/// The inputs the user has submitted, which they can step back through with the arrow keys.
nonisolated struct JSInputHistory: Sendable {
    private(set) var entries: [String] = []
    /// The entry being shown, or -1 when the user isn't stepping through history.
    private var index = -1

    /// Records a submitted input, and stops stepping through history.
    /// - Parameter input: The input
    mutating func add(_ input: String) {
        entries.append(input)
        index = -1
    }

    /// Steps back to the previous entry (e.g. for the up arrow).
    /// - Returns: The entry to show, or nil if there's no earlier one
    mutating func previous() -> String? {
        guard !entries.isEmpty else { return nil }
        switch index {
        case -1:
            // Start walking up the history
            index = entries.count - 1
        case 0:
            // We can go no further, we're at the start of history
            return nil
        default:
            index -= 1
        }
        return entries[index]
    }

    /// Steps forward to the next entry (e.g. for the down arrow).
    /// - Returns: The entry to show (empty after the most recent entry), or nil if the user isn't stepping through history
    mutating func next() -> String? {
        switch index {
        case -1:
            // We're not in history yet, so there's nothing after this
            return nil
        case entries.count - 1:
            // We've reached the end of history, return to emptiness
            index = -1
            return ""
        default:
            index += 1
            return entries[index]
        }
    }

    /// Makes an entry the one being shown, so stepping back and forward continues from it, e.g.
    /// once one has been found by searching.
    /// - Parameter entryIndex: The entry's index in `entries`
    mutating func show(_ entryIndex: Int) {
        guard entries.indices.contains(entryIndex) else { return }
        index = entryIndex
    }
}

/// A search of the input history for entries containing some text, as ^R and ^S search in shells.
///
/// It finds every entry containing the query, ignoring case, each entry once, ordered by when it
/// was last submitted. One match is highlighted. The direction says which way stepping through the
/// matches goes, and which match is highlighted when the query changes: searching backward, the
/// newest match no newer than the highlighted one; forward, the oldest no older than it.
nonisolated struct JSHistorySearch: Sendable {
    /// Which way a search steps through history.
    enum Direction: Equatable, Sendable {
        /// Towards older entries, as ^R does
        case backward
        /// Towards newer entries, as ^S does
        case forward
    }

    /// An entry that contains the query.
    struct Match: Equatable, Sendable {
        /// The entry
        var entry: String
        /// Where its most recent submission is in the history's entries
        var historyIndex: Int
        /// Where the query is in it, in characters
        var range: Range<Int>
    }

    /// What to search for
    private(set) var query = ""
    /// Which way the search goes
    private(set) var direction: Direction
    /// The entries containing the query, oldest first
    private(set) var matches: [Match] = []
    /// Which match is highlighted, or nil when nothing matches
    private(set) var highlighted: Int?

    /// Each different entry, with where its most recent submission is, oldest first
    private let entries: [(entry: String, historyIndex: Int)]
    /// The history index of the match last highlighted, which changes to the query search from
    private var position: Int

    /// Starts a search, with an empty query, which every entry matches.
    /// - Parameters:
    ///   - history: The entries to search, oldest first, as `JSInputHistory.entries` has them
    ///   - direction: Which way to search. Backward starts at the newest entry, and forward at the oldest.
    init(history: [String], direction: Direction) {
        var seen = Set<String>()
        var entries: [(entry: String, historyIndex: Int)] = []
        for (index, entry) in history.enumerated().reversed() where seen.insert(entry).inserted {
            entries.append((entry, index))
        }
        self.entries = entries.reversed()
        self.direction = direction
        position = direction == .backward ? history.count : -1
        findMatches()
    }

    /// The highlighted match, if anything matches
    var selected: Match? {
        highlighted.map { matches[$0] }
    }

    /// Whether there's history to search at all
    var hasHistory: Bool {
        !entries.isEmpty
    }

    /// Searches for something else.
    /// - Parameter query: What to search for
    mutating func setQuery(_ query: String) {
        guard query != self.query else { return }
        self.query = query
        findMatches()
    }

    /// Steps to the next match in a direction, which becomes the search's direction, as pressing
    /// ^R or ^S again does.
    /// - Parameter direction: Which way to step
    /// - Returns: Whether there was a match that way to step to
    @discardableResult
    mutating func step(_ direction: Direction) -> Bool {
        self.direction = direction
        guard let highlighted else { return false }
        let next = direction == .backward ? highlighted - 1 : highlighted + 1
        guard matches.indices.contains(next) else { return false }
        highlight(next)
        return true
    }

    /// Moves the highlight, stopping at the first and last matches.
    /// - Parameter offset: How many matches to move by; negative moves to older ones
    mutating func moveHighlight(by offset: Int) {
        guard let highlighted else { return }
        highlight(min(max(highlighted + offset, 0), matches.count - 1))
    }

    /// Highlights the oldest match.
    mutating func highlightFirst() {
        if !matches.isEmpty { highlight(0) }
    }

    /// Highlights the newest match.
    mutating func highlightLast() {
        if !matches.isEmpty { highlight(matches.count - 1) }
    }

    private mutating func highlight(_ index: Int) {
        highlighted = index
        position = matches[index].historyIndex
    }

    private mutating func findMatches() {
        matches = entries.compactMap { entry, historyIndex in
            if query.isEmpty {
                return Match(entry: entry, historyIndex: historyIndex, range: 0..<0)
            }
            guard let found = entry.range(of: query, options: .caseInsensitive) else { return nil }
            let start = entry.distance(from: entry.startIndex, to: found.lowerBound)
            return Match(entry: entry, historyIndex: historyIndex, range: start..<(start + entry[found].count))
        }
        guard !matches.isEmpty else {
            highlighted = nil
            return
        }
        // The nearest match in the search's direction from the last one, or failing that, the
        // nearest the other way. It becomes where the next change searches from, so changing the
        // query back finds the same entry again.
        let index = switch direction {
        case .backward: matches.lastIndex { $0.historyIndex <= position } ?? 0
        case .forward: matches.firstIndex { $0.historyIndex >= position } ?? matches.count - 1
        }
        highlight(index)
    }
}
