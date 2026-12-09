//
//  HSVoiceListener.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore
import AppKit

/// A listener for spoken commands. Create one with `hs.voicecontrol.create()`.
///
/// While it's listening, saying one of its `commands` calls its callback with that command. Its
/// properties can be changed while it's listening, and take effect straight away.
@objc protocol HSVoiceListenerAPI: HSTypeAPI, JSExport {
    /// A unique identifier for this listener.
    /// - Example:
    /// ```js
    /// console.log(hs.voicecontrol.create().identifier)
    /// ```
    @objc var identifier: String { get }

    /// {string[]} The phrases this listener recognises. Values that aren't strings or numbers, and
    /// empty strings, are ignored.
    /// - Example:
    /// ```js
    /// const listener = hs.voicecontrol.create()
    /// listener.commands = ["next track", "previous track", "pause music"]
    /// ```
    @objc var commands: [Any] { get set }

    /// Whether the listener only recognises commands while Hammerspoon 2 is the frontmost app.
    /// Defaults to `false`.
    /// - Example:
    /// ```js
    /// listener.foregroundOnly = true
    /// ```
    @objc var foregroundOnly: Bool { get set }

    /// Whether other apps' speech recognizers are blocked while this listener is listening.
    /// Defaults to `false`.
    /// - Example:
    /// ```js
    /// listener.blocksOtherRecognizers = true
    /// ```
    @objc var blocksOtherRecognizers: Bool { get set }

    /// Whether the listener is listening for commands.
    /// - Example:
    /// ```js
    /// if (!listener.isListening) listener.start()
    /// ```
    @objc var isListening: Bool { get }

    /// Sets the function called when one of the listener's commands is recognised.
    /// - Parameter fn: {(command: string, listener: HSVoiceListener) => void} Called with the command that was recognised, exactly as it appears in `commands`, and this listener
    /// - Returns: self, for chaining
    /// - Example:
    /// ```js
    /// listener.setCallback(command => console.log("Heard: " + command))
    /// ```
    @objc @discardableResult func setCallback(_ fn: JSFunction) -> HSVoiceListener

    /// Starts listening for commands.
    /// - Note: A started listener, and its callback, stay alive until it's stopped, even if you don't keep a reference to it
    /// - Returns: self, for chaining
    /// - Example:
    /// ```js
    /// hs.voicecontrol.create(["hello computer"])
    ///     .setCallback(command => hs.speech.speak("Hello"))
    ///     .start()
    /// ```
    @objc @discardableResult func start() -> HSVoiceListener

    /// Stops listening for commands.
    /// - Returns: self, for chaining
    /// - Example:
    /// ```js
    /// listener.stop()
    /// ```
    @objc @discardableResult func stop() -> HSVoiceListener
}

/// The parts of NSSpeechRecognizer a listener uses, so tests can listen with a stand-in that
/// doesn't need the microphone or macOS's speech recognition service
@MainActor
protocol HSSpeechRecognizing: AnyObject {
    var commands: [String]? { get set }
    var listensInForegroundOnly: Bool { get set }
    var blocksOtherRecognizers: Bool { get set }
    var delegate: (any NSSpeechRecognizerDelegate)? { get set }
    func startListening()
    func stopListening()
}

extension NSSpeechRecognizer: HSSpeechRecognizing {}

@_documentation(visibility: private)
@MainActor
@objc class HSVoiceListener: NSObject, HSVoiceListenerAPI, HSTrackedObject, NSSpeechRecognizerDelegate {
    @objc var typeName = "HSVoiceListener"
    @objc let identifier = UUID().uuidString

    let recognizer: any HSSpeechRecognizing
    private var callback: JSCallback?
    private weak var tracker: HSObjectTracker<HSVoiceListener>?

    // A listening listener is active: it stays alive with its callback until it's stopped, even
    // if the user dropped their reference to it. (The recognizer's delegate is weak, so nothing
    // else keeps it alive.)
    @objc private(set) var isListening = false {
        didSet { tracker?.setActive(self, isListening) }
    }

    init(recognizer: any HSSpeechRecognizing, tracker: HSObjectTracker<HSVoiceListener>) {
        self.recognizer = recognizer
        self.tracker = tracker
        super.init()
        // NSSpeechRecognizer defaults to listening only while its app is frontmost, which
        // Hammerspoon rarely is
        recognizer.listensInForegroundOnly = false
        recognizer.delegate = self
    }

    isolated deinit {
        destroy()
        AKGarbage("deinit of HSVoiceListener(\(identifier))")
    }

    func destroy() {
        stop()
        recognizer.delegate = nil
        callback?.detach(from: self)
        callback = nil
    }

    @objc func toString() -> String {
        let n = recognizer.commands?.count ?? 0
        return "<\(typeName): \(n) command\(n == 1 ? "" : "s"), \(isListening ? "listening" : "stopped")>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    // MARK: - Properties

    @objc var commands: [Any] {
        get { recognizer.commands ?? [] }
        set { recognizer.commands = Self.commandStrings(from: newValue) }
    }

    @objc var foregroundOnly: Bool {
        get { recognizer.listensInForegroundOnly }
        set { recognizer.listensInForegroundOnly = newValue }
    }

    @objc var blocksOtherRecognizers: Bool {
        get { recognizer.blocksOtherRecognizers }
        set { recognizer.blocksOtherRecognizers = newValue }
    }

    /// The strings in a JS array of commands. Numbers are accepted as their string form, as they
    /// were in v1's hs.speech.listener; anything else, and empty strings, are skipped.
    static func commandStrings(from values: [Any]) -> [String] {
        values.compactMap { value in
            let command: String
            switch value {
            case let string as String:
                command = string
            case let number as NSNumber where CFGetTypeID(number) != CFBooleanGetTypeID():
                command = number.stringValue
            default:
                AKWarning("hs.voicecontrol: ignoring a command that isn't a string: \(value)")
                return nil
            }
            guard !command.isEmpty else {
                AKWarning("hs.voicecontrol: ignoring an empty command")
                return nil
            }
            return command
        }
    }

    // MARK: - Methods

    @objc @discardableResult func setCallback(_ fn: JSFunction) -> HSVoiceListener {
        callback?.detach(from: self)
        callback = JSCallback(value: fn, owner: self)
        return self
    }

    @objc @discardableResult func start() -> HSVoiceListener {
        guard !isListening else { return self }
        recognizer.startListening()
        isListening = true
        AKDebug("HSVoiceListener(\(identifier)).start(): Started")
        return self
    }

    @objc @discardableResult func stop() -> HSVoiceListener {
        guard isListening else { return self }
        recognizer.stopListening()
        isListening = false
        AKDebug("HSVoiceListener(\(identifier)).stop(): Stopped")
        return self
    }

    // MARK: - NSSpeechRecognizerDelegate

    func speechRecognizer(_ sender: NSSpeechRecognizer, didRecognizeCommand command: String) {
        didRecognize(command)
    }

    func didRecognize(_ command: String) {
        AKDebug("HSVoiceListener(\(identifier)): recognised \"\(command)\"")
        _ = callback?.call(withArguments: [command, self])
    }
}
