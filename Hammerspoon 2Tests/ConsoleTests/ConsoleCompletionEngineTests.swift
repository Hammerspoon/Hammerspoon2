//
//  ConsoleCompletionEngineTests.swift
//  Hammerspoon 2Tests
//

import Testing
@testable import Hammerspoon_2

// MARK: - Result construction helper

private extension ConsoleCompletionEngine.Result {
    static func make(
        inputPrefix: String = "",
        prefix: String = "hs.screen.",
        stem: String,
        candidates: [(name: String, completion: String)]
    ) -> ConsoleCompletionEngine.Result {
        ConsoleCompletionEngine.Result(
            inputPrefix: inputPrefix,
            prefix: prefix,
            stem: stem,
            candidates: candidates.map {
                ConsoleCompletionEngine.Result.Candidate(name: $0.name, completion: $0.completion)
            }
        )
    }
}

// MARK: - Result unit tests

/// Pure unit tests for `ConsoleCompletionEngine.Result`.
/// These depend on no external state and always run.
struct ResultTests {

    // MARK: longestCommonPrefix

    @Test("longestCommonPrefix returns stem when candidates list is empty")
    func lcpEmptyCandidates() {
        let result = ConsoleCompletionEngine.Result.make(stem: "foo", candidates: [])
        #expect(result.longestCommonPrefix == "foo")
    }

    @Test("longestCommonPrefix returns full name for a single candidate")
    func lcpSingleCandidate() {
        let result = ConsoleCompletionEngine.Result.make(
            stem: "pri",
            candidates: [("primary", "primary()")]
        )
        #expect(result.longestCommonPrefix == "primary")
    }

    @Test("longestCommonPrefix finds the shared prefix across multiple candidates")
    func lcpMultipleCandidates() {
        let result = ConsoleCompletionEngine.Result.make(
            stem: "set",
            candidates: [
                ("setFrame",  "setFrame(frame)"),
                ("setMode",   "setMode(width, height)"),
                ("setOrigin", "setOrigin(origin)"),
            ]
        )
        #expect(result.longestCommonPrefix == "set")
    }

    @Test("longestCommonPrefix returns empty string when candidates share no prefix")
    func lcpNoCommonPrefix() {
        let result = ConsoleCompletionEngine.Result.make(
            stem: "",
            candidates: [
                ("frame", "frame"),
                ("zoom",  "zoom()"),
            ]
        )
        #expect(result.longestCommonPrefix == "")
    }

    @Test("longestCommonPrefix extends beyond the stem when candidates agree further")
    func lcpBeyondStem() {
        let result = ConsoleCompletionEngine.Result.make(
            stem: "pri",
            candidates: [
                ("primary",       "primary()"),
                ("primaryScreen", "primaryScreen()"),
            ]
        )
        #expect(result.longestCommonPrefix == "primary")
    }

    // MARK: isUnique

    @Test("isUnique is true when exactly one candidate exists")
    func isUniqueWithOneCandidate() {
        let result = ConsoleCompletionEngine.Result.make(
            stem: "primary",
            candidates: [("primary", "primary()")]
        )
        #expect(result.isUnique)
    }

    @Test("isUnique is false when multiple candidates exist")
    func isUniqueWithMultipleCandidates() {
        let result = ConsoleCompletionEngine.Result.make(
            stem: "s",
            candidates: [
                ("setFrame", "setFrame(frame)"),
                ("screen",   "screen"),
            ]
        )
        #expect(result.isUnique == false)
    }

    @Test("isUnique is false when no candidates exist")
    func isUniqueWithNoCandidates() {
        let result = ConsoleCompletionEngine.Result.make(stem: "xyz", candidates: [])
        #expect(result.isUnique == false)
    }

    // MARK: displayString

    @Test("displayString joins completions with two spaces")
    func displayStringMultiple() {
        let result = ConsoleCompletionEngine.Result.make(
            stem: "",
            candidates: [
                ("all",     "all()"),
                ("primary", "primary()"),
                ("screens", "screens"),
            ]
        )
        #expect(result.displayString == "all()  primary()  screens")
    }

    @Test("displayString for a single candidate has no separator")
    func displayStringSingle() {
        let result = ConsoleCompletionEngine.Result.make(
            stem: "",
            candidates: [("all", "all()")]
        )
        #expect(result.displayString == "all()")
    }

    @Test("displayString uses the formatted completion string, not the bare name")
    func displayStringUsesCompletion() {
        let result = ConsoleCompletionEngine.Result.make(
            stem: "",
            candidates: [("setMode", "setMode(width, height, scale, frequency)")]
        )
        #expect(result.displayString == "setMode(width, height, scale, frequency)")
    }
}

// MARK: - Engine unit tests

/// Tests for `ConsoleCompletionEngine.complete(input:)` that do not require
/// api.json to be loaded (they verify input-shape rejection or the always-injected
/// "hs" global).  The struct is `@MainActor` because `ConsoleCompletionEngine.shared`
/// is isolated to the main actor.
@MainActor
struct ConsoleCompletionEngineUnitTests {

    // MARK: Inputs that always produce nil

    @Test(
        "complete returns nil for inputs it cannot safely complete",
        arguments: [
            "hs.screen.primary().next().",  // nested call chain
            "hs.screen.primary(foo.",        // open call with argument
            "hs.screen.setMode(1920.",       // call with numeric argument
            "hs.screen.primary(x).",         // call with argument, then dot
        ]
    )
    func completeAlwaysNilInputs(input: String) {
        #expect(ConsoleCompletionEngine.shared.complete(input: input) == nil)
    }

    // MARK: Global variable completion

    @Test("complete with empty input always includes hs in candidates")
    func completeEmptyInputIncludesHs() {
        let result = ConsoleCompletionEngine.shared.complete(input: "")
        let found = result?.candidates.contains(where: { $0.name == "hs" }) ?? false
        #expect(found, "hs must always appear in global completions")
    }

    @Test("complete with stem 'h' includes hs in candidates")
    func completeStemHIncludesHs() {
        let result = ConsoleCompletionEngine.shared.complete(input: "h")
        let found = result?.candidates.contains(where: { $0.name == "hs" }) ?? false
        #expect(found, "hs starts with 'h' and must always appear")
    }

    @Test("complete with stem 'hs' produces exactly hs as a candidate")
    func completeStemHsFindsHs() {
        let result = ConsoleCompletionEngine.shared.complete(input: "hs")
        let found = result?.candidates.contains(where: { $0.name == "hs" }) ?? false
        #expect(found)
    }

    @Test("complete suppresses _jsCoreExtras names from global candidates")
    func completeHidesJSCoreExtras() {
        // Attempting to complete these names must yield nothing from that namespace.
        let result = ConsoleCompletionEngine.shared.complete(input: "_jsCoreExtras")
        if let result {
            let hasExtras = result.candidates.contains(where: { $0.name.hasPrefix("_jsCoreExtras") })
            #expect(hasExtras == false, "_jsCoreExtras names must never appear in completions")
        }
        // nil result is also acceptable — all matches were filtered out.
    }

    @Test("global candidate filtering is anchored to the start of the name")
    func completeGlobalFilterIsAnchored() {
        // "xhs" is not a prefix of "hs", so "hs" should not appear.
        let result = ConsoleCompletionEngine.shared.complete(input: "xhs")
        if let result {
            let found = result.candidates.contains(where: { $0.name == "hs" })
            #expect(found == false, "'hs' must not match stem 'xhs'")
        }
    }
}

// MARK: - Engine integration tests

/// Tests against the app's bundled api.json, so they also catch the docs pipeline and the
/// completion parser drifting apart. `JSExportDocsTests` already requires a real api.json.
@MainActor
struct ConsoleCompletionEngineIntegrationTests {

    init() async throws {
        await ConsoleCompletionEngine.shared.load()
        try #require(ConsoleCompletionEngine.shared.apiData != nil, "api.json isn't in the app bundle")
    }

    private func complete(_ input: String) throws -> ConsoleCompletionEngine.Result {
        try #require(ConsoleCompletionEngine.shared.complete(input: input), "No completions for \(input)")
    }

    // MARK: Input parsing — prefix / stem / inputPrefix extraction

    @Test("complete extracts an empty stem from a bare module path")
    func extractsEmptyStem() throws {
        let result = try complete("hs.screen.")
        #expect(result.prefix == "hs.screen.")
        #expect(result.stem == "")
        #expect(result.inputPrefix == "")
    }

    @Test("complete extracts stem from a partial module path")
    func extractsStem() throws {
        let result = try complete("hs.screen.pri")
        #expect(result.prefix == "hs.screen.")
        #expect(result.stem == "pri")
        #expect(result.inputPrefix == "")
    }

    @Test("complete extracts inputPrefix from surrounding statement")
    func extractsInputPrefix() throws {
        let result = try complete("var x = hs.screen.")
        #expect(result.inputPrefix == "var x = ")
        #expect(result.prefix == "hs.screen.")
        #expect(result.stem == "")
    }

    @Test("complete extracts both inputPrefix and stem from a complex statement")
    func extractsBothPrefixAndStem() throws {
        let result = try complete("var x = hs.screen.pri")
        #expect(result.inputPrefix == "var x = ")
        #expect(result.prefix == "hs.screen.")
        #expect(result.stem == "pri")
    }

    // MARK: Module-level completions

    @Test("complete offers hs.screen's module functions")
    func hsScreenModuleHasCandidates() throws {
        let names = try complete("hs.screen.").candidates.map(\.name)
        #expect(names.contains("primary"))
        #expect(names.contains("all"))
    }

    @Test("complete module candidates are sorted alphabetically")
    func moduleItemsSortedAlphabetically() throws {
        let names = try complete("hs.screen.").candidates.map(\.name)
        #expect(names == names.sorted(), "Candidates must be in alphabetical order")
    }

    @Test("complete filters module candidates by stem case-insensitively")
    func caseInsensitiveStemFilter() throws {
        let names = try complete("hs.screen.PRIM").candidates.map(\.name)
        #expect(names.contains("primary"), "'primary' must match stem 'PRIM'")
    }

    @Test("complete does not match mid-word stems in module items")
    func midWordStemReturnsNil() {
        // "reen" is not a prefix of any hs.screen member.
        #expect(ConsoleCompletionEngine.shared.complete(input: "hs.screen.reen") == nil)
    }

    @Test("complete offers both hs's own functions and its sub-modules")
    func hsRootOffersMembersAndSubModules() throws {
        let candidates = try complete("hs.").candidates
        #expect(candidates.contains { $0.name == "reload" && $0.completion == "reload()" })
        #expect(candidates.contains { $0.name == "screen" && $0.completion == "screen." })
    }

    @Test("complete offers module functions declared outside the module's main file")
    func moduleFunctionsFromOtherFiles() throws {
        let names = try complete("hs.location.").candidates.map(\.name)
        #expect(names.contains("lookupAddress"))
    }

    // MARK: After-call completions

    @Test("complete resolves instance members after a zero-argument call")
    func instanceMembersAfterCall() throws {
        let result = try complete("hs.screen.primary().")
        #expect(result.prefix == "hs.screen.primary().")
        let names = result.candidates.map(\.name)
        #expect(names.contains("frame"))
        #expect(names.contains("next"))
        #expect(names.contains("primary") == false, "Module functions must not appear on an HSScreen")
    }

    @Test("complete preserves inputPrefix when completing after a call in a statement")
    func inputPrefixPreservedAfterCall() throws {
        let result = try complete("var s = hs.screen.primary().")
        #expect(result.inputPrefix == "var s = ")
        #expect(result.prefix == "hs.screen.primary().")
    }

    @Test("complete after-call candidates are sorted alphabetically")
    func afterCallCandidatesSorted() throws {
        let names = try complete("hs.screen.primary().").candidates.map(\.name)
        #expect(names == names.sorted(), "After-call candidates must be in alphabetical order")
    }

    @Test("complete offers nothing after a call that returns an array")
    func noInstanceMembersForArrayReturn() {
        #expect(ConsoleCompletionEngine.shared.complete(input: "hs.screen.all().") == nil)
    }
}

// MARK: - api.json parsing

/// Tests for `APICompletionData`, using a small api.json shaped like the docs pipeline's output.
struct APICompletionDataTests {

    private static let fixture = Data("""
    {
      "modules": [
        {
          "name": "hs",
          "methods": [{ "name": "reload", "params": [] }],
          "properties": [],
          "types": []
        },
        {
          "name": "hs.widget",
          "methods": [
            { "name": "first", "params": [], "returns": { "type": "HSWidget" } },
            { "name": "find", "params": [{ "name": "name" }], "returns": { "type": "HSWidget | null" } },
            { "name": "all", "params": [], "returns": { "type": "HSWidget[]" } },
            { "name": "byName", "params": [], "returns": { "type": "Record<string, HSWidget>" } },
            { "name": "count", "params": [], "returns": { "type": "number" } }
          ],
          "properties": [{ "name": "enabled" }],
          "types": [
            {
              "name": "HSWidgetAPI",
              "type": "typedef",
              "methods": [
                { "name": "resize", "params": [{ "name": "w" }, { "name": "h" }] },
                { "name": "make", "params": [], "isStatic": true }
              ],
              "properties": [{ "name": "size" }]
            }
          ]
        }
      ],
      "types": [
        {
          "name": "HSRectAPI",
          "type": "typedef",
          "methods": [],
          "properties": [{ "name": "x" }]
        }
      ]
    }
    """.utf8)

    private func data() throws -> APICompletionData {
        try #require(APICompletionData(data: Self.fixture))
    }

    @Test("Module functions and properties are module items")
    func moduleItems() throws {
        let items = try data().moduleItems["hs.widget"] ?? []
        #expect(items.map(\.formattedCompletion).sorted() == ["all()", "byName()", "count()", "enabled", "find(name)", "first()"])
    }

    @Test("Members of a module's types are instance items, keyed by typeName")
    func moduleTypeInstanceItems() throws {
        let items = try data().instanceItems["HSWidget"] ?? []
        #expect(items.map(\.formattedCompletion).sorted() == ["resize(w, h)", "size"])
    }

    @Test("Members of shared top-level types are instance items")
    func sharedTypeInstanceItems() throws {
        let items = try data().instanceItems["HSRect"] ?? []
        #expect(items.map(\.name) == ["x"])
    }

    @Test("Single-object return types are recorded, collections are not")
    func returnTypes() throws {
        let returnTypes = try data().returnTypes
        #expect(returnTypes["hs.widget.first"] == "HSWidget")
        #expect(returnTypes["hs.widget.find"] == "HSWidget")
        #expect(returnTypes["hs.widget.all"] == nil)
        #expect(returnTypes["hs.widget.byName"] == nil)
    }

    @Test("Module names include ones without members, and sub-modules are listed per parent")
    func moduleNames() throws {
        let data = try data()
        #expect(data.moduleNames == ["hs", "hs.widget"])
        #expect(data.subModuleNames(of: "hs") == ["widget"])
        #expect(data.subModuleNames(of: "hs.widget").isEmpty)
    }

    @Test("Loaded Spoons are hs.spoons' own objects, not its functions, private names or non-identifiers")
    @MainActor
    func loadedSpoonNames() throws {
        let harness = JSTestHarness()
        harness.eval("""
            var hs = { spoons: { use: function() {}, _installBindHotkeys: function() {},
                                 _private: {}, Missing: null, Count: 3,
                                 FractalTiling: { start: function() {} }, Caffeine: {},
                                 "My-Spoon": {}, "My.Spoon": {}, "1Spoon": {}, $Dollar: {} } }
            """)
        let json = try #require(harness.evalString(APICompletionData.loadedSpoonNamesJS))
        let names = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String])
        #expect(names.sorted() == ["$Dollar", "Caffeine", "FractalTiling"])
    }

    @Test("Loaded Spoon lookup yields an empty list when hs.spoons is missing")
    @MainActor
    func loadedSpoonNamesWithoutSpoons() {
        let harness = JSTestHarness()
        #expect(harness.evalString(APICompletionData.loadedSpoonNamesJS) == "[]")
    }

    @Test("Invalid JSON isn't parsed")
    func invalidJSON() {
        #expect(APICompletionData(data: Data("{}".utf8)) == nil)
    }
}
