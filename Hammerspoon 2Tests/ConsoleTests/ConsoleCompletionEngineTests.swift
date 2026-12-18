//
//  ConsoleCompletionEngineTests.swift
//  Hammerspoon 2Tests
//
//  The Console's completion with the app's real api.json, and parsing api.json. JSCompletionTests
//  covers the completion engine itself.
//

import Foundation
import SwiftUI
import Testing
@testable import Hammerspoon_2

// MARK: - Engine integration tests

/// Tests against the app's bundled api.json, so they also catch the docs pipeline and the
/// completion parser drifting apart. `JSExportDocsTests` already requires a real api.json.
@MainActor
struct ConsoleCompletionEngineIntegrationTests {

    init() async throws {
        await ConsoleCompletionEngine.load()
        try #require(ConsoleCompletionEngine.shared.apiData != nil, "api.json isn't in the app bundle")
    }

    private func complete(_ input: String) async throws -> JSCompletionResult {
        try #require(await ConsoleCompletionEngine.shared.complete(input: input), "No completions for \(input)")
    }

    // MARK: Input parsing — prefix / stem / inputPrefix extraction

    @Test("complete extracts an empty stem from a bare module path")
    func extractsEmptyStem() async throws {
        let result = try await complete("hs.screen.")
        #expect(result.prefix == "hs.screen.")
        #expect(result.stem == "")
        #expect(result.inputPrefix == "")
    }

    @Test("complete extracts stem from a partial module path")
    func extractsStem() async throws {
        let result = try await complete("hs.screen.pri")
        #expect(result.prefix == "hs.screen.")
        #expect(result.stem == "pri")
        #expect(result.inputPrefix == "")
    }

    @Test("complete extracts inputPrefix from surrounding statement")
    func extractsInputPrefix() async throws {
        let result = try await complete("var x = hs.screen.")
        #expect(result.inputPrefix == "var x = ")
        #expect(result.prefix == "hs.screen.")
        #expect(result.stem == "")
    }

    @Test("complete extracts both inputPrefix and stem from a complex statement")
    func extractsBothPrefixAndStem() async throws {
        let result = try await complete("var x = hs.screen.pri")
        #expect(result.inputPrefix == "var x = ")
        #expect(result.prefix == "hs.screen.")
        #expect(result.stem == "pri")
    }

    // MARK: Module-level completions

    @Test("complete offers hs.screen's module functions")
    func hsScreenModuleHasCandidates() async throws {
        let names = try await complete("hs.screen.").candidates.map(\.name)
        #expect(names.contains("primary"))
        #expect(names.contains("all"))
    }

    @Test("complete module candidates are sorted alphabetically")
    func moduleItemsSortedAlphabetically() async throws {
        let names = try await complete("hs.screen.").candidates.map(\.name)
        #expect(names == names.sorted(), "Candidates must be in alphabetical order")
    }

    @Test("complete filters module candidates by stem case-insensitively")
    func caseInsensitiveStemFilter() async throws {
        let names = try await complete("hs.screen.PRIM").candidates.map(\.name)
        #expect(names.contains("primary"), "'primary' must match stem 'PRIM'")
    }

    @Test("complete does not match mid-word stems in module items")
    func midWordStemReturnsNil() async {
        // "reen" is not a prefix of any hs.screen member.
        #expect(await ConsoleCompletionEngine.shared.complete(input: "hs.screen.reen") == nil)
    }

    @Test("complete offers both hs's own functions and its sub-modules")
    func hsRootOffersMembersAndSubModules() async throws {
        let candidates = try await complete("hs.").candidates
        #expect(candidates.contains { $0.name == "reload" && $0.completion == "reload()" })
        #expect(candidates.contains { $0.name == "screen" && $0.completion == "screen." })
    }

    @Test("complete offers module functions declared outside the module's main file")
    func moduleFunctionsFromOtherFiles() async throws {
        let names = try await complete("hs.location.").candidates.map(\.name)
        #expect(names.contains("lookupAddress"))
    }

    // MARK: After-call completions

    @Test("complete resolves instance members after a zero-argument call")
    func instanceMembersAfterCall() async throws {
        let result = try await complete("hs.screen.primary().")
        #expect(result.prefix == "hs.screen.primary().")
        let names = result.candidates.map(\.name)
        #expect(names.contains("frame"))
        #expect(names.contains("next"))
        #expect(names.contains("primary") == false, "Module functions must not appear on an HSScreen")
    }

    @Test("complete preserves inputPrefix when completing after a call in a statement")
    func inputPrefixPreservedAfterCall() async throws {
        let result = try await complete("var s = hs.screen.primary().")
        #expect(result.inputPrefix == "var s = ")
        #expect(result.prefix == "hs.screen.primary().")
    }

    @Test("complete after-call candidates are sorted alphabetically")
    func afterCallCandidatesSorted() async throws {
        let names = try await complete("hs.screen.primary().").candidates.map(\.name)
        #expect(names == names.sorted(), "After-call candidates must be in alphabetical order")
    }

    @Test("complete offers nothing after a call that returns an array")
    func noInstanceMembersForArrayReturn() async {
        #expect(await ConsoleCompletionEngine.shared.complete(input: "hs.screen.all().") == nil)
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
        let json = try #require(harness.evalString("JSON.stringify(\(APICompletionData.loadedSpoonNamesJS))"))
        let names = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String])
        #expect(names.sorted() == ["$Dollar", "Caffeine", "FractalTiling"])
    }

    @Test("Loaded Spoon lookup yields an empty list when hs.spoons is missing")
    @MainActor
    func loadedSpoonNamesWithoutSpoons() {
        let harness = JSTestHarness()
        #expect(harness.evalString("JSON.stringify(\(APICompletionData.loadedSpoonNamesJS))") == "[]")
    }

    @Test("Invalid JSON isn't parsed")
    func invalidJSON() {
        #expect(APICompletionData(data: Data("{}".utf8)) == nil)
    }
}

// MARK: - Closing the menu when the cursor moves

/// The completion menu closes when the cursor leaves the end of the input, e.g. after a click.
@MainActor
struct ConsoleCompletionCursorTests {
    @Test("No selection, or just the cursor at the end, keeps the menu open")
    func cursorAtEnd() {
        let text = "hs.screen."
        #expect(ConsoleView.isInsertionPoint(nil, atEndOf: text))
        #expect(ConsoleView.isInsertionPoint(TextSelection(insertionPoint: text.endIndex), atEndOf: text))
        #expect(ConsoleView.isInsertionPoint(TextSelection(insertionPoint: "".endIndex), atEndOf: ""))
    }

    @Test("The cursor anywhere else, or a selection, closes the menu")
    func cursorElsewhere() throws {
        let text = "hs.screen."
        #expect(!ConsoleView.isInsertionPoint(TextSelection(insertionPoint: text.startIndex), atEndOf: text))
        let dot = try #require(text.lastIndex(of: "."))
        #expect(!ConsoleView.isInsertionPoint(TextSelection(insertionPoint: dot), atEndOf: text))
        #expect(!ConsoleView.isInsertionPoint(TextSelection(range: dot..<text.endIndex), atEndOf: text))
    }
}
