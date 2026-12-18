//
//  ConsoleTerminal.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  What the interactive console needs from a terminal, so tests can give it a stand-in for the
//  real one (Terminal.swift).
//

import Foundation

/// Something that arrived from the terminal.
nonisolated enum TerminalInput: Sendable {
    /// Keys were pressed, or something was pasted or scrolled
    case bytes([UInt8])
    /// The window changed size
    case resized
    /// The terminal has gone, or hs2 was asked to stop
    case closed
}

/// The terminal the console runs in: the real one, or in tests, a stand-in.
@MainActor protocol ConsoleTerminal: AnyObject {
    /// The screen's size, in cells
    var size: (width: Int, height: Int) { get }
    /// Takes the terminal over, calling `onInput` with what arrives from it until `leave()`.
    func enter(onInput: @escaping @MainActor (TerminalInput) -> Void)
    /// Gives the terminal back as it was before `enter(onInput:)`.
    func leave()
    /// Gives the terminal back and stops hs2, until the user resumes it.
    func suspend()
    /// Writes to the screen.
    func write(_ string: String)
}
