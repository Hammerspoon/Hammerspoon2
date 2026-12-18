//
//  Terminal.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  Takes over the terminal for the interactive console: raw input, the alternate screen, bracketed
//  paste and scroll wheel reports. Puts it all back afterwards, even if hs2 crashes; only SIGKILL
//  leaves the terminal as the console set it up.
//

import Foundation
import Synchronization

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

/// The terminal's settings from before the console took it over, to put back when it's done.
private nonisolated let savedTerminalSettings = Mutex<termios?>(nil)

/// What the console turns on, and turns off again when it's done: the alternate screen, bracketed
/// paste and mouse reports. Wrapping is turned off, so a character that's wider than expected
/// can't push the rest of the screen down.
private nonisolated let enterSequence = "\u{1B}[?1049h\u{1B}[?2004h\u{1B}[?1000h\u{1B}[?1006h\u{1B}[?7l\u{1B}[2J"
private nonisolated let leaveSequence = "\u{1B}[0m\u{1B}[?7h\u{1B}[?1006l\u{1B}[?1000l\u{1B}[?2004l\u{1B}[?2026l\u{1B}[?25h\u{1B}[?1049l"

/// Writes all of a string to a file descriptor, however many writes it takes.
private nonisolated func writeAll(_ string: String, to fileDescriptor: Int32) {
    var bytes = Array(string.utf8)[...]
    while !bytes.isEmpty {
        let written = bytes.withUnsafeBytes { buffer in
            unsafe write(fileDescriptor, buffer.baseAddress, buffer.count)
        }
        if written > 0 {
            bytes = bytes.dropFirst(written)
        } else if written < 0, errno == EINTR || errno == EAGAIN {
            continue
        } else {
            return
        }
    }
}

/// Puts the terminal back as it was, if the console took it over. Safe to call more than once.
private nonisolated func restoreTerminal() {
    guard var settings = savedTerminalSettings.withLock({ saved -> termios? in
        defer { saved = nil }
        return saved
    }) else { return }
    CrashRestoration.disarm()
    writeAll(leaveSequence, to: STDOUT_FILENO)
    _ = unsafe tcsetattr(STDIN_FILENO, TCSAFLUSH, &settings)
}

/// Puts the terminal back if hs2 crashes while the console has it. `atexit` handlers don't run then,
/// and the user's shell would be left without echo, in the alternate screen.
private nonisolated enum CrashRestoration {
    /// What Swift runtime errors and the like raise, and SIGQUIT, which also ends hs2 without `atexit`
    private static let signals = [SIGILL, SIGTRAP, SIGABRT, SIGFPE, SIGBUS, SIGSEGV, SIGQUIT]

    // A signal handler can't allocate memory or take locks, so what it needs is ready for it here.
    // Nothing writes to these while the handlers are installed.
    private nonisolated(unsafe) static let settings = UnsafeMutablePointer<termios>.allocate(capacity: 1)
    private nonisolated(unsafe) static let sequence: UnsafeMutableBufferPointer<UInt8> = {
        let bytes = Array(leaveSequence.utf8)
        let buffer = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: bytes.count)
        _ = unsafe buffer.initialize(from: bytes)
        return unsafe buffer
    }()

    /// Starts catching crashes.
    /// - Parameter settings: The terminal's settings to put back
    static func arm(restoring settings: termios) {
        unsafe Self.settings.initialize(to: settings)
        _ = unsafe sequence
        for signalNumber in signals {
            _ = signal(signalNumber) { number in
                _ = unsafe write(STDOUT_FILENO, CrashRestoration.sequence.baseAddress, CrashRestoration.sequence.count)
                _ = unsafe tcsetattr(STDIN_FILENO, TCSANOW, CrashRestoration.settings)
                // Then crash as usual.
                _ = signal(number, SIG_DFL)
                raise(number)
            }
        }
    }

    static func disarm() {
        for signalNumber in signals {
            _ = signal(signalNumber, SIG_DFL)
        }
    }
}

/// The terminal hs2 is running in, taken over for the interactive console.
@MainActor final class Terminal: ConsoleTerminal {
    /// Whether `restoreTerminal` has been registered to run at exit
    private static var isRestoreRegistered = false

    private var sources: [any DispatchSourceProtocol] = []
    /// What the signals the console handles did before it took them over, to put back when it's done
    private var previousSignalActions: [(signal: Int32, action: sig_t?)] = []

    var size: (width: Int, height: Int) {
        var windowSize = winsize()
        guard unsafe ioctl(STDOUT_FILENO, TIOCGWINSZ, &windowSize) == 0,
              windowSize.ws_col > 0, windowSize.ws_row > 0 else { return (80, 24) }
        return (Int(windowSize.ws_col), Int(windowSize.ws_row))
    }

    func enter(onInput: @escaping @MainActor (TerminalInput) -> Void) {
        takeOver()

        addSource(DispatchSource.makeReadSource(fileDescriptor: STDIN_FILENO, queue: .main)) {
            onInput(Self.read().map { .bytes($0) } ?? .closed)
        }
        // SIGHUP means the terminal's window closed.
        for (signalNumber, input) in [(SIGWINCH, TerminalInput.resized), (SIGTERM, .closed), (SIGHUP, .closed), (SIGINT, .closed)] {
            // Ignored, so the dispatch source gets them rather than the default action.
            previousSignalActions.append((signalNumber, signal(signalNumber, SIG_IGN)))
            addSource(DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)) {
                onInput(input)
            }
        }
    }

    func leave() {
        sources.forEach { $0.cancel() }
        sources = []
        // So ^C and the like work as before, e.g. if hs2 has more to do before it exits.
        for (signalNumber, action) in previousSignalActions.reversed() {
            _ = signal(signalNumber, action)
        }
        previousSignalActions = []
        restoreTerminal()
    }

    func suspend() {
        restoreTerminal()
        // As the terminal does for ^Z, this stops everything the shell is running as one job, e.g.
        // a script hs2 was started from.
        kill(0, SIGTSTP)
        // Carries on from here once the shell resumes hs2.
        takeOver()
    }

    func write(_ string: String) {
        writeAll(string, to: STDOUT_FILENO)
    }

    private func addSource(_ source: any DispatchSourceProtocol, handler: @escaping @MainActor () -> Void) {
        source.setEventHandler {
            MainActor.assumeIsolated(handler)
        }
        source.resume()
        sources.append(source)
    }

    /// Has input arrive a byte at a time without being echoed, output go to the alternate screen, and
    /// pastes and the scroll wheel be reported.
    private func takeOver() {
        var settings = termios()
        guard unsafe tcgetattr(STDIN_FILENO, &settings) == 0 else { return }
        savedTerminalSettings.withLock { $0 = settings }
        if !Self.isRestoreRegistered {
            atexit(restoreTerminal)
            Self.isRestoreRegistered = true
        }
        CrashRestoration.arm(restoring: settings)

        var raw = settings
        // No echo or line editing, and ^C, ^Z, ^S and ^Q arrive as keys rather than acting.
        raw.c_lflag &= ~tcflag_t(ECHO | ICANON | ISIG | IEXTEN)
        raw.c_iflag &= ~tcflag_t(IXON | ICRNL | BRKINT | INPCK | ISTRIP)
        raw.c_cflag |= tcflag_t(CS8)
        // Reads return as soon as there's a byte.
        withUnsafeMutableBytes(of: &raw.c_cc) { controlCharacters in
            unsafe controlCharacters[Int(VMIN)] = 1
            unsafe controlCharacters[Int(VTIME)] = 0
        }
        _ = unsafe tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw)
        write(enterSequence)
    }

    /// Reads what's arrived from the keyboard, waiting for something if nothing has.
    /// - Returns: The bytes, or nil if the terminal has gone away
    private static func read() -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = buffer.withUnsafeMutableBytes { bytes in
                unsafe Foundation.read(STDIN_FILENO, bytes.baseAddress, bytes.count)
            }
            if count > 0 {
                return Array(buffer[..<count])
            }
            if count < 0, errno == EINTR || errno == EAGAIN {
                continue
            }
            return nil
        }
    }
}
