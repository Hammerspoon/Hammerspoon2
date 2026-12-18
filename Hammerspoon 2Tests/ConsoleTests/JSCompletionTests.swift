//
//  JSCompletionTests.swift
//  Hammerspoon 2Tests
//
//  Tab completion is shared by the Console and hs2 (JSCompletion.swift). These drive it with
//  fixture api.json data and a fake reflector, so they don't depend on the real api.json or a
//  JavaScript context.
//

import Foundation
import JavaScriptCore
import Testing
@testable import Hammerspoon_2

// MARK: - Fixtures

/// A cut-down api.json: hs.screen's module-level items, and HSScreen's instance-level ones.
private let fixtureAPIJSON = """
{
  "modules": [
    {
      "name": "hs.screen",
      "methods": [
        { "name": "primary", "params": [], "returns": { "type": "HSScreen?" } },
        { "name": "all", "params": [], "returns": { "type": "[HSScreen]" } },
        { "name": "find", "params": [{ "name": "hint" }], "returns": { "type": "HSScreen?" } }
      ],
      "properties": [],
      "types": [
        {
          "name": "HSScreenAPI",
          "methods": [
            { "name": "setMode", "params": [{ "name": "width" }, { "name": "height" }], "returns": { "type": "Bool" } },
            { "name": "setOrigin", "params": [{ "name": "origin" }] }
          ],
          "properties": [{ "name": "frame" }]
        }
      ]
    },
    {
      "name": "hs.spoons",
      "methods": [{ "name": "use", "params": [{ "name": "name" }] }],
      "properties": []
    },
    {
      "name": "hs.spoons.tools",
      "methods": [],
      "properties": []
    },
    {
      "name": "util",
      "methods": [{ "name": "inspect", "params": [{ "name": "value" }] }],
      "properties": []
    }
  ]
}
"""

private func fixtureAPIData() throws -> APICompletionData {
    try #require(APICompletionData(data: Data(fixtureAPIJSON.utf8)))
}

/// Evaluates completion's reflection JavaScript in a context of its own.
@MainActor private struct ContextReflector: JSCompletionReflecting {
    let context: JSContext

    func strings(evaluating javaScript: String) async -> [String]? {
        context.evaluateScript(javaScript)?.toArray() as? [String]
    }
}

/// Answers completion's reflection JavaScript from canned data, and records what it was asked.
@MainActor private final class FakeReflector: JSCompletionReflecting {
    var globals: [String] = []
    /// Property names by object expression
    var properties: [String: [String]] = [:]
    /// `typeName`s by object expression
    var typeNames: [String: String] = [:]
    /// The Spoons loaded onto `hs.spoons`
    var loadedSpoons: [String] = []
    private(set) var evaluated: [String] = []
    /// Called before each answer, e.g. to do something while a completion is being worked out
    var onEvaluate: (() async -> Void)?

    func strings(evaluating javaScript: String) async -> [String]? {
        evaluated.append(javaScript)
        await onEvaluate?()
        if javaScript.contains("Object.keys(globalThis)") { return globals }
        if javaScript == APICompletionData.loadedSpoonNamesJS { return loadedSpoons }
        // The expression is between "var obj = " and the following ";".
        guard let start = javaScript.range(of: "var obj = "),
              let end = javaScript[start.upperBound...].firstIndex(of: ";") else { return nil }
        let expression = String(javaScript[start.upperBound..<end])
        if javaScript.contains("obj.typeName") {
            return typeNames[expression].map { [$0] } ?? []
        }
        return properties[expression] ?? []
    }
}

@MainActor private func makeEngine(_ reflector: FakeReflector = FakeReflector(),
                                   apiData: APICompletionData? = nil) -> JSCompletionEngine {
    JSCompletionEngine(reflector: reflector, apiData: apiData)
}

private func names(_ result: JSCompletionResult?) -> [String] {
    result?.candidates.map(\.name) ?? []
}

// MARK: - Results

@Suite("Tab completion")
struct JSCompletionTests {

    @Suite("Completion results")
    struct ResultTests {
        private func result(stem: String, _ candidates: [(String, String)]) -> JSCompletionResult {
            JSCompletionResult(inputPrefix: "var x = ", prefix: "hs.screen.", stem: stem,
                               candidates: candidates.map { .init(name: $0.0, completion: $0.1) })
        }

        @Test("The longest common prefix is the stem when there are no candidates")
        func lcpEmptyCandidates() {
            #expect(result(stem: "foo", []).longestCommonPrefix == "foo")
        }

        @Test("The longest common prefix is a lone candidate's whole name")
        func lcpSingleCandidate() {
            #expect(result(stem: "pri", [("primary", "primary()")]).longestCommonPrefix == "primary")
        }

        @Test("The longest common prefix extends beyond the stem when the candidates agree")
        func lcpBeyondStem() {
            let r = result(stem: "pri", [("primary", "primary()"), ("primaryScreen", "primaryScreen()")])
            #expect(r.longestCommonPrefix == "primary")
        }

        @Test("The longest common prefix is empty when the candidates share nothing")
        func lcpNothingShared() {
            #expect(result(stem: "", [("frame", "frame"), ("zoom", "zoom()")]).longestCommonPrefix == "")
        }

        @Test("The longest common prefix is never shorter than the stem, when names differ in case")
        func lcpDifferingCase() {
            #expect(result(stem: "se", [("SetUp", "SetUp()"), ("setMode", "setMode()")]).longestCommonPrefix == "se")
        }

        @Test("Completed inputs keep the text before the expression")
        func completedInputs() {
            let r = result(stem: "s", [("setMode", "setMode(width, height)"), ("setOrigin", "setOrigin(origin)")])
            #expect(r.input(completingWith: 1) == "var x = hs.screen.setOrigin(origin)")
            #expect(r.inputCompletingCommonPrefix == "var x = hs.screen.set")
        }
    }

    // MARK: - Engine

    @Suite("Completion engine")
    @MainActor
    struct EngineTests {

        @Test(
            "Calls that aren't a single argument-less call are never completed (or evaluated)",
            arguments: [
                "hs.screen.primary().next().",  // nested call chain
                "hs.screen.primary(foo.",       // open call with argument
                "hs.screen.setMode(1920.",      // call with numeric argument
                "hs.screen.primary(x).",        // call with argument, then dot
                "hs.screen.all()[0].",          // indexing a call's result
                "items[next()].",               // call in an index
                "items[i = 1].",                // assignment in an index
                "items[i++].",                  // increment in an index
                "items[rows[0]].",              // nested index
                "[0].",                         // array literal
            ]
        )
        func unsafeInputs(input: String) async throws {
            let reflector = FakeReflector()
            let engine = makeEngine(reflector, apiData: try fixtureAPIData())
            #expect(await engine.complete(input: input) == nil)
            #expect(reflector.evaluated.isEmpty)
        }

        @Test("Globals complete from the context's globals, always including hs, without internals")
        func globals() async {
            let reflector = FakeReflector()
            reflector.globals = ["myTimer", "myWindow", "_jsCoreExtrasThing", "other"]
            let engine = makeEngine(reflector)

            #expect(names(await engine.complete(input: "my")) == ["myTimer", "myWindow"])
            #expect(names(await engine.complete(input: "h")) == ["hs"])
            #expect(await engine.complete(input: "_jsCore") == nil)
            // Matching is anchored at the start of the name
            #expect(await engine.complete(input: "xhs") == nil)
        }

        @Test("console completes as a global, but modules that have to be required don't")
        func consoleGlobal() async throws {
            let reflector = FakeReflector()
            reflector.globals = ["config"]
            let engine = makeEngine(reflector, apiData: try fixtureAPIData())
            #expect(names(await engine.complete(input: "con")) == ["config", "console"])
            #expect(await engine.complete(input: "ut") == nil)
        }

        @Test(
            "Indexed objects complete from the object at that index",
            arguments: ["items[0]", "items[\"a.b\"]", "items['key']", "items[i]", "grid.rows[1][row.index].cell"]
        )
        func indexedObjects(expression: String) async throws {
            let reflector = FakeReflector()
            reflector.properties[expression] = ["name", "value"]
            let engine = makeEngine(reflector, apiData: try fixtureAPIData())
            let result = try #require(await engine.complete(input: "x = \(expression).na"))
            #expect(result.inputPrefix == "x = ")
            #expect(result.prefix == expression + ".")
            #expect(names(result) == ["name"])
        }

        @Test("An index that's still being typed completes the expression inside it")
        func insideIndex() async throws {
            let reflector = FakeReflector()
            reflector.properties["rows[0]"] = ["index"]
            let result = try #require(await makeEngine(reflector).complete(input: "items[rows[0].in"))
            #expect(result.inputPrefix == "items[")
            #expect(names(result) == ["index"])
        }

        @Test("A global stem after other code keeps that code as the input prefix")
        func globalInputPrefix() async throws {
            let reflector = FakeReflector()
            reflector.globals = ["myTimer"]
            let result = try #require(await makeEngine(reflector).complete(input: "foo(myT"))
            #expect(result.inputPrefix == "foo(")
            #expect(result.stem == "myT")
        }

        @Test("Module items come from api.json, sorted, filtered case-insensitively, and formatted")
        func moduleItems() async throws {
            let engine = makeEngine(apiData: try fixtureAPIData())
            let all = try #require(await engine.complete(input: "hs.screen."))
            #expect(all.candidates.map(\.completion) == ["all()", "find(hint)", "primary()"])

            let filtered = try #require(await engine.complete(input: "var x = hs.screen.PRI"))
            #expect(filtered.inputPrefix == "var x = ")
            #expect(filtered.prefix == "hs.screen.")
            #expect(filtered.stem == "PRI")
            #expect(names(filtered) == ["primary"])

            // Stems match from the start of names only
            #expect(await engine.complete(input: "hs.screen.rimary") == nil)
        }

        @Test("After an argument-less call, members come from the method's return type in api.json")
        func afterCall() async throws {
            let reflector = FakeReflector()
            let engine = makeEngine(reflector, apiData: try fixtureAPIData())
            let result = try #require(await engine.complete(input: "s = hs.screen.primary().set"))
            #expect(result.inputPrefix == "s = ")
            #expect(result.prefix == "hs.screen.primary().")
            #expect(result.candidates.map(\.completion) == ["setMode(width, height)", "setOrigin(origin)"])
            // Calls are never evaluated to find out what they return
            #expect(reflector.evaluated.isEmpty)
        }

        @Test("An expression evaluating to a known type completes from that type's api.json items")
        func reflectedType() async throws {
            let reflector = FakeReflector()
            reflector.typeNames["myScreen"] = "HSScreen"
            let engine = makeEngine(reflector, apiData: try fixtureAPIData())
            let result = try #require(await engine.complete(input: "myScreen."))
            #expect(result.candidates.map(\.completion) == ["frame", "setMode(width, height)", "setOrigin(origin)"])
        }

        @Test("Other objects complete from their reflected properties, with modules getting a dot")
        func reflectedProperties() async throws {
            let reflector = FakeReflector()
            reflector.properties["hs"] = ["screen", "settings", "timer"]
            let engine = makeEngine(reflector, apiData: try fixtureAPIData())
            let result = try #require(await engine.complete(input: "hs.s"))
            #expect(result.candidates.map(\.completion) == ["screen.", "settings"])
        }

        @Test("hs.spoons lists its functions, sub-modules and loaded Spoons together")
        func loadedSpoons() async throws {
            let reflector = FakeReflector()
            reflector.loadedSpoons = ["Caffeine", "zoom"]
            let engine = makeEngine(reflector, apiData: try fixtureAPIData())
            let all = try #require(await engine.complete(input: "hs.spoons."))
            #expect(all.candidates.map(\.completion) == ["Caffeine.", "tools.", "use(name)", "zoom."])
            #expect(names(await engine.complete(input: "hs.spoons.caf")) == ["Caffeine"])
        }

        @Test("Names can contain a dollar sign", arguments: [
            ("x = $it", "x = $item"),
            ("my$obj.fra", "my$obj.frame"),
            ("a[$i].fra", "a[$i].frame"),
        ])
        func dollarSigns(input: String, completed: String) async throws {
            let reflector = FakeReflector()
            reflector.globals = ["$item", "item"]
            reflector.properties = ["my$obj": ["frame"], "obj": ["wrong"], "a[$i]": ["frame"]]
            let result = try #require(await JSCompletionEngine(reflector: reflector).complete(input: input))
            #expect(result.isUnique)
            #expect(result.input(completingWith: 0) == completed)
        }

        @Test("Reflection lists real JavaScript objects' names", arguments: [
            ("my", ["my$obj"]),
            ("my$obj.f", ["frame", "fn"]),
            // Indexes can't follow a dot.
            ("list.", ["length"]),
        ])
        func realReflection(input: String, names: [String]) async throws {
            let context = try #require(JSContext())
            context.evaluateScript("""
                globalThis.my$obj = { frame: 1, fn() {}, 'not-a-name': 2 };
                globalThis.list = Object.setPrototypeOf(['a', 'b'], null);
                """)
            let engine = JSCompletionEngine(reflector: ContextReflector(context: context))
            let result = try #require(await engine.complete(input: input))
            #expect(result.candidates.map(\.name) == names.sorted())
            // JavaScript's own globals aren't offered.
            let globals = try #require(await engine.complete(input: ""))
            #expect(globals.candidates.map(\.name) == ["console", "hs", "list", "my$obj"])
        }

        @Test("Without api.json, completion falls back to reflection")
        func withoutAPIData() async {
            let reflector = FakeReflector()
            reflector.properties["hs.screen"] = ["all", "primary"]
            #expect(names(await makeEngine(reflector).complete(input: "hs.screen.p")) == ["primary"])
        }
    }

    // MARK: - Session

    @Suite("Tab presses")
    @MainActor
    struct SessionTests {
        private func makeSession() throws -> JSCompletionSession {
            JSCompletionSession(engine: makeEngine(apiData: try fixtureAPIData()))
        }

        @Test("A unique completion selects its first parameter")
        func uniqueCompletion() async throws {
            let edit = try await makeSession().tab("hs.screen.fi")
            #expect(edit == .complete(text: "hs.screen.find(hint)", selection: 15..<19))
        }

        @Test("A unique completion without parameters selects nothing")
        func uniqueCompletionWithoutParameters() async throws {
            let edit = try await makeSession().tab("x = hs.screen.pr")
            #expect(edit == .complete(text: "x = hs.screen.primary()", selection: nil))
        }

        @Test("Several candidates fill the common prefix and open a menu, with the first highlighted")
        func menuOpens() async throws {
            let session = try makeSession()
            #expect(await session.tab("hs.screen.primary().s") == .showMenu(text: "hs.screen.primary().set"))
            let menu = try #require(session.menu)
            #expect(menu.candidates.map(\.completion) == ["setMode(width, height)", "setOrigin(origin)"])
            #expect(menu.highlighted == 0)
            #expect(menu.stem == "set")
            #expect(menu.stemOffset == 20)
        }

        @Test("Tab, Shift-Tab and the arrows move the highlight, wrapping round")
        func movingTheHighlight() async throws {
            let session = try makeSession()
            _ = await session.tab("hs.screen.")
            #expect(session.tabInMenu() == nil)
            #expect(session.menu?.highlighted == 1)
            session.moveHighlight(by: 2)
            #expect(session.menu?.highlighted == 0)
            #expect(session.tabInMenu(backwards: true) == nil)
            #expect(session.menu?.highlighted == 2)
        }

        @Test("Paging stops at the ends, and Home and End go straight to them")
        func pagingTheHighlight() async throws {
            let session = try makeSession()
            _ = await session.tab("hs.screen.")
            session.moveHighlight(by: 2, wrapping: false)
            #expect(session.menu?.highlighted == 2)
            session.moveHighlight(by: 9, wrapping: false)
            #expect(session.menu?.highlighted == 2)
            session.moveHighlight(by: -9, wrapping: false)
            #expect(session.menu?.highlighted == 0)
            session.highlightLast()
            #expect(session.menu?.highlighted == 2)
            session.highlightFirst()
            #expect(session.menu?.highlighted == 0)
        }

        @Test("Completing a module adds its dot, ready for its members to be offered")
        func moduleCompletion() async throws {
            let reflector = FakeReflector()
            reflector.properties["console"] = ["error", "log"]
            let session = JSCompletionSession(engine: makeEngine(reflector, apiData: try fixtureAPIData()))
            let edit = await session.tab("x = cons")
            #expect(edit == .complete(text: "x = console.", selection: nil))
            let input = try #require(edit.inputAwaitingMember)

            #expect(await session.offerMembers(input) == .showMenu(text: "x = console."))
            // The UI reports the edit it was just told to make.
            session.inputDidChange("x = console.")
            #expect(session.menu?.candidates.map(\.name) == ["error", "log"])
        }

        @Test("Choosing a module from the menu is ready for its members to be offered; a function isn't")
        func choosingAModule() async throws {
            let session = try makeSession()
            _ = await session.tab("hs.spoons.")
            #expect(session.menu?.candidates.map(\.name) == ["tools", "use"])
            #expect(session.acceptHighlighted()?.inputAwaitingMember == "hs.spoons.tools.")

            _ = await session.tab("hs.spoons.")
            #expect(session.acceptHighlighted(highlighting: 1)?.inputAwaitingMember == nil)
        }

        @Test("Nothing happens when a module has no members to choose from")
        func noMembersToOffer() async throws {
            let reflector = FakeReflector()
            reflector.properties["single"] = ["only"]
            let session = JSCompletionSession(engine: makeEngine(reflector, apiData: try fixtureAPIData()))
            #expect(await session.offerMembers("hs.spoons.tools.") == .ignored)
            #expect(await session.offerMembers("single.") == .ignored)
            #expect(session.menu == nil)
        }

        @Test("Tab on hs completes hs, rather than deleting it because types like HSColor match too")
        func typesMatchingHS() async {
            let reflector = FakeReflector()
            reflector.globals = ["HSColor", "HSImage"]
            let session = JSCompletionSession(engine: makeEngine(reflector))
            #expect(await session.tab("hs") == .complete(text: "hs.", selection: nil))
            #expect(await session.tab("HS") == .showMenu(text: "HS"))
            #expect(session.menu?.candidates.map(\.name) == ["HSColor", "HSImage"])
        }

        @Test("Return accepts the highlighted completion, selecting its first parameter, and closes the menu")
        func accepting() async throws {
            let session = try makeSession()
            _ = await session.tab("x = hs.screen.primary().s")
            session.moveHighlight(by: 1)
            #expect(session.acceptHighlighted()
                    == .complete(text: "x = hs.screen.primary().setOrigin(origin)", selection: 34..<40))
            #expect(session.menu == nil)
            #expect(session.acceptHighlighted() == nil)
        }

        @Test("A clicked completion is the one accepted")
        func acceptingAnother() async throws {
            let session = try makeSession()
            _ = await session.tab("hs.screen.")
            #expect(session.acceptHighlighted(highlighting: 2)
                    == .complete(text: "hs.screen.primary()", selection: nil))
        }

        @Test("Typing narrows the menu, keeping the highlighted completion if it still matches")
        func narrowing() async throws {
            let session = try makeSession()
            _ = await session.tab("hs.screen.")
            session.moveHighlight(by: 2)  // primary()
            session.inputDidChange("hs.screen.P")
            let menu = try #require(session.menu)
            #expect(menu.candidates.map(\.name) == ["primary"])
            #expect(menu.highlighted == 0)
            #expect(menu.stem == "P")

            // With one left, Tab accepts it, as it would have with no menu.
            #expect(session.tabInMenu() == .complete(text: "hs.screen.primary()", selection: nil))
            #expect(session.menu == nil)
        }

        @Test(
            "Input the menu's completions can't complete closes it",
            arguments: [
                "hs.screen.z",          // nothing matches
                "hs.screen.find(",      // moved on to the arguments
                "hs.screen",            // deleted the dot
                "hs.screen.primary().", // a new expression
            ]
        )
        func closing(input: String) async throws {
            let session = try makeSession()
            _ = await session.tab("hs.screen.")
            session.inputDidChange(input)
            #expect(session.menu == nil)
        }

        @Test("Deleting back to where the menu opened shows all its candidates again")
        func deletingToTheStem() async throws {
            let session = try makeSession()
            _ = await session.tab("hs.screen.")
            session.inputDidChange("hs.screen.p")
            session.inputDidChange("hs.screen.")
            #expect(session.menu?.candidates.map(\.name) == ["all", "find", "primary"])
        }

        @Test("Deleting back past where the menu opened closes it, as it only has that stem's candidates")
        func deletingPastTheStem() async throws {
            let session = try makeSession()
            _ = await session.tab("hs.screen.primary().se")
            session.inputDidChange("hs.screen.primary().se")
            #expect(session.menu != nil)
            session.inputDidChange("hs.screen.primary().s")
            #expect(session.menu == nil)
        }

        @Test("Tab with the menu open never starts another completion, and cancel closes it")
        func cancelling() async throws {
            let session = try makeSession()
            _ = await session.tab("hs.screen.")
            session.cancel()
            #expect(session.menu == nil)
            #expect(session.tabInMenu() == nil)
        }

        /// A session completing the globals `alpha1` and `alpha2`, which does something while the
        /// first Tab press is being worked out.
        private func makeSession(whileCompleting action: @escaping (JSCompletionSession) async -> Void) -> JSCompletionSession {
            let reflector = FakeReflector()
            reflector.globals = ["alpha1", "alpha2", "beta1", "beta2"]
            let session = JSCompletionSession(engine: makeEngine(reflector))
            reflector.onEvaluate = { [unowned reflector, unowned session] in
                reflector.onEvaluate = nil
                await action(session)
            }
            return session
        }

        @Test("Tab pressed again before the menu opens moves its highlight")
        func fastTabs() async {
            var second: JSCompletionEdit?
            let session = makeSession { second = await $0.tab("al") }
            #expect(await session.tab("al") == .showMenu(text: "alpha"))
            #expect(second == .ignored)
            #expect(session.menu?.highlighted == 1)
        }

        @Test("Tab pressed with different input takes over from one still being worked out")
        func overlappingTabs() async {
            var second: JSCompletionEdit?
            let session = makeSession { second = await $0.tab("be") }
            #expect(await session.tab("al") == .ignored)
            #expect(second == .showMenu(text: "beta"))
            #expect(session.menu?.candidates.map(\.name) == ["beta1", "beta2"])
        }

        @Test("Cancelling before the menu opens keeps it closed")
        func cancellingEarly() async {
            let session = makeSession { $0.cancel() }
            #expect(await session.tab("al") == .ignored)
            #expect(session.menu == nil)
        }

        @Test("No completion says so")
        func noCompletion() async throws {
            #expect(try await makeSession().tab("hs.screen.zzz") == .none)
        }

        @Test("The first parameter is found after the completion's start, and not in empty parens")
        func firstParameter() {
            #expect(JSCompletionSession.firstParameter(in: "f(a)(b, c)", after: 4) == 5..<6)
            #expect(JSCompletionSession.firstParameter(in: "f()", after: 0) == nil)
            #expect(JSCompletionSession.firstParameter(in: "frame", after: 0) == nil)
            #expect(JSCompletionSession.firstParameter(in: "f(abc", after: 0) == 2..<5)
        }
    }

    // MARK: - History

    @Suite("Input history")
    struct HistoryTests {
        @Test("Up steps back to the oldest entry and stops; down steps forward to an empty input")
        func stepping() {
            var history = JSInputHistory()
            #expect(history.previous() == nil)
            history.add("one")
            history.add("two")

            #expect(history.next() == nil)  // not stepping through history yet
            #expect(history.previous() == "two")
            #expect(history.previous() == "one")
            #expect(history.previous() == nil)
            #expect(history.next() == "two")
            #expect(history.next() == "")
            #expect(history.next() == nil)
        }

        @Test("Adding an entry stops stepping through history")
        func addingResets() {
            var history = JSInputHistory()
            history.add("one")
            #expect(history.previous() == "one")
            history.add("two")
            #expect(history.previous() == "two")
        }

        @Test("Showing an entry makes stepping carry on from it")
        func showing() {
            var history = JSInputHistory()
            ["one", "two", "three"].forEach { history.add($0) }
            history.show(1)
            #expect(history.previous() == "one")
            history.show(1)
            #expect(history.next() == "three")
        }
    }

    @Suite("Searching input history")
    struct HistorySearchTests {
        private let history = ["foo1", "bar", "foo2", "bar", "foo3"]

        private func entries(_ search: JSHistorySearch) -> [String] {
            search.matches.map(\.entry)
        }

        @Test("An empty query matches each entry once, by when it was last submitted")
        func emptyQuery() {
            let search = JSHistorySearch(history: history, direction: .backward)
            #expect(entries(search) == ["foo1", "foo2", "bar", "foo3"])
            #expect(search.matches.map(\.historyIndex) == [0, 2, 3, 4])
            #expect(search.matches.allSatisfy { $0.range.isEmpty })
        }

        @Test("Searching backward starts at the newest match, and forward at the oldest")
        func startingPoint() {
            var backward = JSHistorySearch(history: history, direction: .backward)
            backward.setQuery("foo")
            #expect(backward.selected?.entry == "foo3")
            var forward = JSHistorySearch(history: history, direction: .forward)
            forward.setQuery("foo")
            #expect(forward.selected?.entry == "foo1")
        }

        @Test("Matches ignore case, and say where the query is")
        func ranges() {
            var search = JSHistorySearch(history: ["hs.alert('Hi')", "x"], direction: .backward)
            search.setQuery("ALERT")
            #expect(search.matches.map(\.entry) == ["hs.alert('Hi')"])
            #expect(search.matches.first?.range == 3..<8)
        }

        @Test("Stepping moves a match at a time, stops at the ends, and changes direction")
        func stepping() {
            var search = JSHistorySearch(history: history, direction: .backward)
            search.setQuery("foo")
            let steps = [search.step(.backward)]
            #expect(search.selected?.entry == "foo2")
            let moreSteps = [search.step(.backward), search.step(.backward)]
            #expect(steps + moreSteps == [true, true, false])
            #expect(search.selected?.entry == "foo1")
            let forward = search.step(.forward)
            #expect(forward)
            #expect(search.direction == .forward)
            #expect(search.selected?.entry == "foo2")
        }

        @Test("A changed query finds the nearest match from the last one, in the search's direction")
        func refining() {
            var search = JSHistorySearch(history: history, direction: .backward)
            search.setQuery("f")
            search.step(.backward)
            #expect(search.selected?.entry == "foo2")
            // foo3 is newer, so foo2 is still the nearest going backward.
            search.setQuery("foo")
            #expect(search.selected?.entry == "foo2")
            // Nothing older matches, so it's the nearest the other way.
            search.setQuery("3")
            #expect(search.selected?.entry == "foo3")
        }

        @Test("Narrowing the query and widening it again keeps the same entry highlighted")
        func narrowingThenWidening() {
            var search = JSHistorySearch(history: ["ab", "ax"], direction: .backward)
            search.setQuery("ab")
            #expect(search.selected?.entry == "ab")
            search.setQuery("a")
            #expect(search.selected?.entry == "ab")
        }

        @Test("Nothing highlighted when nothing matches")
        func noMatches() {
            var search = JSHistorySearch(history: history, direction: .backward)
            search.setQuery("zzz")
            #expect(search.matches.isEmpty)
            #expect(search.selected == nil)
            let stepped = search.step(.backward)
            #expect(!stepped)
            #expect(search.hasHistory)
            #expect(!JSHistorySearch(history: [], direction: .forward).hasHistory)
        }

        @Test("The highlight moves within the matches")
        func movingHighlight() {
            var search = JSHistorySearch(history: history, direction: .backward)
            search.moveHighlight(by: -10)
            #expect(search.selected?.entry == "foo1")
            search.highlightLast()
            #expect(search.selected?.entry == "foo3")
            search.highlightFirst()
            search.moveHighlight(by: 1)
            #expect(search.selected?.entry == "foo2")
        }
    }
}
