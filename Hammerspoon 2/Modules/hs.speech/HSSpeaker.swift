//
//  HSSpeaker.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore
@unsafe @preconcurrency import AVFoundation

/// A text-to-speech speaker, with its own queue of speech. Create one with `hs.speech.create()`.
///
/// Text passed to `speak()` is queued, and spoken after anything already queued. The `voice`,
/// `rate`, `pitch`, `volume` and `prefersAssistiveTechnologySettings` properties apply to speech queued after they are set, and can be
/// overridden for a single utterance with `speak()`'s options.
@objc protocol HSSpeakerAPI: HSTypeAPI, JSExport {
    /// A unique identifier for this speaker.
    /// - Example:
    /// ```js
    /// console.log(hs.speech.create().identifier)
    /// ```
    @objc var identifier: String { get }

    /// {string | null} The identifier of the voice this speaker uses, or `null` for the system's default voice.
    /// Assign a voice's identifier or name (see `hs.speech.voices()`) to change it, or `null` to go back to the default. An unknown voice is ignored, and logged.
    /// - Example:
    /// ```js
    /// const s = hs.speech.create()
    /// s.voice = "Samantha"
    /// console.log(s.voice)  // "com.apple.voice.compact.en-US.Samantha"
    /// ```
    @objc var voice: String? { get set }

    /// The speaking rate, from `0.0` (slowest) to `1.0` (fastest). Defaults to `0.5`, the normal rate.
    /// - Example:
    /// ```js
    /// const s = hs.speech.create()
    /// s.rate = 0.6
    /// ```
    @objc var rate: Double { get set }

    /// The pitch multiplier, from `0.5` to `2.0`. Defaults to `1.0`.
    /// - Example:
    /// ```js
    /// const s = hs.speech.create()
    /// s.pitch = 1.2
    /// ```
    @objc var pitch: Double { get set }

    /// The volume, from `0.0` (silent) to `1.0` (full volume). Defaults to `1.0`.
    /// - Example:
    /// ```js
    /// const s = hs.speech.create()
    /// s.volume = 0.5
    /// ```
    @objc var volume: Double { get set }

    /// Whether to speak with the settings of a running assistive technology, such as VoiceOver's voice and rate, instead of this speaker's `voice`, `rate`, `pitch` and `volume`. Defaults to `false`.
    /// Has no effect when no assistive technology is running.
    /// - Example:
    /// ```js
    /// const s = hs.speech.create()
    /// s.prefersAssistiveTechnologySettings = true
    /// s.speak("Spoken like VoiceOver, if it's running")
    /// ```
    @objc var prefersAssistiveTechnologySettings: Bool { get set }

    /// Whether this speaker is speaking, paused or has speech queued.
    /// - Example:
    /// ```js
    /// if (!s.isSpeaking) s.speak("Ready")
    /// ```
    @objc var isSpeaking: Bool { get }

    /// Whether this speaker has been paused with `pause()`.
    /// - Example:
    /// ```js
    /// if (s.isPaused) s.resume()
    /// ```
    @objc var isPaused: Bool { get }

    /// Queues text to be spoken. Speech queued by earlier calls is spoken first.
    /// - Note: A speaker with speech queued keeps speaking even if you don't keep a reference to it
    /// - Parameter text: The text to speak.
    /// - Parameter options?: {HSSpeechOptions} How to speak this text, overriding the speaker's properties.
    /// - Returns: {Promise<boolean>} Resolves to `true` when the text has been spoken, or `false` if it was interrupted by `stop()`. Rejects if an option is invalid, such as an unknown voice
    /// - Example:
    /// ```js
    /// const s = hs.speech.create()
    /// s.speak("First")
    /// s.speak("Second, and louder", { volume: 1.0, pitch: 1.3 })
    ///     .then(finished => console.log("Finished: " + finished))
    /// ```
    @objc func speak(_ text: String, _ options: [String: Any]?) -> JSPromise?

    /// Stops speaking immediately, discarding any queued speech.
    /// The Promises of the interrupted utterances resolve to `false`.
    /// - Returns: This speaker, for chaining.
    /// - Example:
    /// ```js
    /// s.stop().speak("Never mind that")
    /// ```
    @objc @discardableResult func stop() -> HSSpeaker

    /// Pauses speech, which can be continued with `resume()`. Queued speech stays queued.
    /// - Parameter atWordBoundary?: If `true`, finishes the current word before pausing. Defaults to `false`, which pauses immediately.
    /// - Returns: This speaker, for chaining.
    /// - Example:
    /// ```js
    /// s.pause()
    /// ```
    @objc @discardableResult func pause(_ atWordBoundary: Bool) -> HSSpeaker

    /// Continues speech paused by `pause()`.
    /// - Returns: This speaker, for chaining.
    /// - Example:
    /// ```js
    /// s.resume()
    /// ```
    @objc @discardableResult func resume() -> HSSpeaker
}

@_documentation(visibility: private)
@MainActor
@objc class HSSpeaker: NSObject, HSSpeakerAPI, HSTrackedObject {
    @objc var typeName = "HSSpeaker"
    @objc let identifier = UUID().uuidString

    private let synthesizer = AVSpeechSynthesizer()
    private weak var tracker: HSObjectTracker<HSSpeaker>?
    private var isDestroyed = false

    private var voiceIdentifier: String?
    private var _rate = Double(AVSpeechUtteranceDefaultSpeechRate)
    private var _pitch = 1.0
    private var _volume = 1.0
    @objc var prefersAssistiveTechnologySettings = false

    /// An utterance that has been queued and not yet finished or cancelled, with the Promise
    /// that speak() returned for it
    private struct PendingUtterance {
        let utterance: AVSpeechUtterance
        let promise: JSPromiseHolder?
        /// Queue position, so stop() settles Promises in the order speak() was called
        let sequence: Int
    }
    private var nextSequence = 0

    /// Queued speech, keyed by utterance. Holding the utterance keeps its identity unique while
    /// it's queued. A speaker with speech queued is active, so it speaks to the end, and settles
    /// its Promises, even if the user drops their reference to it.
    private var pending: [ObjectIdentifier: PendingUtterance] = [:] {
        didSet { tracker?.setActive(self, !pending.isEmpty, finishesOnItsOwn: true) }
    }

    init(tracker: HSObjectTracker<HSSpeaker>) {
        self.tracker = tracker
        super.init()
        synthesizer.delegate = self
    }

    isolated deinit {
        destroy()
        AKGarbage("deinit of HSSpeaker(\(identifier))")
    }

    func destroy() {
        guard !isDestroyed else { return }
        isDestroyed = true
        synthesizer.delegate = nil
        synthesizer.stopSpeaking(at: .immediate)
        // The JSContext may be going away, so the Promises are dropped rather than settled
        pending = [:]
    }

    @objc func toString() -> String {
        let n = pending.count
        return "<\(typeName): \(n) utterance\(n == 1 ? "" : "s") queued>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    // MARK: - Properties

    @objc var voice: String? {
        get { voiceIdentifier }
        set {
            guard let name = optionalPropertyString(newValue, emptyIsOmitted: true) else {
                voiceIdentifier = nil
                return
            }
            guard let found = HSSpeechModule.findVoice(name) else {
                AKWarning("hs.speech: unknown voice '\(name)', see hs.speech.voices()")
                return
            }
            voiceIdentifier = found.identifier
        }
    }

    @objc var rate: Double {
        get { _rate }
        set { _rate = Self.clamp(newValue, Double(AVSpeechUtteranceMinimumSpeechRate), Double(AVSpeechUtteranceMaximumSpeechRate)) }
    }

    @objc var pitch: Double {
        get { _pitch }
        set { _pitch = Self.clamp(newValue, 0.5, 2.0) }
    }

    @objc var volume: Double {
        get { _volume }
        set { _volume = Self.clamp(newValue, 0.0, 1.0) }
    }

    @objc var isSpeaking: Bool { !pending.isEmpty }

    @objc var isPaused: Bool { synthesizer.isPaused }

    // MARK: - Speaking

    @objc func speak(_ text: String, _ options: [String: Any]?) -> JSPromise? {
        guard let context = JSContext.current() else { return nil }
        let utterance: AVSpeechUtterance
        do {
            utterance = try makeUtterance(text, options ?? [:])
        } catch {
            AKError("hs.speech speak(): \(error.message)")
            return context.createRejectedPromise(with: error.message)
        }
        guard !isDestroyed else {
            return context.createRejectedPromise(with: "this speaker has been destroyed")
        }
        return wrapAsyncInJSPromise(in: context) { [self] holder in
            nextSequence += 1
            pending[ObjectIdentifier(utterance)] = PendingUtterance(utterance: utterance, promise: holder, sequence: nextSequence)
            synthesizer.speak(utterance)
        }
    }

    @objc @discardableResult func stop() -> HSSpeaker {
        synthesizer.stopSpeaking(at: .immediate)
        // Settled now rather than from the delegate's didCancel, so the Promises settle in order
        // and speech queued straight after stop() isn't mistaken for the cancelled speech.
        // Inactive before the Promises settle (see HSSound's didFinishPlaying).
        let interrupted = pending.values.sorted { $0.sequence < $1.sequence }
        pending = [:]
        for item in interrupted {
            item.promise?.resolveWith(false)
        }
        return self
    }

    @objc @discardableResult func pause(_ atWordBoundary: Bool) -> HSSpeaker {
        synthesizer.pauseSpeaking(at: atWordBoundary ? .word : .immediate)
        return self
    }

    @objc @discardableResult func resume() -> HSSpeaker {
        synthesizer.continueSpeaking()
        return self
    }

    /// Called when the synthesizer has finished (or cancelled) an utterance. Cancellation is
    /// reported only by stop() and destroy(), which have already removed every utterance, so
    /// anything still pending here was spoken to the end. AVSpeechSynthesizer reports both
    /// didCancel and didFinish for a cancelled utterance; the second finds nothing to do.
    private func utteranceEnded(_ id: ObjectIdentifier) {
        guard let item = pending.removeValue(forKey: id) else { return }
        item.promise?.resolveWith(true)
    }

    // MARK: - Utterances

    struct OptionError: Error {
        let message: String
    }

    /// Builds the utterance speak() queues, from the speaker's properties and the options.
    /// Internal rather than private so tests can check which settings reach it.
    func makeUtterance(_ text: String, _ options: [String: Any]) throws(OptionError) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)

        if let voiceOption = options["voice"] {
            guard let name = voiceOption as? String, let found = HSSpeechModule.findVoice(name) else {
                throw OptionError(message: "unknown voice '\(voiceOption)', see hs.speech.voices()")
            }
            utterance.voice = found
        } else if let languageOption = options["language"] {
            guard let language = languageOption as? String, let found = AVSpeechSynthesisVoice(language: language) else {
                throw OptionError(message: "no voice is installed for language '\(languageOption)'")
            }
            utterance.voice = found
        } else if let voiceIdentifier {
            // Looked up again in case the voice has been removed since it was chosen; if it
            // has, the system default is used
            utterance.voice = AVSpeechSynthesisVoice(identifier: voiceIdentifier)
        }

        utterance.rate = Float(try number(options, "rate", default: _rate,
                                          in: Double(AVSpeechUtteranceMinimumSpeechRate)...Double(AVSpeechUtteranceMaximumSpeechRate)))
        utterance.pitchMultiplier = Float(try number(options, "pitch", default: _pitch, in: 0.5...2.0))
        utterance.volume = Float(try number(options, "volume", default: _volume, in: 0.0...1.0))
        utterance.preUtteranceDelay = try number(options, "preDelay", default: 0, in: 0...Double.greatestFiniteMagnitude)
        utterance.postUtteranceDelay = try number(options, "postDelay", default: 0, in: 0...Double.greatestFiniteMagnitude)
        utterance.prefersAssistiveTechnologySettings = try bool(options, "prefersAssistiveTechnologySettings",
                                                                default: prefersAssistiveTechnologySettings)
        return utterance
    }

    private func number(_ options: [String: Any], _ key: String, default fallback: Double,
                        in range: ClosedRange<Double>) throws(OptionError) -> Double {
        guard let value = options[key] else { return fallback }
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
            throw OptionError(message: "\(key) must be a number")
        }
        let double = number.doubleValue
        guard range.contains(double) else {
            throw OptionError(message: "\(key) must be between \(range.lowerBound) and \(range.upperBound), not \(double)")
        }
        return double
    }

    private func bool(_ options: [String: Any], _ key: String, default fallback: Bool) throws(OptionError) -> Bool {
        guard let value = options[key] else { return fallback }
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
            throw OptionError(message: "\(key) must be a boolean")
        }
        return number.boolValue
    }

    private static func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        guard value.isFinite else { return lower }
        return min(max(value, lower), upper)
    }
}

// MARK: - AVSpeechSynthesizerDelegate

extension HSSpeaker: AVSpeechSynthesizerDelegate {
    // AVSpeechSynthesizer calls its delegate on the main thread in practice, but doesn't document
    // it, so anything else is sent there. Only the utterance's identity crosses threads.
    nonisolated private func deliverEnd(of utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        if Thread.isMainThread {
            MainActor.assumeIsolated { utteranceEnded(id) }
        } else {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.utteranceEnded(id) }
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        deliverEnd(of: utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        deliverEnd(of: utterance)
    }
}
