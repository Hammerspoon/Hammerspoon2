//
//  APIData.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  Finds and loads api.json, which drives the interactive console's tab completion.
//

import Foundation

#if HS2_TESTS
// The tests compile this file too, and get APICompletionData from the app.
@testable import Hammerspoon_2
#endif

/// Finds api.json for an hs2 executable.
///
/// `Bundle.main` can't be used for this: hs2 is usually run through the symlink
/// `hs.ipc.installBinary()` puts in `/usr/local/bin`, and Foundation makes the symlink's directory
/// the main bundle rather than following it. So the symlink is resolved first, and api.json looked
/// up in the app bundle hs2 is in.
/// - Parameter executableURL: Where hs2 is, possibly through a symlink
/// - Returns: api.json in the app bundle hs2 is in, or for a development build outside an app
///   bundle, `docs/api.json` in the source tree above it; nil if neither is there
nonisolated func findAPIJSON(executableURL: URL? = Bundle.main.executableURL) -> URL? {
    guard let execURL = executableURL?.resolvingSymlinksInPath() else { return nil }

    // App bundle: …/Hammerspoon 2.app/Contents/MacOS/hs2
    let appURL = execURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    if appURL.pathExtension == "app",
       let url = Bundle(url: appURL)?.url(forResource: "api", withExtension: "json") {
        return url
    }

    // Development: walk up from the executable to find docs/api.json in the source tree. This only
    // finds it when the build folder is inside the source tree, e.g. build/vm/DerivedData.
    var dir = execURL.deletingLastPathComponent()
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
