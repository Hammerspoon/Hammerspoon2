//
//  JSCollectionArgumentsTests.swift
//  Hammerspoon 2Tests
//
//  Tests of the JSArray/JSDictionary argument conversions (Engine/JSCollectionArguments.swift).
//  JSExport members used to take typed Swift collections, whose bridging force-casts every
//  element and aborts the app when one is the wrong type: a config calling
//  hs.task.create(path, callback, args) crashed Hammerspoon at every launch. These check that
//  such mistakes are now errors a script can catch, and that correct arguments still work.
//

import Testing
import JavaScriptCore
@testable import Hammerspoon_2

@Suite("JSArray/JSDictionary argument tests")
struct JSCollectionArgumentsTests {

    // MARK: - Conversions

    @Suite("JSValue collection conversions")
    struct ConversionTests {
        private let context = JSContext(virtualMachine: JSVirtualMachine())!

        private func value(_ script: String) -> JSValue {
            context.evaluateScript("(\(script))")
        }

        /// The message of the JSArgumentError `body` throws, or nil if it doesn't throw one
        private func errorMessage(_ body: () throws -> Any?) -> String? {
            do {
                _ = try body()
                return nil
            } catch {
                return (error as? JSArgumentError)?.message
            }
        }

        @Test("An array of the right elements converts")
        func testArrayConverts() throws {
            #expect(try value("['a', 'b']").toArray(of: String.self, named: "names") == ["a", "b"])
            #expect(try value("[1, 2]").toArray(of: Int.self, named: "codes") == [1, 2])
            #expect(try value("[1.5, 2]").toArray(of: Double.self, named: "values") == [1.5, 2])
            #expect(try value("[]").toArray(of: String.self, named: "names").isEmpty)
            let objects = try value("[{a: 1}, {}]").toArray(of: [String: Any].self, named: "items")
            #expect(objects.count == 2)
            #expect(objects.first?["a"] as? Int == 1)
        }

        @Test("A value that isn't an array is rejected, naming what it is")
        func testNonArrayRejected() {
            let expected = "names must be an array of strings, not "
            #expect(errorMessage { try value("(a, b, c) => {}").toArray(of: String.self, named: "names") } == expected + "a function")
            #expect(errorMessage { try value("{length: 1, 0: 'a'}").toArray(of: String.self, named: "names") } == expected + "an object")
            #expect(errorMessage { try value("'abc'").toArray(of: String.self, named: "names") } == expected + "a string")
            #expect(errorMessage { try value("null").toArray(of: String.self, named: "names") } == expected + "null")
            #expect(errorMessage { try value("undefined").toArray(of: String.self, named: "names") } == expected + "undefined")
        }

        @Test("An element of the wrong type is rejected, naming its index")
        func testWrongElementRejected() {
            #expect(errorMessage { try value("['cmd', 1]").toArray(of: String.self, named: "mods") }
                    == "mods must be an array of strings, but item 1 is a number")
            #expect(errorMessage { try value("[1, '2']").toArray(of: Int.self, named: "types") }
                    == "types must be an array of integers, but item 1 is a string")
            #expect(errorMessage { try value("[1.5]").toArray(of: Int.self, named: "types") }
                    == "types must be an array of integers, but item 0 is a number")
            #expect(errorMessage { try value("['a', , 'b']").toArray(of: String.self, named: "mods") }
                    == "mods must be an array of strings, but item 1 is undefined")
            #expect(errorMessage { try value("[{}, []]").toArray(of: [String: Any].self, named: "items") }
                    == "items must be an array of objects, but item 1 is an array")
        }

        @Test("Nested collections convert, checking every element at every depth")
        func testNestedConverts() throws {
            #expect(try value("[['a', 'b'], [], ['c']]").toArray(of: [String].self, named: "rows") == [["a", "b"], [], ["c"]])
            #expect(try value("[[[1]], [[2, 3]]]").toArray(of: [[Int]].self, named: "cube") == [[[1]], [[2, 3]]])
            #expect(try value("{a: ['x'], b: []}").toDictionary(of: [String].self, named: "groups") == ["a": ["x"], "b": []])
            #expect(try value("[{A: 'a'}, {}]").toArray(of: [String: String].self, named: "envs") == [["A": "a"], [:]])
            #expect(try value("{outer: {inner: 1.5}}").toDictionary(of: [String: Double].self, named: "table") == ["outer": ["inner": 1.5]])
            #expect(try value("{a: [{x: 1}]}").toDictionary(of: [[String: Int]].self, named: "points") == ["a": [["x": 1]]])
        }

        @Test("Collections of Any check only the outer kind, and leave their contents as converted")
        func testUntypedNestedConverts() throws {
            let objects = try value("{a: {b: [1, 'two', null]}, c: {}}").toDictionary(of: [String: Any].self, named: "objects")
            #expect(objects.keys.sorted() == ["a", "c"])
            let inner = try #require(objects["a"]?["b"] as? [Any])
            #expect(inner.count == 3)
            #expect(inner[1] as? String == "two")
            #expect(try value("[[1, 'a'], []]").toArray(of: [Any].self, named: "lists").count == 2)
            #expect(errorMessage { try value("{a: 'x'}").toDictionary(of: [String: Any].self, named: "objects") }
                    == "objects must be an object whose values are objects, but its \"a\" value is a string")
        }

        @Test("A nested collection with the wrong contents is rejected, naming the outer item")
        func testNestedWrongContentsRejected() {
            #expect(errorMessage { try value("[['a'], ['b', 2]]").toArray(of: [String].self, named: "rows") }
                    == "rows must be an array of arrays of strings, but item 1 isn't an array of strings")
            #expect(errorMessage { try value("[['a'], 'b']").toArray(of: [String].self, named: "rows") }
                    == "rows must be an array of arrays of strings, but item 1 is a string")
            #expect(errorMessage { try value("{a: ['x'], b: [1]}").toDictionary(of: [String].self, named: "groups") }
                    == "groups must be an object whose values are arrays of strings, but its \"b\" value isn't an array of strings")
            #expect(errorMessage { try value("[{A: 1}]").toArray(of: [String: String].self, named: "envs") }
                    == "envs must be an array of objects whose values are strings, but item 0 isn't an object whose values are strings")
            #expect(errorMessage { try value("[[]]").toArray(of: [String: String].self, named: "envs") }
                    == "envs must be an array of objects whose values are strings, but item 0 is an array")
            #expect(errorMessage { try value("{t: {x: 'a'}}").toOptionalDictionary(of: [String: Double].self, named: "table") }
                    == "table must be an object whose values are objects whose values are numbers, but its \"t\" value isn't an object whose values are numbers")
        }

        @Test("An optional array accepts null and undefined as nil")
        func testOptionalArray() throws {
            #expect(try value("null").toOptionalArray(of: String.self, named: "ids") == nil)
            #expect(try value("undefined").toOptionalArray(of: String.self, named: "ids") == nil)
            #expect(try value("['x']").toOptionalArray(of: String.self, named: "ids") == ["x"])
            #expect(errorMessage { try value("'x'").toOptionalArray(of: String.self, named: "ids") }
                    == "ids must be an array of strings, not a string")
        }

        @Test("An object of the right values converts to a dictionary")
        func testDictionaryConverts() throws {
            #expect(try value("{A: 'a', B: 'b'}").toDictionary(of: String.self, named: "env") == ["A": "a", "B": "b"])
            #expect(try value("{x: 1.5, y: 2}").toDictionary(of: Double.self, named: "point") == ["x": 1.5, "y": 2])
            #expect(try value("{}").toDictionary(of: String.self, named: "env").isEmpty)
            #expect(try value("null").toOptionalDictionary(of: String.self, named: "env") == nil)
        }

        @Test("A value that isn't a plain object, or has a value of the wrong type, is rejected")
        func testDictionaryRejected() {
            #expect(errorMessage { try value("{A: 1}").toDictionary(of: String.self, named: "env") }
                    == "env must be an object whose values are strings, but its \"A\" value is a number")
            #expect(errorMessage { try value("['a']").toDictionary(of: String.self, named: "env") }
                    == "env must be an object whose values are strings, not an array")
            #expect(errorMessage { try value("() => {}").toDictionary(of: String.self, named: "env") }
                    == "env must be an object whose values are strings, not a function")
            #expect(errorMessage { try value("'A=1'").toOptionalDictionary(of: String.self, named: "env") }
                    == "env must be an object whose values are strings, not a string")
        }
    }

    // MARK: - Through the bridge

    @Suite("Collection arguments from scripts")
    struct BridgeTests {
        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSTaskModule.self, as: "task")
            harness.loadModule(HSHotkeyModule.self, as: "hotkey")
            harness.loadModule(HSEventTapModule.self, as: "eventtap")
            return harness
        }

        @Test("hs.task.create() with the callback where its arguments go throws a catchable error")
        func testTaskCreateWithArgumentsSwapped() {
            // The call that crashed a migrated v1 config at launch
            let harness = makeHarness()
            harness.eval("""
                var message = null;
                try {
                    hs.task.create("/usr/bin/pgrep", (code, reason, error) => {}, ["-x", "ScreensharingAgent"]);
                } catch (e) {
                    message = e.message;
                }
            """)
            #expect(!harness.hasException)
            #expect(harness.evalString("message") == "hs.task.create(): arguments must be an array of strings, not a function")
        }

        @Test("An uncaught conversion error reaches the script's exception handler")
        func testUncaughtErrorIsReported() {
            let harness = makeHarness()
            harness.eval("hs.task.create('/bin/echo', ['hi'], null, {COUNT: 1})")
            #expect(harness.exceptionMessage == "Error: hs.task.create(): environment must be an object whose values are strings, but its \"COUNT\" value is a number")
        }

        @Test("Correct collection arguments still work")
        func testValidArguments() {
            let harness = makeHarness()
            harness.eval("""
                var task = hs.task.create('/bin/echo', ['hi'], null, {FOO: 'bar'});
                var plain = hs.task.create('/bin/echo', []);
                var withNull = hs.task.create('/bin/echo', [], null, null);
                var event = hs.eventtap.makeKeyEvent('a', true, ['cmd', 'shift']);
                var noMods = hs.eventtap.makeKeyEvent('a', true);
            """)
            #expect(!harness.hasException)
            #expect(harness.evalString("task.environment.FOO") == "bar")
            #expect(harness.evalBool("plain !== null && withNull !== null") == true)
            #expect(harness.evalBool("event.flags.includes('cmd') && event.flags.includes('shift')") == true)
            #expect(harness.evalBool("Array.isArray(noMods.flags)") == true)
        }

        @Test("Setting a collection property to the wrong type throws and keeps the old value")
        func testPropertySetter() {
            let harness = makeHarness()
            harness.eval("""
                var event = hs.eventtap.makeKeyEvent('a', true, ['cmd']);
                var flagsError = null, locationError = null;
                try { event.flags = ['alt', 2]; } catch (e) { flagsError = e.message; }
                try { event.location = {x: 'left'}; } catch (e) { locationError = e.message; }
            """)
            #expect(!harness.hasException)
            #expect(harness.evalString("flagsError") == "HSEventTapEvent: flags must be an array of strings, but item 1 is a number")
            #expect(harness.evalString("locationError") == "HSEventTapEvent: location must be an object whose values are numbers, but its \"x\" value is a string")
            #expect(harness.evalString("JSON.stringify(event.flags)") == "[\"cmd\"]")

            harness.eval("event.flags = ['alt']; event.location = {x: 10, y: 20}")
            #expect(!harness.hasException)
            #expect(harness.evalString("JSON.stringify(event.flags)") == "[\"alt\"]")
            #expect(harness.evalDouble("event.location.x") == 10)
            #expect(harness.evalDouble("event.location.y") == 20)
        }
    }

    // MARK: - Every converted member

    @Suite("Wrong collection arguments throw rather than crash")
    struct EveryMemberTests {
        /// One call per member that used to take a typed collection, each passing something that
        /// would have aborted the app. Every conversion happens before the member does anything,
        /// so none of these touch the system.
        nonisolated static let badCalls = [
            "hs.task.create('/bin/echo', () => {})",
            "hs.task.create('/bin/echo', [], null, {A: 1})",
            "hs.task.create('/bin/echo', []).environment = {A: 1}",
            "hs.hotkey.bind(['cmd', 1], 'a', () => {}, null)",
            "hs.hotkey.create([null], 'a', () => {}, null)",
            "hs.hotkey.systemAssigned([1], 'a')",
            "hs.hotkey.assignable([1], 'a')",
            "hs.hotkey.deleteAll([1], 'a')",
            "hs.hotkey.disableAll([1], 'a')",
            "hs.eventtap.addWatcher(['keyDown'], () => {}, true)",
            "hs.eventtap.makeKeyEvent('a', true, [1])",
            "hs.eventtap.makeKeyEventWithCode(0, true, 'cmd')",
            "hs.eventtap.keyStroke(() => {}, 'a')",
            "hs.eventtap.bindHotkey([1], 'a', () => {}, null)",
            "hs.eventtap.makeKeyEvent('a', true).flags = [1]",
            "hs.eventtap.makeKeyEvent('a', true).location = {x: 'a'}",
            "hs.eventkit.events(new Date(), new Date(), [1])",
            "hs.eventkit.search('x', new Date(), new Date(), [1])",
            "hs.eventkit.eventsToday([1])",
            "hs.eventkit.eventsTomorrow([1])",
            "hs.eventkit.reminders([1])",
            "hs.eventkit.incompleteReminders([1])",
            "hs.eventkit.completedReminders(new Date(), new Date(), [1])",
            "hs.http.get('http://localhost', {A: 1})",
            "hs.http.post('http://localhost', '', {A: 1})",
            "hs.http.put('http://localhost', '', {A: 1})",
            "hs.http.doRequest('http://localhost', 'GET', '', {A: 1})",
            "hs.httpserver.create().setDirectoryIndex([1])",
            "hs.location.distance({latitude: 'a'}, {})",
            "hs.location.geocoder.lookupLocation({latitude: 'a'})",
            "hs.pasteboard.writeURLs([1])",
            "hs.spotlight.create().setScopes([1])",
            "hs.spotlight.create().setSortDescriptors(['name'])",
            "hs.spotlight.create().setGroupingAttributes([1])",
            "hs.spotlight.create().setValueListAttributes([1])",
            "hs.canvas.create({x: 0, y: 0, w: 10, h: 10}).behaviorList([1])",
            "hs.canvas.create({x: 0, y: 0, w: 10, h: 10}).appendElements(['rectangle'])",
            "hs.canvas.create({x: 0, y: 0, w: 10, h: 10}).replaceElements(['rectangle'])",
            "hs.ui.window({x: 0, y: 0, w: 10, h: 10}).behaviorList([1])",
            "hs.ui.dialog('x').buttons([1])",
            "hs.ui.textPrompt('x').buttons([1])",
            "hs.ui.filePicker().allowedFileTypes([1])",
            "hs.window.allWindowsIgnore = [1]",
            "hs.windowfilter.allowedWindowRoles = [1]",
            "HSVideo.fromURLs([1])",
        ]

        @Test("A wrong collection argument throws an error naming the argument", arguments: badCalls)
        func testBadCallThrows(_ call: String) {
            let harness = JSTestHarness()
            harness.loadModule(HSTaskModule.self, as: "task")
            harness.loadModule(HSHotkeyModule.self, as: "hotkey")
            harness.loadModule(HSEventTapModule.self, as: "eventtap")
            harness.loadModule(HSEventKitModule.self, as: "eventkit")
            harness.loadModule(HSHTTPModule.self, as: "http")
            harness.loadModule(HSHTTPServerModule.self, as: "httpserver")
            harness.loadModule(HSLocationModule.self, as: "location")
            harness.loadModule(HSPasteboardModule.self, as: "pasteboard")
            harness.loadModule(HSSpotlightModule.self, as: "spotlight")
            harness.loadModule(HSCanvasModule.self, as: "canvas")
            harness.loadModule(HSUIModule.self, as: "ui")
            harness.loadModule(HSWindowModule.self, as: "window")
            harness.loadModule(HSWindowFilterModule.self, as: "windowfilter")
            harness.eval("""
                var message = null;
                try { \(call); } catch (e) { message = e.message; }
            """)
            #expect(!harness.hasException)
            let message = harness.evalString("message")
            #expect(message?.contains(" must be ") == true, "\(message ?? "no error")")
        }
    }
}
