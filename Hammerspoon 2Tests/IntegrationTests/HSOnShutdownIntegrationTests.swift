//
//  HSOnShutdownIntegrationTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
@testable import Hammerspoon_2

/// Tests for `hs.onShutdown`. Reloading and quitting tear down the whole engine, so most of these
/// call `ModuleRoot.runShutdownHandlers(reason:)` directly, as `JSEngine` does. The Spoons'
/// `shutdown()` is tested with the rest of `hs.spoons.load()`.
@Suite("hs.onShutdown tests")
struct HSOnShutdownTests {
    @Test("onShutdown is null until it's set")
    func testDefaultsToNull() {
        let harness = JSTestHarness()
        let root = harness.loadModuleRoot()
        #expect(harness.evalValue("hs.onShutdown")?.isNull == true)
        root.runShutdownHandlers(reason: .quit)
        #expect(!harness.hasException)
    }

    @Test("A function assigned to onShutdown is called with the reason", arguments: [ShutdownReason.reload, .quit])
    func testCallbackIsCalledWithReason(reason: ShutdownReason) {
        let harness = JSTestHarness()
        let root = harness.loadModuleRoot()
        var reasons: [String] = []
        harness.registerCallback("shutDown") { (reason: String) in reasons.append(reason) }
        harness.eval("hs.onShutdown = function(reason) { shutDown(reason) }")
        #expect(!harness.hasException)
        #expect(harness.evalTypeOf("hs.onShutdown") == "function")

        root.runShutdownHandlers(reason: reason)
        #expect(reasons == [reason.rawValue])
    }

    @Test("The shutdown handlers only run once")
    func testHandlersOnlyRunOnce() {
        let harness = JSTestHarness()
        let root = harness.loadModuleRoot()
        var calls = 0
        harness.registerCallback("onShutdown") { calls += 1 }
        harness.eval("hs.onShutdown = function() { __test_callback('onShutdown') }")

        root.runShutdownHandlers(reason: .reload)
        root.runShutdownHandlers(reason: .quit)
        #expect(calls == 1)
    }

    @Test("Assigning null removes the callback")
    func testAssigningNullRemovesCallback() {
        let harness = JSTestHarness()
        let root = harness.loadModuleRoot()
        var calls = 0
        harness.registerCallback("onShutdown") { calls += 1 }
        harness.eval("hs.onShutdown = function() { __test_callback('onShutdown') }")
        harness.eval("hs.onShutdown = null")
        #expect(!harness.hasException)
        #expect(harness.evalValue("hs.onShutdown")?.isNull == true)

        root.runShutdownHandlers(reason: .quit)
        #expect(calls == 0)
    }

    @Test("Assigning something that isn't a function leaves no callback")
    func testAssigningNonFunctionLeavesNoCallback() {
        let harness = JSTestHarness()
        let root = harness.loadModuleRoot()
        harness.eval("hs.onShutdown = 'not a function'")
        #expect(!harness.hasException)
        #expect(harness.evalValue("hs.onShutdown")?.isNull == true)

        root.runShutdownHandlers(reason: .quit)
        #expect(!harness.hasException)
    }

    @Test("An exception thrown by the callback is logged, not left on the context")
    func testThrowingCallbackDoesNotLeaveException() {
        let harness = JSTestHarness()
        let root = harness.loadModuleRoot()
        harness.eval("hs.onShutdown = function() { throw new Error('boom') }")

        root.runShutdownHandlers(reason: .quit)
        #expect(!harness.hasException)
        #expect(harness.context.exception == nil)
    }

    @Test("hs.reload() does nothing while the shutdown handlers run")
    func testReloadIsIgnoredDuringShutdown() {
        let harness = JSTestHarness()
        let root = harness.loadModuleRoot()
        var reloadedWhileShuttingDown: Bool?
        harness.registerCallback("onShutdown") { reloadedWhileShuttingDown = root.isShuttingDown }
        // If the guard didn't work, this would reload the real app's config
        harness.eval("hs.onShutdown = function() { __test_callback('onShutdown'); hs.reload() }")

        root.runShutdownHandlers(reason: .quit)
        #expect(reloadedWhileShuttingDown == true)
        #expect(!harness.hasException)
    }

    @Test("A callback nothing else references survives garbage collection")
    func testUnreferencedCallbackSurvivesGC() {
        let harness = JSTestHarness()
        let root = harness.loadModuleRoot()
        var calls = 0
        harness.registerCallback("onShutdown") { calls += 1 }
        // `void` + autoreleasepool, so eval's completion value doesn't keep the function alive
        autoreleasepool { _ = harness.eval("void (hs.onShutdown = function() { __test_callback('onShutdown') })") }
        harness.collectGarbage()

        root.runShutdownHandlers(reason: .quit)
        #expect(calls == 1)
    }

    @Test("reload() waits for the JavaScript that called it to finish")
    func testReloadIsDeferred() async {
        let harness = JSTestHarness()
        let root = harness.loadModuleRoot()
        var reloads = 0
        var reloadsSeenByCaller = -1
        root.performReload = { reloads += 1 }
        harness.registerCallback("check") { reloadsSeenByCaller = reloads }

        harness.eval("hs.reload(); __test_callback('check')")
        #expect(!harness.hasException)
        #expect(reloadsSeenByCaller == 0)
        #expect(await harness.waitForAsync { reloads == 1 })
    }

    @Test("Several reload() calls before the reload happens reload once")
    func testRepeatedReloadsAreCoalesced() async throws {
        let harness = JSTestHarness()
        let root = harness.loadModuleRoot()
        var reloads = 0
        root.performReload = { reloads += 1 }

        harness.eval("hs.reload(); hs.reload()")
        #expect(await harness.waitForAsync { reloads > 0 })
        try await Task.sleep(for: .milliseconds(50))
        #expect(reloads == 1)

        harness.eval("hs.reload()")
        #expect(await harness.waitForAsync { reloads == 2 })
    }

    @Test("Shutting the root down drops a reload that hasn't happened yet")
    func testShutdownDropsPendingReload() async throws {
        let harness = JSTestHarness()
        let root = harness.loadModuleRoot()
        var reloads = 0
        root.performReload = { reloads += 1 }

        harness.eval("hs.reload()")
        root.shutdown()
        try await Task.sleep(for: .milliseconds(50))
        #expect(reloads == 0)
    }

    @Test("Shutdown removes the callback")
    func testShutdownRemovesCallback() {
        let harness = JSTestHarness()
        let root = harness.loadModuleRoot()
        harness.eval("hs.onShutdown = function() {}")

        root.shutdown()
        #expect(root.onShutdown == nil)
    }
}

/// Tests that `JSEngine` runs the shutdown handlers with the right reason, before the context goes
@Suite("JSEngine shutdown reasons")
struct JSEngineShutdownReasonTests {
    /// Starts `engine` with an `hs.onShutdown` that appends its reason to the returned box
    private func startEngine(_ engine: JSEngine) throws -> ReasonBox {
        let box = ReasonBox()
        try engine.resetContext()
        let record: @convention(block) (String) -> Void = { box.reasons.append($0) }
        engine["record"] = record
        engine.eval("hs.onShutdown = (reason) => record(reason)")
        return box
    }

    @Test("Reloading calls hs.onShutdown with \"reload\"")
    func testReloadReason() throws {
        let engine = JSEngine()
        defer { engine.shutdown() }
        let box = try startEngine(engine)

        try engine.resetContext()
        #expect(box.reasons == ["reload"])
    }

    @Test("Shutting down calls hs.onShutdown with the reason given", arguments: [ShutdownReason.reload, .quit])
    func testShutdownReason(reason: ShutdownReason) throws {
        let engine = JSEngine()
        let box = try startEngine(engine)

        engine.shutdown(reason: reason)
        #expect(box.reasons == [reason.rawValue])
    }

    private final class ReasonBox {
        var reasons: [String] = []
    }
}
