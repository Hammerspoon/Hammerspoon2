//
//  HSSpeechModule.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore
import AppKit
@unsafe @preconcurrency import AVFoundation

// MARK: - API

/// Speak text aloud with the system's text-to-speech voices, and send announcements to VoiceOver.
///
/// `hs.speech.speak()` queues speech on a shared speaker, so quick messages are spoken one after
/// another rather than over each other. Call `hs.speech.stop()` to silence it and clear the queue.
/// For independent queues with their own voice and rate, create speakers with `hs.speech.create()`.
///
/// Voices, including enhanced and premium ones, are downloaded in
/// **System Settings → Accessibility → Spoken Content → System Voice → Manage Voices**.
/// Personal Voices, which sound like the user, are listed and can be spoken with once
/// `hs.permissions.requestPersonalVoice()` has been granted.
///
/// ## Quick start
///
/// ```js
/// hs.speech.speak("Hello from Hammerspoon")
///
/// // Wait for speech to finish
/// hs.speech.speak("Battery low").then(finished => console.log("Done: " + finished))
///
/// // Interrupt whatever is being said
/// hs.speech.stop()
/// hs.speech.speak("Urgent message")
///
/// // If VoiceOver is running, have it speak in the user's VoiceOver voice
/// // (see announce() for the VoiceOver settings this needs)
/// if (hs.speech.isVoiceOverRunning) hs.speech.announce("Build finished")
/// ```
///
/// - Typedef HSSpeechOptions: How an utterance is spoken. Every field is optional; a speaker's own properties are used for any that are missing
///   - voice?: {string} The identifier or name of a voice, e.g. `"com.apple.voice.compact.en-US.Samantha"` or `"Samantha"`. See `hs.speech.voices()`
///   - language?: {string} A BCP-47 language code, e.g. `"fr-FR"`. Speaks with the system's default voice for that language. Ignored if `voice` is given
///   - rate?: {number} The speaking rate, from `0.0` (slowest) to `1.0` (fastest). `0.5` is the normal rate
///   - pitch?: {number} The pitch multiplier, from `0.5` to `2.0`. `1.0` is the normal pitch
///   - volume?: {number} The volume, from `0.0` (silent) to `1.0` (full volume)
///   - preDelay?: {number} Seconds to wait before speaking this utterance
///   - postDelay?: {number} Seconds to wait after speaking this utterance, before the next one
///   - prefersAssistiveTechnologySettings?: {boolean} Whether to speak with the settings of a running assistive technology, such as VoiceOver's voice and rate, instead of the other options. Has no effect when no assistive technology is running
/// - Typedef HSSpeechVoice: A text-to-speech voice installed on this Mac
///   - identifier: {string} The voice's unique identifier, which can be passed as the `voice` option
///   - name: {string} The voice's display name, e.g. `"Samantha"`
///   - language: {string} The voice's BCP-47 language code, e.g. `"en-US"`
///   - quality: {"default" | "enhanced" | "premium"} The voice's quality. Enhanced and premium voices are larger downloads
///   - gender: {"male" | "female" | "unspecified"} The voice's gender
///   - isPersonalVoice: {boolean} Whether this is a Personal Voice the user created. See `hs.permissions.requestPersonalVoice()`
///   - isNoveltyVoice: {boolean} Whether this is a novelty voice, such as `"Bells"` or `"Zarvox"`
@objc protocol HSSpeechModuleAPI: JSExport {
    /// Queues text to be spoken by the shared speaker. Speech queued by earlier calls is spoken first.
    /// - Note: Queued speech is spoken to the end even if you don't keep the returned Promise
    /// - Parameter text: The text to speak.
    /// - Parameter options?: {HSSpeechOptions} How to speak this text.
    /// - Returns: {Promise<boolean>} Resolves to `true` when the text has been spoken, or `false` if it was interrupted by `stop()`. Rejects if an option is invalid, such as an unknown voice
    /// - Example:
    /// ```js
    /// hs.speech.speak("Hello")
    /// hs.speech.speak("Bonjour", { language: "fr-FR", rate: 0.4 })
    /// hs.speech.speak("All done").then(finished => {
    ///     if (finished) console.log("Finished speaking")
    /// })
    /// ```
    @objc func speak(_ text: String, _ options: [String: Any]?) -> JSPromise?

    /// Stops the shared speaker immediately, discarding any queued speech.
    /// The Promises of the interrupted utterances resolve to `false`.
    /// - Example:
    /// ```js
    /// hs.speech.stop()
    /// hs.speech.speak("Something more important")
    /// ```
    @objc func stop()

    /// Whether the shared speaker is speaking, paused or has speech queued.
    /// - Example:
    /// ```js
    /// if (!hs.speech.isSpeaking) hs.speech.speak("Nothing else to say")
    /// ```
    @objc var isSpeaking: Bool { get }

    /// Creates a speaker, with its own queue of speech and its own voice, rate, pitch and volume.
    /// Each speaker speaks independently, so several can talk at once.
    /// - Returns: A new `HSSpeaker`.
    /// - Example:
    /// ```js
    /// const narrator = hs.speech.create()
    /// narrator.voice = "Samantha"
    /// narrator.rate = 0.55
    /// narrator.speak("Once upon a time")
    /// ```
    @objc func create() -> HSSpeaker

    /// The text-to-speech voices installed on this Mac, sorted by language and name.
    /// The user's Personal Voices are only included once `hs.permissions.requestPersonalVoice()` has been granted.
    /// - Parameter language?: A BCP-47 language code, or a language prefix such as `"en"`, to list only the voices for that language.
    /// - Returns: {HSSpeechVoice[]} The installed voices.
    /// - Example:
    /// ```js
    /// hs.speech.voices("en").forEach(v => console.log(v.name + " (" + v.language + ", " + v.quality + ")"))
    /// ```
    @objc func voices(_ language: String?) -> [[String: Any]]

    /// The system's default voice for a language.
    /// - Parameter language?: A BCP-47 language code, e.g. `"de-DE"`. Defaults to the user's current language.
    /// - Returns: {HSSpeechVoice | null} The default voice, or `null` if no voice is installed for that language.
    /// - Example:
    /// ```js
    /// console.log(hs.speech.defaultVoice().name)
    /// ```
    @objc func defaultVoice(_ language: String?) -> [String: Any]?

    /// Whether VoiceOver is running.
    /// - Example:
    /// ```js
    /// if (hs.speech.isVoiceOverRunning) {
    ///     hs.speech.announce("Wi-Fi disconnected")
    /// } else {
    ///     hs.speech.speak("Wi-Fi disconnected")
    /// }
    /// ```
    @objc var isVoiceOverRunning: Bool { get }

    /// Asks VoiceOver to speak an announcement, using the user's VoiceOver voice and settings.
    /// Does nothing if VoiceOver isn't running.
    ///
    /// Announcements are sent with VoiceOver's AppleScript support, which works while another app
    /// is in front. Two things must be allowed first:
    /// - **"Allow VoiceOver to be controlled with AppleScript"** must be turned on in VoiceOver Utility's
    ///   General settings.
    /// - Hammerspoon 2 must be allowed to control VoiceOver. macOS asks the first time an announcement
    ///   is made; afterwards it's in **System Settings → Privacy & Security → Automation**.
    ///
    /// If either is missing, the Promise resolves to `false` and a warning is logged to the Console.
    /// Announcements are passed to VoiceOver one at a time, in the order they were made.
    /// - Parameter text: The text to announce.
    /// - Returns: {Promise<boolean>} Resolves to `true` once VoiceOver has accepted the announcement, or `false` if VoiceOver isn't running or refused it
    /// - Example:
    /// ```js
    /// hs.speech.announce("Battery at 10 percent").then(announced => {
    ///     if (!announced) hs.speech.speak("Battery at 10 percent")
    /// })
    /// ```
    @objc func announce(_ text: String) -> JSPromise?
}

// MARK: - Implementation

@_documentation(visibility: private)
@MainActor
@objc class HSSpeechModule: NSObject, HSModuleAPI, HSSpeechModuleAPI {
    var moduleName = "hs.speech"
    let engineID: UUID
    private var speakers = HSObjectTracker<HSSpeaker>()

    /// The speaker behind the module-level speak()/stop()/isSpeaking, created on first use.
    /// Owned by the module, and also tracked, so shutdown() destroys it with the others.
    private var sharedSpeaker: HSSpeaker?

    /// Runs announce()'s AppleScript in the OSA helper, since VoiceOver ignores accessibility
    /// announcements from apps that aren't frontmost (#545)
    private let scriptRunner = HSOSAScriptRunner()

    /// The most recent announcement, which the next one waits for, so the helper (which runs
    /// scripts concurrently) delivers them to VoiceOver in the order announce() was called
    private var lastAnnouncement: Task<Void, Never>?
    private var isShutDown = false

    /// Whether VoiceOver is on. Replaceable, so tests can exercise announce() without VoiceOver.
    var voiceOverStatus: @MainActor () -> Bool = { NSWorkspace.shared.isVoiceOverEnabled }

    /// Runs an AppleScript and returns whether it succeeded, and its error message if not.
    /// Replaceable, so tests can exercise announce() without VoiceOver.
    var runAppleScript: @MainActor (String) async -> (success: Bool, message: String)

    required init(engineID: UUID) {
        self.engineID = engineID
        let runner = scriptRunner
        runAppleScript = { source in
            do {
                let (success, _, raw) = try await runner.run(source: source, language: "AppleScript")
                return (success, raw)
            } catch {
                return (false, "XPC error: \(error.localizedDescription)")
            }
        }
        super.init()
        AKGarbage("Init of \(moduleName): \(engineID)")
    }

    func shutdown() {
        speakers.shutdown()
        sharedSpeaker = nil
        // Queued announcements are dropped, and their Promises left unsettled, as the JSContext
        // may be going away
        isShutDown = true
        lastAnnouncement?.cancel()
        lastAnnouncement = nil
        scriptRunner.shutdown()
    }

    isolated deinit {
        shutdown()
        AKGarbage("Deinit of \(moduleName): \(engineID)")
    }

    @objc func toString() -> String {
        let n = speakers.activeCount
        return "<\(moduleName): \(n) speaking speaker\(n == 1 ? "" : "s")>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    // MARK: - HSSpeechModuleAPI

    @objc func speak(_ text: String, _ options: [String: Any]?) -> JSPromise? {
        let speaker = sharedSpeaker ?? create()
        sharedSpeaker = speaker
        return speaker.speak(text, options)
    }

    @objc func stop() {
        sharedSpeaker?.stop()
    }

    @objc var isSpeaking: Bool { sharedSpeaker?.isSpeaking ?? false }

    @objc func create() -> HSSpeaker {
        let speaker = HSSpeaker(tracker: speakers)
        speakers.add(speaker)
        return speaker
    }

    @objc func voices(_ language: String?) -> [[String: Any]] {
        let prefix = Self.normalized(language)?.lowercased()
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { voice in
                guard let prefix else { return true }
                let lang = voice.language.lowercased()
                return lang == prefix || lang.hasPrefix(prefix + "-")
            }
            .sorted { ($0.language, $0.name) < ($1.language, $1.name) }
            .map(Self.describe)
    }

    @objc func defaultVoice(_ language: String?) -> [String: Any]? {
        AVSpeechSynthesisVoice(language: Self.normalized(language)).map(Self.describe)
    }

    @objc var isVoiceOverRunning: Bool { voiceOverStatus() }

    @objc func announce(_ text: String) -> JSPromise? {
        guard let context = JSContext.current() else {
            AKError("hs.speech.announce: called outside a JS context")
            return nil
        }
        // Checked first: telling VoiceOver anything when it's off would launch it, turning it on
        guard !isShutDown, voiceOverStatus() else {
            return context.createResolvedPromise(with: false)
        }

        let source = Self.announcementScript(for: text)
        let previous = lastAnnouncement
        return wrapAsyncInJSPromise(in: context) { [self] holder in
            lastAnnouncement = Task { [weak self] in
                await previous?.value
                guard let self, !self.isShutDown, !Task.isCancelled else { return }
                // Checked again, since VoiceOver may have been turned off while this waited
                guard self.voiceOverStatus() else {
                    holder.resolveWith(false)
                    return
                }
                let (success, message) = await self.runAppleScript(source)
                guard !self.isShutDown else { return }
                if !success {
                    AKWarning("hs.speech.announce: VoiceOver didn't accept the announcement (\(message)). Check that \"Allow VoiceOver to be controlled with AppleScript\" is on in VoiceOver Utility, and that Hammerspoon 2 may control VoiceOver in System Settings → Privacy & Security → Automation.")
                }
                holder.resolveWith(success)
            }
        }
    }

    // MARK: - Helpers

    /// The AppleScript that has VoiceOver speak `text`. The timeout keeps an unresponsive
    /// VoiceOver from holding up the announcements queued behind this one for the default 2 minutes.
    nonisolated static func announcementScript(for text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return """
            with timeout of 10 seconds
                tell application "VoiceOver" to output "\(escaped)"
            end timeout
            """
    }

    /// An omitted trailing String? argument arrives from JS as the literal "undefined"
    nonisolated static func normalized(_ string: String?) -> String? {
        guard let string, !string.isEmpty, string != "undefined", string != "null" else { return nil }
        return string
    }

    nonisolated static func describe(_ voice: AVSpeechSynthesisVoice) -> [String: Any] {
        let quality = switch voice.quality {
        case .enhanced: "enhanced"
        case .premium: "premium"
        default: "default"
        }
        let gender = switch voice.gender {
        case .male: "male"
        case .female: "female"
        default: "unspecified"
        }
        return [
            "identifier": voice.identifier,
            "name": voice.name,
            "language": voice.language,
            "quality": quality,
            "gender": gender,
            "isPersonalVoice": voice.voiceTraits.contains(.isPersonalVoice),
            "isNoveltyVoice": voice.voiceTraits.contains(.isNoveltyVoice),
        ]
    }

    /// Finds an installed voice by identifier, or else by name (ignoring case). Several voices can
    /// share a name (e.g. the compact and enhanced "Samantha"), so the best quality one wins.
    nonisolated static func findVoice(_ nameOrIdentifier: String) -> AVSpeechSynthesisVoice? {
        if let voice = AVSpeechSynthesisVoice(identifier: nameOrIdentifier) {
            return voice
        }
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.name.caseInsensitiveCompare(nameOrIdentifier) == .orderedSame }
            .max { $0.quality.rawValue < $1.quality.rawValue }
    }
}
