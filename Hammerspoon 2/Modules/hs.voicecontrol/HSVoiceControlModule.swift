//
//  HSVoiceControlModule.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore
import AppKit

// MARK: - API

/// Listen for spoken commands.
///
/// Create a listener with the phrases it should recognise, give it a callback and start it. When
/// the user says one of the phrases, the callback is called with the phrase that was recognised.
/// Recognition is limited to the listener's commands, so short phrases are recognised quickly and
/// reliably, and nothing else that is said is reported.
///
/// Speech is recognised on this Mac by macOS's speech recognition service, using the default input
/// device. The first time a listener starts, macOS may download speech recognition assets for the
/// user's language, and may ask for permission to use the microphone.
///
/// ## Quick start
///
/// ```js
/// const listener = hs.voicecontrol.create(["open terminal", "what time is it"])
/// listener.setCallback(command => {
///     if (command === "open terminal") hs.application.launchOrFocus("com.apple.Terminal")
///     if (command === "what time is it") hs.speech.speak(new Date().toLocaleTimeString())
/// })
/// listener.start()
/// ```
@objc protocol HSVoiceControlModuleAPI: JSExport {
    /// Creates a listener for spoken commands. Call `setCallback()` and `start()` on it to begin
    /// recognising them.
    /// - Note: A started listener, and its callback, stay alive until it's stopped, even if you don't keep a reference to it
    /// - Parameter commands?: {string[]} The phrases to listen for. They can also be set later with the listener's `commands` property
    /// - Returns: {HSVoiceListener | null} A new listener, or `null` if macOS's speech recognition isn't available
    /// - Example:
    /// ```js
    /// const listener = hs.voicecontrol.create(["hello computer"])
    /// listener.setCallback(command => console.log("Heard: " + command)).start()
    /// ```
    @objc func create(_ commands: [Any]?) -> HSVoiceListener?
}

// MARK: - Implementation

@_documentation(visibility: private)
@MainActor
@objc class HSVoiceControlModule: NSObject, HSModuleAPI, HSVoiceControlModuleAPI {
    var moduleName = "hs.voicecontrol"
    let engineID: UUID

    // Listening listeners are kept alive by the tracker while active; stopped ones are ordinary
    // garbage once the user drops them
    private var listeners = HSObjectTracker<HSVoiceListener>()

    /// Makes the recognizer behind each listener. Replaceable, so tests can listen without
    /// turning on the microphone.
    var makeRecognizer: @MainActor () -> (any HSSpeechRecognizing)? = { NSSpeechRecognizer() }

    required init(engineID: UUID) {
        self.engineID = engineID
        super.init()
        AKGarbage("Init of \(moduleName): \(engineID)")
    }

    func shutdown() {
        listeners.shutdown()
    }

    isolated deinit {
        shutdown()
        AKGarbage("Deinit of \(moduleName): \(engineID)")
    }

    @objc func toString() -> String {
        let n = listeners.activeCount
        return "<\(moduleName): \(n) listening listener\(n == 1 ? "" : "s")>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    // MARK: - HSVoiceControlModuleAPI

    @objc func create(_ commands: [Any]?) -> HSVoiceListener? {
        guard let recognizer = makeRecognizer() else {
            AKError("hs.voicecontrol.create(): macOS's speech recognizer could not be created")
            return nil
        }
        let listener = HSVoiceListener(recognizer: recognizer, tracker: listeners)
        if let commands {
            listener.commands = commands
        }
        listeners.add(listener)
        return listener
    }
}
