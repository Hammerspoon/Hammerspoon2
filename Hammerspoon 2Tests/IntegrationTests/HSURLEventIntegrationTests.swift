//
//  HSURLEventIntegrationTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
@testable import Hammerspoon_2

/// Checks that the sender PID of a received URL reaches each kind of JS callback
@Suite("hs.urlevent tests")
struct HSURLEventTests {

    /// Sets `callbackJS` on a fresh `hs.urlevent`, delivers `url` from `senderPID`, and returns
    /// the PID the callback saw
    @MainActor
    private func pidSeenByCallback(_ callbackJS: String, url: String, senderPID: pid_t) throws -> Int? {
        let harness = JSTestHarness()
        let module = HSURLEventModule(engineID: UUID())
        harness.loadModule(module, as: "urlevent")
        defer { module.shutdown() }

        harness.eval(callbackJS)
        module.handleURL(try #require(URL(string: url)), senderPID: senderPID)
        #expect(!harness.hasException)
        return harness.evalInt("globalThis.gotPID")
    }

    @Test("bind callbacks receive the sender PID")
    @MainActor
    func testBindReceivesSenderPID() throws {
        let pid = try pidSeenByCallback(
            "hs.urlevent.bind('test', (name, params, pid, url) => { globalThis.gotPID = pid })",
            url: "hammerspoon2://test?a=b", senderPID: 1234)
        #expect(pid == 1234)
    }

    @Test("httpCallback receives the sender PID")
    @MainActor
    func testHTTPCallbackReceivesSenderPID() throws {
        let pid = try pidSeenByCallback(
            "hs.urlevent.httpCallback = (scheme, host, params, url, pid) => { globalThis.gotPID = pid }",
            url: "https://example.com/", senderPID: 4321)
        #expect(pid == 4321)
    }

    @Test("mailtoCallback receives the sender PID")
    @MainActor
    func testMailtoCallbackReceivesSenderPID() throws {
        let pid = try pidSeenByCallback(
            "hs.urlevent.mailtoCallback = (scheme, host, params, url, pid) => { globalThis.gotPID = pid }",
            url: "mailto:someone@example.com", senderPID: 5678)
        #expect(pid == 5678)
    }
}
