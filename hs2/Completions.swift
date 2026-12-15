//
//  Completions.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  Uses api.json (via APICompletionData) to drive LineReader tab-completion and hints.
//

import Foundation

// MARK: - Completion table

nonisolated struct CompletionTable: Sendable {
    /// The parsed api.json, shared with the Console's completion engine.
    let api: APICompletionData

    init?(url: URL) {
        guard let api = APICompletionData(url: url) else { return nil }
        self.api = api
    }

    // MARK: - Completion

    /// Returns completions for the current REPL buffer as full strings.
    ///
    /// LineReader requires that every returned string starts with `buffer`.
    /// This function strips the non-JS prefix from the buffer (e.g. `"var x = "`),
    /// completes the trailing expression token, then re-prepends the prefix.
    ///
    /// `ipcEval` is an optional synchronous closure that evaluates a JS expression in
    /// the connected Hammerspoon 2 process and returns the result string. When provided,
    /// it is used as a fallback for expressions with no api.json entry (e.g.
    /// `hs.screen.allScreens()[0].`). Pass `nil` to use api.json only (e.g. for hints).
    func complete(input: String, ipcEval: (@Sendable (String) -> String?)? = nil) -> [String] {
        let (bufferPrefix, token) = Self.splitToken(input)
        return completeToken(token, ipcEval: ipcEval).map { bufferPrefix + $0 }
    }

    // MARK: - Private

    /// Characters that end a JS expression token when scanning right-to-left.
    /// Excludes `(`, `)`, `[`, `]` so that `hs.screen.allScreens()[0].` is one token.
    private static let tokenStopCharacters: CharacterSet = {
        var cs = CharacterSet.whitespaces
        cs.insert(charactersIn: "=;,{}\"'`+-*/%!&|^~<>@\\")
        return cs
    }()

    /// Splits `buffer` into the non-expression prefix and the JS token to complete.
    /// Scans right-to-left, stopping at the first token-stop character.
    ///
    /// Examples:
    ///   "var x = hs.app"         → ("var x = ", "hs.app")
    ///   "hs.screen.allScreens()[0].f" → ("", "hs.screen.allScreens()[0].f")
    ///   "hs.ipc.s"               → ("", "hs.ipc.s")
    private static func splitToken(_ buffer: String) -> (prefix: String, token: String) {
        var idx = buffer.endIndex
        while idx > buffer.startIndex {
            let prev = buffer.index(before: idx)
            if let scalar = buffer[prev].unicodeScalars.first,
               tokenStopCharacters.contains(scalar) { break }
            idx = prev
        }
        return (String(buffer[..<idx]), String(buffer[idx...]))
    }

    /// Core completion logic that operates on the extracted JS token alone.
    private func completeToken(_ input: String, ipcEval: (@Sendable (String) -> String?)? = nil) -> [String] {
        guard let lastDot = input.lastIndex(of: ".") else {
            // No dot — match top-level roots (e.g. "hs")
            let roots = Set(api.moduleNames.compactMap { $0.split(separator: ".").first.map(String.init) })
            return roots.filter { $0.hasPrefix(input) }.sorted()
        }

        let prefix     = String(input[input.startIndex...lastDot])     // "hs.ipc."
        let objectExpr = String(prefix.dropLast())                     // "hs.ipc"
        let stem       = String(input[input.index(after: lastDot)...]) // "s"

        // A module: its own members plus its direct sub-modules,
        // e.g. "hs." → ["hs.reload()", "hs.screen.", …]
        if api.moduleNames.contains(objectExpr) {
            let subModules = api.subModuleNames(of: objectExpr)
                .filter { stem.isEmpty || $0.hasPrefix(stem) }
                .map { (name: $0, completion: $0 + ".") }
            let members = (api.moduleItems[objectExpr] ?? [])
                .filter { stem.isEmpty || $0.name.hasPrefix(stem) }
                .map { (name: $0.name, completion: $0.formattedCompletion) }
            // Loaded Spoons are attached to hs.spoons at runtime, so only the app knows them.
            let spoons = objectExpr == "hs.spoons" ? Self.loadedSpoonNames(ipcEval: ipcEval)
                .filter { stem.isEmpty || $0.hasPrefix(stem) }
                .map { (name: $0, completion: $0 + ".") } : []
            let matches = (members + subModules + spoons).sorted { $0.name < $1.name }
            if !matches.isEmpty {
                return matches.map { prefix + $0.completion }
            }
        }

        // A single no-argument call on a module: "hs.screen.primary()." → HSScreen's members
        if objectExpr.hasSuffix("()") {
            let callee = String(objectExpr.dropLast(2))
            if !callee.contains("("),
               let returnType = api.returnTypes[callee],
               let entries = api.instanceItems[returnType] {
                return entries
                    .filter { stem.isEmpty || $0.name.hasPrefix(stem) }
                    .sorted { $0.name < $1.name }
                    .map { prefix + $0.formattedCompletion }
            }
        }

        // IPC fallback: reflect live JS properties by walking the prototype chain.
        // Only reached for instance-level expressions (e.g. hs.screen.allScreens()[0]).
        if let ipcEval {
            // Traverse the prototype chain to collect all own property names, then
            // deduplicate and strip internal names (__xxx and constructor).
            let js = "(function(){try{var o=(\(objectExpr)),n=[],s={};while(o&&o!==Object.prototype){Object.getOwnPropertyNames(o).forEach(function(k){if(!s[k]){s[k]=1;if(k.slice(0,2)!=='__'&&k!=='constructor')n.push(k)}});o=Object.getPrototypeOf(o);}return JSON.stringify(n)}catch(e){return JSON.stringify([])}})()"
            if let json  = ipcEval(js),
               let data  = json.data(using: .utf8),
               let names = try? JSONSerialization.jsonObject(with: data) as? [String] {
                return names
                    .filter { stem.isEmpty || $0.hasPrefix(stem) }
                    .sorted()
                    .map { prefix + $0 }
            }
        }

        return []
    }

    /// Names of the Spoons loaded in the app, or none without an IPC connection (e.g. for hints).
    private static func loadedSpoonNames(ipcEval: (@Sendable (String) -> String?)?) -> [String] {
        guard let ipcEval,
              let json = ipcEval(APICompletionData.loadedSpoonNamesJS),
              let data = json.data(using: .utf8),
              let names = try? JSONSerialization.jsonObject(with: data) as? [String] else { return [] }
        return names
    }
}

// MARK: - Loading

/// Locates api.json from the running executable path.
/// Resolves symlinks so the production symlink in `/usr/local/bin` points back into the app bundle.
/// Uses the executable's real path: `CommandLine.arguments[0]` is just `"hs2"` when run via `$PATH`.
nonisolated func findAPIJSON() -> URL? {
    guard let execURL = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
    let execDir = execURL.deletingLastPathComponent()

    // App bundle: …/Contents/MacOS/hs2 → …/Contents/Resources/api.json
    let resources = execDir.deletingLastPathComponent().appendingPathComponent("Resources")
    let bundleCandidate = resources.appendingPathComponent("api.json")
    if FileManager.default.fileExists(atPath: bundleCandidate.path) { return bundleCandidate }

    // Development: walk up from the executable to find docs/api.json in the source tree
    var dir = execDir
    for _ in 0..<15 {
        dir = dir.deletingLastPathComponent()
        let candidate = dir.appendingPathComponent("docs/api.json")
        if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
    }
    return nil
}

/// Loads and parses api.json off the main actor.
/// Intended for use with `async let` so it runs concurrently with the IPC connection.
@concurrent
nonisolated func loadCompletions() async -> CompletionTable? {
    guard let url = findAPIJSON() else { return nil }
    return CompletionTable(url: url)
}
