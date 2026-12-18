//
//  Evaluation.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  Evaluating JavaScript in Hammerspoon 2, as the rest of hs2 sees it, and hs2's plain mode, which
//  evaluates it a line at a time.
//

import Foundation

/// The result of evaluating some JavaScript in Hammerspoon 2.
nonisolated enum EvaluationOutcome: Sendable {
    /// The result's text, and a PNG thumbnail of it if it's an image.
    case value(String, imagePNG: Data?)
    /// The JavaScript threw; the payload is the error's string form.
    case javaScriptError(String)
    /// The evaluation never got a reply from Hammerspoon 2.
    case transportError(String)
}

/// Evaluates JavaScript in Hammerspoon 2: over IPC, or in tests, however they like.
typealias Evaluator = @MainActor (_ code: String) async -> EvaluationOutcome

/// Reads JavaScript a line at a time and evaluates it: from a pipe, a redirected file, or a person
/// not using the interactive console.
@MainActor struct PlainMode {
    /// Exit status when non-interactive input contained JavaScript that threw (EX_DATAERR in
    /// sysexits.h). Distinct from `cannotEvaluateStatus`.
    static let javaScriptErrorStatus: Int32 = 65
    /// Exit status when Hammerspoon 2 couldn't be reached.
    static let cannotEvaluateStatus: Int32 = 1

    /// Whether a person is typing the lines. If not, errors are reflected in the exit status, so
    /// scripts can detect them.
    let isInteractive: Bool
    let evaluate: Evaluator
    /// Prints a line to stdout
    let printLine: (String) -> Void
    /// Prints a line to stdout as an error
    let printError: (String) -> Void
    /// Prints a line to stderr
    let printFailure: (String) -> Void

    /// Evaluates lines until there are no more.
    /// - Parameter nextLine: Reads the next line, or returns nil at the end
    /// - Returns: The status for hs2 to exit with
    func run(nextLine: () -> String?) async -> Int32 {
        var sawJavaScriptError = false
        while let line = nextLine() {
            let code = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !code.isEmpty else { continue }

            switch await evaluate(code) {
            case .value(let result, _):
                if result != "undefined" { printLine(result) }
            case .javaScriptError(let message):
                printError(message)
                sawJavaScriptError = true
            case .transportError(let message) where isInteractive:
                printError(message)
            case .transportError(let message):
                // Later lines can't be evaluated either, so stop rather than report each one.
                printFailure("Error: \(message)")
                return Self.cannotEvaluateStatus
            }
        }
        return sawJavaScriptError && !isInteractive ? Self.javaScriptErrorStatus : 0
    }
}
