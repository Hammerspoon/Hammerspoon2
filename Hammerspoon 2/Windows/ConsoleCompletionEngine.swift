//
//  ConsoleCompletionEngine.swift
//  Hammerspoon 2
//

import Foundation

/// The Console's tab-completion engine: the shared `JSCompletionEngine`, inspecting live objects
/// in this process's JavaScript engine.
@MainActor enum ConsoleCompletionEngine {
    static let shared = JSCompletionEngine(reflector: InProcessCompletionReflector())

    /// Loads api.json in the background, so the first Tab press never blocks the main thread.
    /// Call once at startup.
    static func prewarm() {
        Task { await load() }
    }

    /// Loads api.json off the main actor, returning once the engine has it.
    static func load() async {
        guard let url = apiJSONURL() else { return }
        shared.apiData = await APICompletionData.load(from: url)
    }

    /// Where api.json is: in the app bundle, or for development builds, in the source tree.
    private static func apiJSONURL() -> URL? {
        if let url = Bundle.main.url(forResource: "api", withExtension: "json") {
            return url
        }
        // Dev fallback: walk up from the bundle to find docs/api.json in the source tree.
        var dir = URL(fileURLWithPath: Bundle.main.bundlePath)
        for _ in 0..<10 {
            dir = dir.deletingLastPathComponent()
            let candidate = dir.appendingPathComponent("docs/api.json")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }
}

/// Evaluates completion's JavaScript in this process's JavaScript engine.
@MainActor struct InProcessCompletionReflector: JSCompletionReflecting {
    func strings(evaluating javaScript: String) async -> [String]? {
        // Arrays bridge reliably to Swift, which is why the reflection JavaScript returns them.
        guard let array = JSEngine.shared.eval(javaScript) as? [Any] else { return nil }
        return array.compactMap { $0 as? String }
    }
}
