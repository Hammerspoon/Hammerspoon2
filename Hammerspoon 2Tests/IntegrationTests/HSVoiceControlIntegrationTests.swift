//
//  HSVoiceControlIntegrationTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
import AppKit
@testable import Hammerspoon_2

/// Stands in for NSSpeechRecognizer, so listeners can start without turning on the microphone
/// (or needing macOS's speech recognition service, which isn't available in a VM). Recognition
/// is simulated by calling the delegate, as macOS does.
final class FakeSpeechRecognizer: HSSpeechRecognizing {
    var commands: [String]?
    var listensInForegroundOnly = true
    var blocksOtherRecognizers = false
    weak var delegate: (any NSSpeechRecognizerDelegate)?
    private(set) var startCount = 0
    private(set) var isStarted = false

    func startListening() {
        startCount += 1
        isStarted = true
    }

    func stopListening() {
        isStarted = false
    }

    func recognize(_ command: String) {
        (delegate as? HSVoiceListener)?.didRecognize(command)
    }
}

/// Whether macOS's speech recognizer can be created here. It can't in a VM.
private nonisolated func canCreateSpeechRecognizer() -> Bool {
    NSSpeechRecognizer() != nil
}

@Suite("hs.voicecontrol tests", .serialized)
struct HSVoiceControlTests {

    /// A harness whose hs.voicecontrol makes FakeSpeechRecognizers, which are appended to
    /// `recognizers` as they're made
    private final class Fixture {
        let harness = JSTestHarness()
        var recognizers: [FakeSpeechRecognizer] = []

        init() {
            let module = HSVoiceControlModule(engineID: UUID())
            module.makeRecognizer = { [weak self] in
                let recognizer = FakeSpeechRecognizer()
                self?.recognizers.append(recognizer)
                return recognizer
            }
            harness.loadModule(module, as: "voicecontrol")
        }

        func listener(_ expression: String) -> HSVoiceListener? {
            harness.evalValue(expression)?.toObjectOf(HSVoiceListener.self) as? HSVoiceListener
        }
    }

    // MARK: - Suite 1: API structure

    @Suite("hs.voicecontrol API structure tests")
    struct HSVoiceControlStructureTests {
        @Test("A new listener has the default settings")
        func testListenerDefaults() {
            let harness = Fixture().harness
            #expect(harness.evalTypeOf("hs.voicecontrol.create") == "function")
            harness.eval("var l = hs.voicecontrol.create()")
            #expect(harness.evalString("l.typeName") == "HSVoiceListener")
            #expect(harness.evalTypeOf("l.identifier") == "string")
            harness.expectTrue("Array.isArray(l.commands) && l.commands.length === 0")
            #expect(harness.evalBool("l.foregroundOnly") == false)
            #expect(harness.evalBool("l.blocksOtherRecognizers") == false)
            #expect(harness.evalBool("l.isListening") == false)
            for name in ["setCallback", "start", "stop"] {
                #expect(harness.evalTypeOf("l.\(name)") == "function", "l.\(name)")
            }
            #expect(harness.evalString("String(l)") == "<HSVoiceListener: 0 commands, stopped>")
            #expect(!harness.hasException)
        }

        @Test("Two listeners have different identifiers")
        func testUniqueIdentifiers() {
            Fixture().harness.expectTrue(
                "hs.voicecontrol.create().identifier !== hs.voicecontrol.create().identifier")
        }

        @Test("create() makes a real speech recognizer without starting it",
              .enabled(if: canCreateSpeechRecognizer(), "macOS's speech recognizer isn't available"))
        func testRealRecognizer() {
            let harness = JSTestHarness()
            harness.loadModule(HSVoiceControlModule.self, as: "voicecontrol")
            harness.eval("var l = hs.voicecontrol.create(['hello computer'])")
            #expect(harness.evalString("l.typeName") == "HSVoiceListener")
            #expect(harness.evalString("l.commands.join()") == "hello computer")
            #expect(harness.evalBool("l.isListening") == false)
            #expect(!harness.hasException)
        }

        @Test("create() returns null if the recognizer can't be created")
        func testCreateFailure() {
            let harness = JSTestHarness()
            let module = HSVoiceControlModule(engineID: UUID())
            module.makeRecognizer = { nil }
            harness.loadModule(module, as: "voicecontrol")
            harness.expectTrue("hs.voicecontrol.create(['a']) === null")
            #expect(!harness.hasException)
        }
    }

    // MARK: - Suite 2: Settings

    @Suite("hs.voicecontrol settings tests")
    struct HSVoiceControlSettingsTests {
        @Test("create() sets the listener's commands")
        func testCreateWithCommands() {
            let fixture = Fixture()
            fixture.harness.eval("var l = hs.voicecontrol.create(['open terminal', 'lock screen'])")
            #expect(fixture.harness.evalString("JSON.stringify(l.commands)") == #"["open terminal","lock screen"]"#)
            #expect(fixture.recognizers.first?.commands == ["open terminal", "lock screen"])
            #expect(fixture.harness.evalString("String(l)") == "<HSVoiceListener: 2 commands, stopped>")
        }

        @Test("commands keeps strings and numbers, and skips anything else")
        func testCommandFiltering() {
            let fixture = Fixture()
            fixture.harness.eval("var l = hs.voicecontrol.create(); l.commands = ['one', 2, '', true, null, {}, 'three']")
            #expect(fixture.harness.evalString("JSON.stringify(l.commands)") == #"["one","2","three"]"#)
            #expect(!fixture.harness.hasException)
        }

        @Test("commands can be replaced")
        func testReplaceCommands() {
            let fixture = Fixture()
            fixture.harness.eval("var l = hs.voicecontrol.create(['a']); l.commands = ['b', 'c']")
            #expect(fixture.recognizers.first?.commands == ["b", "c"])
            fixture.harness.eval("l.commands = []")
            #expect(fixture.harness.evalInt("l.commands.length") == 0)
        }

        @Test("foregroundOnly and blocksOtherRecognizers set the recognizer's settings")
        func testFlags() throws {
            let fixture = Fixture()
            fixture.harness.eval("var l = hs.voicecontrol.create(); l.foregroundOnly = true; l.blocksOtherRecognizers = true")
            let recognizer = try #require(fixture.recognizers.first)
            #expect(recognizer.listensInForegroundOnly)
            #expect(recognizer.blocksOtherRecognizers)
            #expect(fixture.harness.evalBool("l.foregroundOnly") == true)
            #expect(fixture.harness.evalBool("l.blocksOtherRecognizers") == true)
        }
    }

    // MARK: - Suite 3: Listening

    @Suite("hs.voicecontrol listening tests")
    struct HSVoiceControlListeningTests {
        @Test("start() and stop() start and stop the recognizer, and return the listener")
        func testStartStop() throws {
            let fixture = Fixture()
            let harness = fixture.harness
            harness.eval("var l = hs.voicecontrol.create(['a'])")
            harness.expectTrue("l.start() === l")
            let recognizer = try #require(fixture.recognizers.first)
            #expect(recognizer.isStarted)
            #expect(harness.evalBool("l.isListening") == true)
            #expect(harness.evalString("String(l)") == "<HSVoiceListener: 1 command, listening>")

            // Starting again doesn't restart the recognizer
            harness.eval("l.start()")
            #expect(recognizer.startCount == 1)

            harness.expectTrue("l.stop() === l")
            #expect(!recognizer.isStarted)
            #expect(harness.evalBool("l.isListening") == false)
            #expect(!harness.hasException)
        }

        @Test("The callback receives the recognised command and the listener")
        func testCallback() throws {
            let fixture = Fixture()
            let harness = fixture.harness
            var received: [String] = []
            harness.registerCallback("onCommand") { (result: String) in received.append(result) }
            harness.eval("""
                var l = hs.voicecontrol.create(['open terminal']);
                l.setCallback((command, listener) => onCommand(command + ':' + (listener === l))).start();
            """)
            let recognizer = try #require(fixture.recognizers.first)
            recognizer.recognize("open terminal")
            #expect(received == ["open terminal:true"])
            #expect(!harness.hasException)
        }

        @Test("setCallback() replaces the previous callback")
        func testReplaceCallback() throws {
            let fixture = Fixture()
            let harness = fixture.harness
            var received: [String] = []
            harness.registerCallback("first") { (command: String) in received.append("first:" + command) }
            harness.registerCallback("second") { (command: String) in received.append("second:" + command) }
            harness.eval("""
                var l = hs.voicecontrol.create(['a']).setCallback(c => first(c)).start();
                l.setCallback(c => second(c));
            """)
            try #require(fixture.recognizers.first).recognize("a")
            #expect(received == ["second:a"])
        }

        @Test("A listener with no callback ignores recognised commands")
        func testNoCallback() throws {
            let fixture = Fixture()
            fixture.harness.eval("var l = hs.voicecontrol.create(['a']).start()")
            try #require(fixture.recognizers.first).recognize("a")
            #expect(!fixture.harness.hasException)
        }

        @Test("Module shutdown stops listening listeners")
        func testShutdownStops() throws {
            let fixture = Fixture()
            fixture.harness.eval("var l = hs.voicecontrol.create(['a']).start()")
            let recognizer = try #require(fixture.recognizers.first)
            #expect(recognizer.isStarted)
            fixture.harness.shutdownForLeakTest()
            #expect(!recognizer.isStarted)
            #expect(recognizer.delegate == nil)
        }
    }

    // MARK: - Suite 4: Object lifetime

    @Suite("hs.voicecontrol object lifetime tests")
    struct HSVoiceControlLifetimeTests {
        @Test("A listening listener the caller didn't keep still calls back after garbage collection")
        func testUnreferencedListenerSurvivesGC() throws {
            let fixture = Fixture()
            let harness = fixture.harness
            var received: [String] = []
            harness.registerCallback("onCommand") { (command: String) in received.append(command) }

            // `void` + autoreleasepool, so eval's result doesn't keep the listener's wrapper alive
            autoreleasepool {
                _ = harness.eval("void hs.voicecontrol.create(['a']).setCallback(c => onCommand(c)).start()")
            }
            harness.collectGarbage()

            try #require(fixture.recognizers.first).recognize("a")
            #expect(received == ["a"])
        }

        @Test("A stopped listener the caller didn't keep is garbage collected")
        func testStoppedListenerIsCollected() {
            let fixture = Fixture()
            weak var listener: HSVoiceListener?
            autoreleasepool {
                fixture.harness.eval("var l = hs.voicecontrol.create(['a']).setCallback(c => {}).start()")
                listener = fixture.listener("l")
                fixture.harness.eval("l.stop(); l = null")
            }
            #expect(listener != nil)
            fixture.harness.collectGarbage()
            #expect(listener == nil)
        }

        @Test("A listening HSVoiceListener is released after shutdown")
        func testListenerDoesNotLeakAfterReload() {
            let tracker = WeakLeakTracker()
            autoreleasepool {
                let fixture = Fixture()
                fixture.harness.eval("var l = hs.voicecontrol.create(['a']).setCallback(c => {}).start()")
                if let listener = fixture.listener("l") {
                    tracker.track(listener)
                }
                fixture.harness.eval("l = null")
                fixture.harness.shutdownForLeakTest()
            }
            tracker.assertNoLeaks()
        }
    }
}
