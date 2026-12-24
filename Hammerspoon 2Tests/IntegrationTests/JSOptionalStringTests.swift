//
//  JSOptionalStringTests.swift
//  Hammerspoon 2Tests
//
//  Tests of JSOptionalString parameters and optionalPropertyString() (Engine/JSOptionalString.swift).
//  JavaScriptCore turns an omitted String? argument into "undefined" and null into "null", so members
//  that didn't check for those used them as real values: hs.http.post(url, null) sent the text "null"
//  as its body, and HSHTTPServer.setPassword(null) set a password of "null" rather than removing it.
//

import Testing
import AppKit
import JavaScriptCore
@testable import Hammerspoon_2

@objc private protocol OptionalStringProbeAPI: JSExport {
    func plain(_ value: JSOptionalString) -> String
    func emptyIsOmitted(_ value: JSOptionalString) -> String
    var property: String? { get set }
    var emptyProperty: String? { get set }
}

/// Reports what a script's optional strings are converted to, with "<nil>" for nil
@objc private class OptionalStringProbe: NSObject, OptionalStringProbeAPI {
    private var stored: String? = "initial"

    func plain(_ value: JSOptionalString) -> String { value.optionalString() ?? "<nil>" }
    func emptyIsOmitted(_ value: JSOptionalString) -> String { value.optionalString(emptyIsOmitted: true) ?? "<nil>" }

    var property: String? {
        get { stored ?? "<nil>" }
        set { stored = optionalPropertyString(newValue) }
    }

    var emptyProperty: String? {
        get { stored ?? "<nil>" }
        set { stored = optionalPropertyString(newValue, emptyIsOmitted: true) }
    }
}

@Suite("JSOptionalString tests")
struct JSOptionalStringTests {

    @Suite("Conversion")
    struct ConversionTests {
        private let context: JSContext

        init() throws {
            context = try #require(JSContext())
            context.setObject(OptionalStringProbe(), forKeyedSubscript: "probe" as NSString)
        }

        private func eval(_ script: String) -> String? {
            context.evaluateScript(script)?.toString()
        }

        @Test("A missing, undefined or null argument is nil", arguments: ["", "undefined", "null"])
        func omitted(argument: String) {
            #expect(eval("probe.plain(\(argument))") == "<nil>")
            #expect(eval("probe.emptyIsOmitted(\(argument))") == "<nil>")
        }

        @Test("Strings are kept, including \"undefined\" and \"null\"", arguments: ["en0", "undefined", "null"])
        func strings(string: String) {
            #expect(eval("probe.plain('\(string)')") == string)
            #expect(eval("probe.emptyIsOmitted('\(string)')") == string)
            #expect(eval("probe.property = '\(string)'; probe.property") == string)
        }

        @Test("An empty string is nil only on request")
        func emptyString() {
            #expect(eval("probe.plain('')")?.isEmpty == true)
            #expect(eval("probe.emptyIsOmitted('')") == "<nil>")
            #expect(eval("probe.property = ''; probe.property")?.isEmpty == true)
            #expect(eval("probe.emptyProperty = ''; probe.emptyProperty") == "<nil>")
        }

        @Test("Numbers are converted to strings, as for a String parameter")
        func numbers() {
            #expect(eval("probe.plain(42)") == "42")
        }

        @Test("null and undefined clear a property", arguments: ["undefined", "null"])
        func propertyIsCleared(value: String) {
            #expect(eval("probe.property") == "initial")
            #expect(eval("probe.property = \(value); probe.property") == "<nil>")
        }

        @Test("A property set from Swift is nil only for nil")
        func propertySetFromSwift() {
            #expect(optionalPropertyString("null") == "null")
            #expect(optionalPropertyString(nil) == nil)
        }
    }

    @Suite("Members taking optional strings", .serialized)
    struct MemberTests {
        @Test("null clears a menu bar item's title and tooltip, but the text \"null\" can be shown")
        func menuBarItem() throws {
            let harness = JSTestHarness()
            harness.loadModule(HSMenuBarModule.self, as: "menubar")
            harness.eval("var item = hs.menubar.create(true)")
            defer { harness.eval("item.destroy()") }
            let item = try #require(harness.evalValue("item")?.toObjectOf(HSMenuBarItem.self) as? HSMenuBarItem)

            harness.eval("item.title = 'null'; item.setTooltip('null')")
            #expect(item.title == "null")
            #expect(item.button?.toolTip == "null")
            harness.eval("item.title = null; item.setTooltip(null)")
            #expect(item.title == nil)
            #expect(item.button?.toolTip == nil)
            #expect(harness.hasException == false)
        }

        @Test("null clears a task's working directory")
        func taskWorkingDirectory() {
            let harness = JSTestHarness()
            harness.loadModule(HSTaskModule.self, as: "task")
            harness.eval("var t = hs.task.create('/bin/pwd', []); t.workingDirectory = '/tmp'")
            #expect(harness.evalString("t.workingDirectory") == "/tmp")
            #expect(harness.evalBool("t.workingDirectory = null; t.workingDirectory === null") == true)
        }

        @Test("null clears a hotkey's message")
        func hotkeyMessage() {
            let harness = JSTestHarness()
            harness.loadModule(HSHotkeyModule.self, as: "hotkey")
            harness.eval("var hk = hs.hotkey.create(['cmd', 'alt', 'ctrl', 'shift'], 'f19', () => {}); hk.message = 'Hello'")
            #expect(harness.evalString("hk.message") == "Hello")
            #expect(harness.evalBool("hk.message = null; hk.message === null") == true)
        }

        @Test("A null sort order means the filter's own")
        func windowFilterSortOrder() {
            let harness = JSTestHarness()
            harness.loadModule(HSWindowFilterModule.self, as: "windowfilter")
            harness.eval("hs.windowfilter.create({}).windows(null)")
            #expect(harness.hasException == false)
        }

        @Test("A null pattern matches the whole configuration store")
        func configurationStorePattern() {
            let harness = JSTestHarness()
            harness.loadModule(HSNetworkModule.self, as: "network")
            harness.expectTrue("Object.keys(hs.network.configurationStore(null)).length > 0")
        }

        @Test("null clears an HTTP server's interface")
        func httpServerInterface() {
            let harness = JSTestHarness()
            harness.loadModule(HSHTTPServerModule.self, as: "httpserver")
            harness.expectTrue("hs.httpserver.create().setInterface('localhost').setInterface(null).getInterface() === null")
        }

        @Test("hs.http sends no body for a missing one, and null removes a server's password and document root",
              arguments: [("null, null", ""), ("", ""), ("'null'", "null"), ("'undefined'", "undefined")])
        func httpBody(arguments: String, expected: String) async {
            let harness = JSTestHarness()
            harness.loadModule(HSHTTPModule.self, as: "http")
            harness.loadModule(HSHTTPServerModule.self, as: "httpserver")
            harness.eval("""
                var bodies = [], statuses = [];
                var server = hs.httpserver.create().setPort(0)
                    .setPassword('secret').setPassword(null)
                    .setDocumentRoot('/tmp').setDocumentRoot(null)
                    .setCallback((method, path, headers, body) => { bodies.push(body); return { body: 'ok', status: 200, headers: {} }; })
                    .start();
                """)
            defer { harness.eval("server.stop()") }
            #expect(await harness.waitForAsync(timeout: 5) { (harness.evalInt("server.getPort()") ?? 0) > 0 })

            let extra = arguments.isEmpty ? "" : ", \(arguments)"
            harness.eval("""
                var url = 'http://localhost:' + server.getPort() + '/';
                for (const request of [hs.http.post(url\(extra)), hs.http.put(url\(extra)), hs.http.doRequest(url, 'DELETE'\(extra))]) {
                    request.then(r => statuses.push(r.status));
                }
                """)
            #expect(await harness.waitForAsync(timeout: 10) { harness.evalInt("statuses.length") == 3 })
            #expect(harness.evalString("statuses.join()") == "200,200,200")
            #expect(harness.evalString("JSON.stringify(bodies)") == "[\"\(expected)\",\"\(expected)\",\"\(expected)\"]")
            #expect(harness.hasException == false)
        }

        @Test("A distributed notification posted with a null object has none",
              arguments: [("null", nil), ("'null'", "null")] as [(String, String?)])
        func distributedNotificationObject(argument: String, expected: String?) async {
            let harness = JSTestHarness()
            let name = "org.hammerspoon.test.\(UUID().uuidString)"
            let received = ReceivedObjects()
            let observer = DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(name), object: nil, queue: .main) { notification in
                let object = notification.object as? String
                MainActor.assumeIsolated { received.objects.append(object) }
            }
            defer { DistributedNotificationCenter.default().removeObserver(observer) }
            harness.loadModule(HSDistributedNotificationsModule.self, as: "distributednotifications")
            harness.eval("hs.distributednotifications.post('\(name)', \(argument), { a: 1 })")
            #expect(await harness.waitForAsync(timeout: 5) { received.objects.isEmpty == false })
            #expect(received.objects == [expected])
        }
    }
}

@MainActor private final class ReceivedObjects {
    var objects: [String?] = []
}
