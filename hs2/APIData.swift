//
//  APIData.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  Finds and loads api.json, which drives the interactive console's tab completion.
//

import Foundation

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

/// Finds and parses api.json off the main actor.
/// Intended for use with `async let` so it runs concurrently with the IPC connection.
@concurrent
nonisolated func loadCompletionData() async -> APICompletionData? {
    guard let url = findAPIJSON() else { return nil }
    return await APICompletionData.load(from: url)
}
