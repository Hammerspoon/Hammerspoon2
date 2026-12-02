//
//  HSSpeechIntegrationTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
import AVFoundation
@testable import Hammerspoon_2

// Speech in these tests is spoken at volume 0, so the tests are silent but still take as long
// to speak as real speech does.

@Suite("hs.speech tests", .serialized)
struct HSSpeechTests {

    // MARK: - Suite 1: API structure

    @Suite("hs.speech API structure tests")
    struct HSSpeechStructureTests {
        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSSpeechModule.self, as: "speech")
            return harness
        }

        @Test("Module members have the expected types")
        func testModuleMembers() {
            let harness = makeHarness()
            for name in ["speak", "stop", "create", "voices", "defaultVoice", "announce"] {
                #expect(harness.evalTypeOf("hs.speech.\(name)") == "function", "hs.speech.\(name)")
            }
            #expect(harness.evalBool("hs.speech.isSpeaking") == false)
            #expect(harness.evalTypeOf("hs.speech.isVoiceOverRunning") == "boolean")
        }

        @Test("A new speaker has the default settings")
        func testSpeakerDefaults() {
            let harness = makeHarness()
            harness.eval("var s = hs.speech.create()")
            #expect(harness.evalString("s.typeName") == "HSSpeaker")
            #expect(harness.evalTypeOf("s.identifier") == "string")
            harness.expectTrue("s.voice === null")
            #expect(harness.evalDouble("s.rate") == 0.5)
            #expect(harness.evalDouble("s.pitch") == 1.0)
            #expect(harness.evalDouble("s.volume") == 1.0)
            #expect(harness.evalBool("s.prefersAssistiveTechnologySettings") == false)
            #expect(harness.evalBool("s.isSpeaking") == false)
            #expect(harness.evalBool("s.isPaused") == false)
            for name in ["speak", "stop", "pause", "resume"] {
                #expect(harness.evalTypeOf("s.\(name)") == "function", "s.\(name)")
            }
            #expect(!harness.hasException)
        }

        @Test("Two speakers have different identifiers")
        func testUniqueIdentifiers() {
            makeHarness().expectTrue("hs.speech.create().identifier !== hs.speech.create().identifier")
        }
    }

    // MARK: - Suite 2: Voices and settings

    @Suite("hs.speech voice and settings tests")
    struct HSSpeechVoiceTests {
        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSSpeechModule.self, as: "speech")
            return harness
        }

        @Test("voices() describes every installed voice")
        func testVoices() {
            let harness = makeHarness()
            harness.eval("var v = hs.speech.voices()")
            harness.expectTrue("Array.isArray(v) && v.length > 0")
            harness.expectTrue("""
                v.every(x => typeof x.identifier === 'string' && typeof x.name === 'string'
                    && typeof x.language === 'string'
                    && ['default', 'enhanced', 'premium'].includes(x.quality)
                    && ['male', 'female', 'unspecified'].includes(x.gender)
                    && typeof x.isPersonalVoice === 'boolean' && typeof x.isNoveltyVoice === 'boolean')
                """)
            #expect(!harness.hasException)
        }

        @Test("voices(language) lists only that language's voices")
        func testVoicesForLanguage() {
            let harness = makeHarness()
            harness.eval("var en = hs.speech.voices('en')")
            harness.expectTrue("en.length > 0 && en.every(x => x.language.toLowerCase().startsWith('en-'))")
            harness.expectTrue("hs.speech.voices('xx-NOPE').length === 0")
        }

        @Test("defaultVoice() returns an installed voice, or null for an unknown language")
        func testDefaultVoice() {
            let harness = makeHarness()
            harness.expectTrue("hs.speech.voices().some(v => v.identifier === hs.speech.defaultVoice().identifier)")
            harness.expectTrue("hs.speech.defaultVoice('en-US').language === 'en-US'")
            harness.expectTrue("hs.speech.defaultVoice('xx-NOPE') === null")
        }

        @Test("voice can be set by name or identifier, ignores unknown voices, and resets with null")
        func testVoiceProperty() {
            let harness = makeHarness()
            harness.eval("""
                var target = hs.speech.voices('en')[0]
                var s = hs.speech.create()
                s.voice = target.identifier
                var byIdentifier = s.voice
                s.voice = '__no_such_voice__'
                var afterUnknown = s.voice
                s.voice = null
                var afterNull = s.voice
                s.voice = target.name
                var byName = s.voice
                """)
            harness.expectTrue("byIdentifier === target.identifier")
            harness.expectTrue("afterUnknown === target.identifier")
            harness.expectTrue("afterNull === null")
            // Several voices can share a name; the best quality one is chosen
            harness.expectTrue("hs.speech.voices().some(v => v.identifier === byName && v.name === target.name)")
            #expect(!harness.hasException)
        }

        @Test("rate, pitch and volume are clamped to their ranges")
        func testClamping() {
            let harness = makeHarness()
            harness.eval("var s = hs.speech.create(); s.rate = 5; s.pitch = 0; s.volume = -1")
            #expect(harness.evalDouble("s.rate") == 1.0)
            #expect(harness.evalDouble("s.pitch") == 0.5)
            #expect(harness.evalDouble("s.volume") == 0.0)
            harness.eval("s.rate = 0.25; s.pitch = 1.5; s.volume = 0.75")
            #expect(harness.evalDouble("s.rate") == 0.25)
            #expect(harness.evalDouble("s.pitch") == 1.5)
            #expect(harness.evalDouble("s.volume") == 0.75)
        }

        @Test("speak() rejects invalid options without queueing anything", arguments: [
            "{ voice: '__no_such_voice__' }",
            "{ voice: 42 }",
            "{ language: 'xx-NOPE' }",
            "{ rate: 2 }",
            "{ pitch: 'high' }",
            "{ volume: true }",
            "{ preDelay: -1 }",
            "{ prefersAssistiveTechnologySettings: 1 }",
        ])
        func testInvalidOptionsReject(options: String) {
            let harness = makeHarness()
            var rejection: String?
            harness.registerCallback("onRejected") { (message: String) in rejection = message }
            harness.eval("""
                var s = hs.speech.create()
                s.speak('hello', \(options)).then(() => onRejected('resolved'), (e) => onRejected(String(e)))
                """)
            #expect(harness.waitFor(timeout: 1.0) { rejection != nil })
            #expect(rejection != nil && rejection != "resolved", "rejection: \(rejection ?? "none")")
            #expect(harness.evalBool("s.isSpeaking") == false)
        }

        @Test("prefersAssistiveTechnologySettings can be set on a speaker")
        func testPrefersAssistiveTechnologySettingsProperty() {
            let harness = makeHarness()
            harness.eval("var s = hs.speech.create(); s.prefersAssistiveTechnologySettings = true")
            #expect(harness.evalBool("s.prefersAssistiveTechnologySettings") == true)
            harness.eval("s.prefersAssistiveTechnologySettings = false")
            #expect(harness.evalBool("s.prefersAssistiveTechnologySettings") == false)
        }

        @Test("prefersAssistiveTechnologySettings reaches the utterance, from the speaker or overridden by the options")
        func testPrefersAssistiveTechnologySettingsReachesUtterance() throws {
            let harness = makeHarness()
            let speaker = try #require(harness.evalValue("var s = hs.speech.create(); s")?.toObject() as? HSSpeaker)

            #expect(try speaker.makeUtterance("x", [:]).prefersAssistiveTechnologySettings == false)
            #expect(try speaker.makeUtterance("x", ["prefersAssistiveTechnologySettings": true])
                .prefersAssistiveTechnologySettings == true)

            harness.eval("s.prefersAssistiveTechnologySettings = true")
            #expect(try speaker.makeUtterance("x", [:]).prefersAssistiveTechnologySettings == true)
            #expect(try speaker.makeUtterance("x", ["prefersAssistiveTechnologySettings": false])
                .prefersAssistiveTechnologySettings == false)
        }

        @Test("Personal Voices are listed only with Personal Voice permission, which hs.permissions reports")
        func testPersonalVoicePermission() {
            let harness = makeHarness()
            harness.loadModule(HSPermissionsModule.self, as: "permissions")
            let authorized = AVSpeechSynthesizer.personalVoiceAuthorizationStatus == .authorized
            // requestPersonalVoice() isn't called: it can show a system dialog
            #expect(harness.evalTypeOf("hs.permissions.requestPersonalVoice") == "function")
            #expect(harness.evalBool("hs.permissions.checkPersonalVoice()") == authorized)
            if !authorized {
                harness.expectTrue("hs.speech.voices().every(v => v.isPersonalVoice === false)")
            }
            #expect(!harness.hasException)
        }

    }

    // MARK: - Suite 2b: VoiceOver announcements

    /// VoiceOver isn't running in CI, so these replace the module's VoiceOver check and its
    /// AppleScript runner, and check what announce() asks VoiceOver to do.
    @Suite("hs.speech announce tests")
    struct HSSpeechAnnounceTests {
        /// Records the scripts announce() runs. Each script's reply is delayed by `delays`, in the
        /// order the scripts start, and its success comes from `results`.
        @MainActor
        final class FakeScriptRunner {
            var started: [String] = []
            var delays: [Duration] = []
            var results: [Bool] = []

            func run(_ source: String) async -> (success: Bool, message: String) {
                let index = started.count
                started.append(source)
                if index < delays.count { try? await Task.sleep(for: delays[index]) }
                let success = index < results.count ? results[index] : true
                return (success, success ? "" : "VoiceOver got an error")
            }
        }

        private func makeHarness(voiceOver: Bool, runner: FakeScriptRunner) -> (JSTestHarness, HSSpeechModule) {
            let module = HSSpeechModule(engineID: UUID())
            module.voiceOverStatus = { voiceOver }
            module.runAppleScript = { await runner.run($0) }
            let harness = JSTestHarness()
            harness.loadModule(module, as: "speech")
            return (harness, module)
        }

        @Test("announce() resolves false without running a script when VoiceOver is off")
        func testAnnounceWithoutVoiceOver() async {
            let runner = FakeScriptRunner()
            let (harness, _) = makeHarness(voiceOver: false, runner: runner)
            var result: Bool?
            harness.registerCallback("onResult") { (value: Bool) in result = value }
            harness.eval("hs.speech.announce('hello').then(onResult)")
            #expect(await harness.waitForAsync { result != nil })
            #expect(result == false)
            #expect(runner.started.isEmpty)
            #expect(harness.evalBool("hs.speech.isVoiceOverRunning") == false)
        }

        @Test("announce() sends announcements one at a time, in order, resolving with whether VoiceOver accepted each")
        func testAnnounceOrder() async {
            let runner = FakeScriptRunner()
            // The first reply is the slowest, so a second announcement that didn't wait would overtake it
            runner.delays = [.milliseconds(200), .zero, .zero]
            runner.results = [true, false, true]
            let (harness, _) = makeHarness(voiceOver: true, runner: runner)
            var settled: [String] = []
            harness.registerCallback("onResult") { (value: String) in settled.append(value) }
            harness.eval("""
                hs.speech.announce('one').then(ok => onResult('one:' + ok))
                hs.speech.announce('two').then(ok => onResult('two:' + ok))
                hs.speech.announce('three').then(ok => onResult('three:' + ok))
                """)
            #expect(runner.started.isEmpty, "Scripts run asynchronously, after announce() returns")
            #expect(await harness.waitForAsync { settled.count == 3 })
            #expect(settled == ["one:true", "two:false", "three:true"])
            #expect(runner.started == ["one", "two", "three"].map(HSSpeechModule.announcementScript(for:)))
            #expect(!harness.hasException)
        }

        @Test("A queued announcement isn't sent if VoiceOver is turned off while it waits")
        func testVoiceOverTurnedOffWhileQueued() async {
            let runner = FakeScriptRunner()
            runner.delays = [.milliseconds(200)]
            let (harness, module) = makeHarness(voiceOver: true, runner: runner)
            var settled: [String] = []
            harness.registerCallback("onResult") { (value: String) in settled.append(value) }
            harness.eval("""
                hs.speech.announce('one').then(ok => onResult('one:' + ok))
                hs.speech.announce('two').then(ok => onResult('two:' + ok))
                """)
            #expect(await harness.waitForAsync { runner.started.count == 1 })
            module.voiceOverStatus = { false }
            #expect(await harness.waitForAsync { settled.count == 2 })
            #expect(settled == ["one:true", "two:false"])
            #expect(runner.started.count == 1, "Telling VoiceOver anything would launch it")
        }

        @Test("shutdown() drops announcements that haven't been sent yet")
        func testShutdownDropsQueuedAnnouncements() async {
            let runner = FakeScriptRunner()
            runner.delays = [.milliseconds(100)]
            let (harness, module) = makeHarness(voiceOver: true, runner: runner)
            var settled = 0
            harness.registerCallback("onResult") { (_: Bool) in settled += 1 }
            harness.eval("hs.speech.announce('one').then(onResult); hs.speech.announce('two').then(onResult)")
            #expect(await harness.waitForAsync { runner.started.count == 1 })
            module.shutdown()
            try? await Task.sleep(for: .milliseconds(300))
            #expect(runner.started.count == 1)
            #expect(settled == 0)
        }

        @Test("The announcement script quotes the text as an AppleScript string")
        func testAnnouncementScriptEscaping() {
            let script = HSSpeechModule.announcementScript(for: #"Say "hi" \ bye"#)
            #expect(script.contains(#"tell application "VoiceOver" to output "Say \"hi\" \\ bye""#))
        }
    }

    // MARK: - Suite 3: Speaking

    @Suite("hs.speech speaking tests", .serialized)
    struct HSSpeechSpeakingTests {
        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSSpeechModule.self, as: "speech")
            return harness
        }

        @Test("speak() accepts the prefersAssistiveTechnologySettings option, from a speaker or the options")
        func testSpeakPrefersAssistiveTechnologySettings() async {
            let harness = makeHarness()
            var order: [String] = []
            harness.registerCallback("onDone") { (what: String) in order.append(what) }
            harness.eval("""
                var s = hs.speech.create()
                s.volume = 0
                s.prefersAssistiveTechnologySettings = true
                s.speak('one').then(ok => onDone('one:' + ok), e => onDone('one:' + e))
                s.speak('two', { prefersAssistiveTechnologySettings: false }).then(ok => onDone('two:' + ok), e => onDone('two:' + e))
                """)
            #expect(await harness.waitForAsync(timeout: 10) { order.count == 2 })
            #expect(order == ["one:true", "two:true"])
            #expect(!harness.hasException)
        }

        @Test("speak() resolves true once the text has been spoken, in queue order")
        func testSpeakResolves() async {
            let harness = makeHarness()
            var order: [String] = []
            harness.registerCallback("onDone") { (what: String) in order.append(what) }
            harness.eval("""
                var s = hs.speech.create()
                s.volume = 0
                s.speak('one').then(ok => onDone('one:' + ok))
                s.speak('two', { rate: 0.7 }).then(ok => onDone('two:' + ok))
                var speakingWhileQueued = s.isSpeaking
                """)
            #expect(harness.evalBool("speakingWhileQueued") == true)
            #expect(await harness.waitForAsync(timeout: 10) { order.count == 2 })
            #expect(order == ["one:true", "two:true"])
            #expect(harness.evalBool("s.isSpeaking") == false)
            #expect(!harness.hasException)
        }

        @Test("stop() resolves every queued utterance false, and speech queued afterwards is spoken")
        func testStop() async {
            let harness = makeHarness()
            var results: [String] = []
            harness.registerCallback("onDone") { (what: String) in results.append(what) }
            harness.eval("""
                var s = hs.speech.create()
                s.volume = 0
                s.speak('This is a long sentence that will not be finished').then(ok => onDone('a:' + ok))
                s.speak('Neither will this one').then(ok => onDone('b:' + ok))
                s.stop()
                var speakingAfterStop = s.isSpeaking
                s.speak('ok').then(ok => onDone('c:' + ok))
                """)
            #expect(harness.evalBool("speakingAfterStop") == false)
            #expect(await harness.waitForAsync(timeout: 10) { results.count == 3 })
            #expect(results == ["a:false", "b:false", "c:true"])
            #expect(!harness.hasException)
        }

        @Test("pause() and resume() control speech")
        func testPauseResume() async {
            let harness = makeHarness()
            var finished = false
            harness.registerCallback("onDone") { finished = true }
            harness.eval("""
                var s = hs.speech.create()
                s.volume = 0
                s.speak('one two three four five six seven eight nine ten').then(() => __test_callback('onDone'))
                """)
            await harness.waitForAsync(timeout: 3) { harness.evalBool("s.pause().isPaused") == true }
            #expect(harness.evalBool("s.isPaused") == true)
            #expect(harness.evalBool("s.isSpeaking") == true)
            #expect(!(await harness.waitForAsync(timeout: 0.5) { finished }), "Paused speech must not finish")
            harness.eval("s.resume()")
            #expect(await harness.waitForAsync(timeout: 15) { finished })
            #expect(harness.evalBool("s.isPaused") == false)
        }

        @Test("The module-level speak() queues on one shared speaker, which stop() interrupts")
        func testModuleSpeakAndStop() async {
            let harness = makeHarness()
            var results: [String] = []
            harness.registerCallback("onDone") { (what: String) in results.append(what) }
            harness.eval("""
                hs.speech.speak('This is a long sentence that will not be finished', { volume: 0 }).then(ok => onDone('a:' + ok))
                hs.speech.speak('ok', { volume: 0 }).then(ok => onDone('b:' + ok))
                var speaking = hs.speech.isSpeaking
                hs.speech.stop()
                """)
            #expect(harness.evalBool("speaking") == true)
            #expect(await harness.waitForAsync(timeout: 2) { results.count == 2 })
            #expect(results == ["a:false", "b:false"])
            #expect(harness.evalBool("hs.speech.isSpeaking") == false)
            #expect(!harness.hasException)
        }
    }

    // MARK: - Suite 4: Memory leaks

    @Suite("hs.speech memory leak tests")
    struct HSSpeechLeakTests {
        @Test("A speaking HSSpeaker is released after module shutdown")
        func testSpeakerDoesNotLeakAfterShutdown() {
            let tracker = WeakLeakTracker()
            autoreleasepool {
                let harness = JSTestHarness()
                harness.loadModule(HSSpeechModule.self, as: "speech")
                harness.eval("""
                    var s = hs.speech.create()
                    s.volume = 0
                    s.speak('This sentence is still being spoken at shutdown').then(() => {})
                    hs.speech.speak('So is this one', { volume: 0 })
                    """)
                if let swift = harness.evalValue("s")?.toObjectOf(HSSpeaker.self) as? HSSpeaker {
                    tracker.track(swift)
                }
                harness.eval("s = null")
                harness.shutdownForLeakTest()
            }
            tracker.assertNoLeaks()
        }
    }
}

// MARK: - Garbage collection (issue #267)

extension HSSpeechTests {
    @Test("A speaking speaker the caller didn't keep still finishes after garbage collection, and is then collected")
    func testSpeakingSpeakerLifetime() async {
        let harness = JSTestHarness()
        harness.loadModule(HSSpeechModule.self, as: "speech")

        var finished = false
        harness.registerCallback("onDone") { finished = true }

        weak var speaker: HSSpeaker?
        autoreleasepool {
            harness.eval("var s = hs.speech.create(); s.volume = 0; s.speak('hello there').then(ok => { if (ok) __test_callback('onDone') }); void 0")
            speaker = harness.evalValue("s")?.toObjectOf(HSSpeaker.self) as? HSSpeaker
            harness.eval("s = null; void 0")
        }
        harness.collectGarbage()
        #expect(speaker != nil, "A speaking speaker must not be collected")

        #expect(await harness.waitForAsync(timeout: 10) { finished }, "An unreferenced speaker must finish speaking")
        harness.collectGarbage()
        #expect(speaker == nil, "A speaker that has finished must not be kept alive")
    }

    @Test("A speaker the caller didn't keep, given more to say when it finishes, survives garbage collection")
    func testSpeakerRestartedFromCompletionStaysAlive() async {
        let harness = JSTestHarness()
        harness.loadModule(HSSpeechModule.self, as: "speech")

        var finishes = 0
        harness.registerCallback("onDone") { finishes += 1 }

        weak var speaker: HSSpeaker?
        autoreleasepool {
            harness.eval("""
                (function() {
                    var s = hs.speech.create()
                    s.volume = 0
                    s.speak('first').then(() => {
                        __test_callback('onDone')
                        s.speak('second').then(() => __test_callback('onDone'))
                    })
                    globalThis.__s = s
                })(); void 0
                """)
            speaker = harness.evalValue("__s")?.toObjectOf(HSSpeaker.self) as? HSSpeaker
            harness.eval("__s = null; void 0")
        }

        #expect(await harness.waitForAsync(timeout: 10) { finishes == 1 }, "The first utterance must finish")
        harness.collectGarbage()
        #expect(speaker != nil, "A speaker given more to say must not be collected")

        #expect(await harness.waitForAsync(timeout: 10) { finishes == 2 }, "The second utterance must also finish")
        harness.collectGarbage()
        #expect(speaker == nil, "A speaker that has finished must not be kept alive")
    }

    @Test("An idle speaker the caller didn't keep is collected")
    func testIdleSpeakerIsCollected() {
        let harness = JSTestHarness()
        harness.loadModule(HSSpeechModule.self, as: "speech")

        weak var speaker: HSSpeaker?
        autoreleasepool {
            harness.eval("var s = hs.speech.create(); s.rate = 0.6; void 0")
            speaker = harness.evalValue("s")?.toObjectOf(HSSpeaker.self) as? HSSpeaker
            harness.eval("s = null; void 0")
        }
        harness.collectGarbage()
        #expect(speaker == nil)
    }
}
