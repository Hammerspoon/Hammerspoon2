//
//  main.swift
//  hs2 — Hammerspoon 2 interactive REPL
//
//  Connects to Hammerspoon 2 via XPC, through the HammerspoonIPCBroker launch agent
//  (service name: net.tenshu.Hammerspoon-2.ipc), evaluates JavaScript, and optionally
//  streams log messages with colour-coded levels.
//
//  When a person is typing at it in a terminal, it shows a full-screen console
//  (InteractiveConsole.swift); otherwise it reads JavaScript a line at a time.
//
//  Security: in release builds the broker rejects hs2 unless both are signed with the
//  same Team ID, and hs2 likewise only talks to a broker signed by that team.
//

import Foundation
import CommandLineKit

// MARK: - Log levels

private extension HammerspoonLogType {
    nonisolated var textProperties: TextProperties {
        switch self {
        case .Garbage: return TextProperties(.fuchsia, nil)
        case .Debug:   return TextProperties(.fuchsia, nil, .bold)
        case .Info:    return TextProperties(.blue, nil, .bold)
        case .Warning: return TextProperties(.yellow, nil, .bold)
        case .Error:   return TextProperties(.red, nil, .bold)
        case .Console, .Autocomplete: return TextProperties(.green, nil, .bold)
        }
    }
}

// MARK: - Helpers

private nonisolated func writeStderr(_ s: String) {
    if let data = s.data(using: .utf8) {
        FileHandle.standardError.write(data)
    }
}

/// Reports what happens to the connection in plain mode. Runs on an XPC queue.
private nonisolated func printConnectionEvent(_ event: ConnectionEvent) {
    switch event {
    case .broker(.log(let level, let text)):
        guard let logLevel = HammerspoonLogType(rawValue: level) else { return }
        // Start on a new line, as a person may be part way through typing one.
        print("\n\(logLevel.textProperties.apply(to: "[\(logLevel.label)]")) \(text)")
    case .broker(.hostStatus(let connected)):
        let text = connected ? "Hammerspoon 2 connected" : "Hammerspoon 2 disconnected"
        // On a pipe, stdout carries only results, so the notice goes to stderr instead.
        // (isInteractive is main-actor isolated.)
        if isatty(STDIN_FILENO) != 0 {
            print("\n" + TextProperties(.blue, nil).apply(to: text))
        } else {
            writeStderr(text + "\n")
        }
    case .connectionLost(let reason):
        writeStderr("Error: Connection to the Hammerspoon 2 IPC broker was lost: \(reason)\n")
        exit(1)
    }
}

// MARK: - Argument parsing

private var flags = Flags()
// swiftlint:disable comma
private let logLevelFlag = flags.string("l", "log-level", description: "Show log messages at or above this level.\nLevels: none  garbage  debug  info  warning  error  javascript\nDefault: info in the interactive console, otherwise none")
private let noPromptFlag = flags.option(nil, "no-prompt",   description: "Read JavaScript a line at a time with no prompt, rather than\nshowing the interactive console (useful when piping input)")
private let versionFlag  = flags.option(nil, "version",     description: "Show the version of hs2 and exit")
private let helpFlag     = flags.option("h", "help",        description: "Show this help")
// swiftlint:enable comma

if let failure = flags.parsingFailure() {
    writeStderr("error: \(failure)\n")
    exit(1)
}

if helpFlag.wasSet {
    print(flags.usageDescription(usageName: "USAGE", synopsis: "[options]", optionsName: "OPTIONS"))
    print("""

    SETUP
      Add to your Hammerspoon 2 config (init.js):
        hs.ipc.start()

    INTERACTIVE CONSOLE
      Tab completes, and the up and down arrows step through history. PgUp, PgDn and
      the scroll wheel scroll the output, ^L clears it, and ^D quits.
      To select text with the mouse, hold Fn in Terminal, Option in iTerm2, or Shift in
      most other terminals.

    INSTALL THE BINARY
      From the Hammerspoon 2 JavaScript console:
        hs.ipc.installBinary()              // installs to /usr/local/bin/hs2
        hs.ipc.installBinary("/opt/homebrew/bin")

    EXIT STATUS
      0   Success. Always the case for an interactive session.
      1   hs2 couldn't run, or couldn't reach Hammerspoon 2.
      65  JavaScript read from a pipe or file threw an error. Every line is still
          evaluated; the status reflects whether any of them threw.
    """)
    exit(0)
}

if versionFlag.wasSet {
    print("hs2 \(HSIPC.marketingVersion ?? "unknown") (build \(HSIPC.buildVersion ?? "unknown"))")
    exit(0)
}

/// Whether a person is typing at hs2. When JavaScript arrives on a pipe or from a redirected file
/// instead, errors are reflected in the exit status so scripts can detect them.
private let isInteractive = isatty(STDIN_FILENO) != 0

/// Whether to show the full-screen interactive console, which needs a terminal that can draw it:
/// not a "dumb" one, such as Emacs's shell or Xcode's console.
private let usesInteractiveConsole = isInteractive && isatty(STDOUT_FILENO) != 0 && !noPromptFlag.wasSet
    && LineReader.supportedByTerminal

private let minLogLevel: Int = {
    // The interactive console is a text version of the Console window, so it shows logs by default.
    guard let str = logLevelFlag.value else {
        return usesInteractiveConsole ? HammerspoonLogType.Info.rawValue : Int.max
    }
    if str.lowercased() == "none" { return Int.max }
    return HammerspoonLogType(string: str)?.rawValue ?? Int.max
}()

// MARK: - Entry point
//
// Top-level `await` makes the program entry point async (@MainActor by default isolation).
// XPC delivers replies on its own queues, so they resolve independently of the main thread.

private let notConnectedHelp = """
    Make sure Hammerspoon 2 is running and IPC is enabled:
      hs.ipc.start()

    """

/// What happens to the connection, for the interactive console. It's collected from before
/// connecting, so nothing that happens while the console is starting is missed.
private let (consoleEvents, consoleEventsContinuation) = AsyncStream.makeStream(of: ConnectionEvent.self,
                                                                                bufferingPolicy: .unbounded)
/// What to tell the user about hs2 not matching the Hammerspoon 2 it's connected to, if it doesn't
private var buildWarning: String?

private let client: HSIPCClient
do {
    if usesInteractiveConsole {
        // Exiting when the connection's lost, as plain mode does, would take the console's output with it.
        let continuation = consoleEventsContinuation
        client = try HSIPCClient { event in continuation.yield(event) }
    } else {
        client = try HSIPCClient(onEvent: printConnectionEvent)
    }
} catch {
    writeStderr("Error: Cannot connect to the Hammerspoon 2 IPC broker: \(error)\n")
    writeStderr(notConnectedHelp)
    exit(1)
}

// Parse api.json concurrently with the XPC connection so completions are ready
// by the time the console appears.
async let completionData = usesInteractiveConsole ? loadCompletionData() : nil

do {
    let hello = try await client.connect(minLogLevel: minLogLevel)
    guard hello.protocolVersion == HSIPC.protocolVersion else {
        writeStderr("Error: This hs2 speaks IPC protocol version \(HSIPC.protocolVersion), but the running broker (\(hello.brokerPath)) speaks \(hello.protocolVersion).\n")
        writeStderr("Make sure hs2 belongs to the copy of Hammerspoon 2 that is running.\n")
        exit(1)
    }
    guard hello.hostConnected else {
        writeStderr("Error: Hammerspoon 2 is not connected to the IPC broker.\n")
        writeStderr(notConnectedHelp)
        exit(1)
    }
    // Different builds can still work together, as long as they speak the same protocol.
    if let hostBuild = hello.hostBuildVersion, hostBuild != HSIPC.buildVersion {
        buildWarning = "This hs2 is from build \(HSIPC.buildVersion ?? "unknown") of Hammerspoon 2, but the running Hammerspoon 2 is build \(hostBuild).\nMake sure hs2 belongs to the copy of Hammerspoon 2 that is running."
    }
} catch {
    writeStderr("Error: Cannot connect to Hammerspoon 2: \(error)\n")
    writeStderr(notConnectedHelp)
    exit(1)
}

if usesInteractiveConsole {
    let model = InteractiveConsoleModel(apiData: await completionData, evaluate: client.eval)
    model.append(.notice, "Connected to Hammerspoon 2. Type JavaScript to evaluate it. hs2 --help lists hs2's keys and options.")
    if let buildWarning {
        // On stderr it would be hidden until the console closes.
        model.append(.Warning, buildWarning)
    }
    await InteractiveConsole(model: model, events: consoleEvents, terminal: Terminal()).run()
    client.invalidate()
    exit(0)
}

if let buildWarning {
    writeStderr("Warning: \(buildWarning)\n")
}
// The greeting is for a person; on a pipe it would be mixed in with the results scripts read.
if isInteractive {
    print(TextProperties(.blue, nil).apply(to: "Connected to Hammerspoon 2"))
}

private let exitStatus = await PlainMode(isInteractive: isInteractive,
                                         evaluate: client.eval,
                                         printLine: { print($0) },
                                         printError: { print(TextProperties(.red, nil).apply(to: $0)) },
                                         printFailure: { writeStderr($0 + "\n") })
    .run(nextLine: { readLine(strippingNewline: true) })
client.invalidate()
exit(exitStatus)
