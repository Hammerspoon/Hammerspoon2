//
//  GlobalScopeTests.swift
//  Hammerspoon 2Tests
//

import Foundation
import JavaScriptCore
import Testing
@testable import Hammerspoon_2

/// Nothing of ours should end up in the global scope by accident, where it can clash with a user's
/// own names, and is offered by Tab completion (#639).
///
/// `globalThis` only lists some globals: top-level `const`, `let` and `class` declarations are
/// global without being properties of it. JavaScript can't enumerate those, so these tests also
/// read the declarations out of our scripts and look up each name.
///
/// They use `JSEngine.shared`, because that's where `ModuleRoot` loads each module's script. They're
/// synchronous, so no other test can run on the main actor and see its context change.
@Suite("Global scope tests", .serialized)
struct GlobalScopeTests {
    /// What engine.js declares for module scripts to use. Each is a name users' code can clash
    /// with, so think twice before adding one.
    private static let engineGlobals: Set<String> = [
        "EventEmitter", "LazyWatcherEmitter", "KeyedLazyWatcherEmitter", "failedToStart", "assertKnownEvent",
    ]

    /// Everything else a new context has that a bare JSContext doesn't
    private static let startupGlobals: Set<String> = [
        "hs", "require",
        // fetch()
        "fetch", "AbortController", "AbortSignal", "Blob", "DOMException", "File", "FormData", "Headers", "Request", "Response",
        // Types
        "HSColor", "HSFont", "HSImage", "HSPoint", "HSRect", "HSSize", "HSVideo",
    ]

    @Test("Loading every module adds nothing to the global scope")
    func modulesDoNotAddGlobals() throws {
        try withSharedEngine { context in
            var exceptions: [String] = []
            context.exceptionHandler = { _, exception in exceptions.append(exception.map(JSEngine.describe) ?? "unknown") }
            let scripts = try moduleScripts()
            try #require(!scripts.isEmpty, "No module scripts found in the app bundle")
            let before = globalNames(in: context)

            // Reading a property of `hs` loads that module, so this covers new ones automatically
            let loading = context.evaluateScript("""
                (function() {
                    for (const name of Object.getOwnPropertyNames(Object.getPrototypeOf(hs))) { void hs[name]; }
                })
                """)
            _ = loading?.call(withArguments: [])

            // A script that fails part way through could hide what the rest of it would have leaked
            #expect(exceptions.isEmpty, "Loading the modules threw")
            let loaded = try #require(JSEngine.shared.moduleRoot).modules
            for (name, source) in scripts {
                #expect(loaded[name] != nil, "hs.\(name) has a script, but wasn't loaded")
                let leaked = topLevelDeclarations(in: source).filter { isDeclared($0, in: context) }
                #expect(leaked.isEmpty, "hs.\(name).js leaks these names into the global scope")
            }
            #expect(globalNames(in: context).subtracting(before).sorted() == [])
        }
    }

    @Test("A new context only has the globals we mean it to")
    func startupGlobalsAreExpected() throws {
        try withSharedEngine { context in
            let bare = globalNames(in: try #require(JSContext()))
            // The fetch() library's internals aren't ours to rename
            let added = globalNames(in: context).subtracting(bare).filter { !$0.hasPrefix("_jsCoreExtras") }

            let unexpected = added.subtracting(Self.startupGlobals).subtracting(Self.engineGlobals)
            #expect(unexpected.sorted() == [])
        }
    }

    @Test("engine.js only declares what module scripts need")
    func engineGlobalsAreExpected() throws {
        let url = try #require(Bundle.main.url(forResource: "engine", withExtension: "js"))
        let source = try String(contentsOf: url, encoding: .utf8)

        #expect(Set(topLevelDeclarations(in: source)) == Self.engineGlobals)
    }

    @Test("A module script's private helpers outlive garbage collection")
    func helpersSurviveGarbageCollection() throws {
        try withSharedEngine { context in
            autoreleasepool { _ = context.evaluateScript("void hs.power") }
            unsafe JSSynchronousGarbageCollectForDebugging(context.jsGlobalContextRef)
            unsafe JSSynchronousGarbageCollectForDebugging(context.jsGlobalContextRef)

            // off() goes through hsPowerEmitterFor() and POWER_BATTERY_EVENTS. Removing a listener
            // that was never added does nothing else.
            let result = context.evaluateScript("""
                (function() { try { hs.power.off('change', () => {}); return 'ok' } catch (e) { return String(e) } })()
                """)
            #expect(result?.toString() == "ok")
        }
    }

    @Test("A leaked declaration is noticed, whatever its value", arguments: [
        "let leaked;", "var leaked;", "const leaked = undefined;", "class leaked {}", "function leaked() {}", "async function leaked() {}",
    ])
    func leaksAreNoticed(script: String) throws {
        #expect(topLevelDeclarations(in: script) == ["leaked"])

        let unwrapped = try #require(JSContext())
        unwrapped.evaluateScript(script)
        #expect(isDeclared("leaked", in: unwrapped))

        let wrapped = try #require(JSContext())
        wrapped.evaluateScript(JSEngine.wrappedInIIFE(script))
        #expect(!isDeclared("leaked", in: wrapped))
    }

    // MARK: - Helpers

    /// Runs `body` with a new context in `JSEngine.shared`, then leaves the engine as it was: with
    /// a context if it had one, or without.
    private func withSharedEngine(_ body: (JSContext) throws -> Void) throws {
        let engine = JSEngine.shared
        let hadContext = engine.hasContext()
        try engine.resetContext()
        defer {
            if hadContext {
                try? engine.resetContext()
            } else {
                engine.shutdown()
            }
        }
        try autoreleasepool { try body(try #require(engine.context)) }
    }

    /// The properties of `globalThis`, including ones that can't be enumerated
    private func globalNames(in context: JSContext) -> Set<String> {
        Set(context.evaluateScript("Object.getOwnPropertyNames(globalThis)")?.toArray() as? [String] ?? [])
    }

    /// Whether a name is taken in the global scope. Reading one that isn't throws, whereas `typeof`
    /// can't tell it from one that's declared but has no value (`let cached;`).
    private func isDeclared(_ name: String, in context: JSContext) -> Bool {
        context.evaluateScript("(function() { try { void \(name); return true } catch { return false } })()")?.toBool() ?? false
    }

    /// Each bundled `hs.foo.js`, by module name
    private func moduleScripts() throws -> [String: String] {
        let urls = Bundle.main.urls(forResourcesWithExtension: "js", subdirectory: nil) ?? []
        var scripts: [String: String] = [:]
        for url in urls where url.lastPathComponent.hasPrefix("hs.") {
            let name = url.deletingPathExtension().lastPathComponent.dropFirst("hs.".count)
            scripts[String(name)] = try String(contentsOf: url, encoding: .utf8)
        }
        return scripts
    }

    /// The names a script declares at its top level, going by what isn't indented
    private func topLevelDeclarations(in source: String) -> [String] {
        let declaration = /^(?:async\s+)?(?:const|let|var|class|function)\b[\s*]*([\w$]+)/.anchorsMatchLineEndings()
        return source.matches(of: declaration).map { String($0.output.1) }
    }
}
