//
//  HSOSAScriptIntegrationTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
@testable import Hammerspoon_2

/// Integration tests for hs.osascript module
///
/// These tests verify AppleScript and OSA JavaScript execution via the XPC helper,
/// including result type mapping, error handling, and file-based script execution.
///
/// Tests that communicate with the XPC helper require the
/// HammerspoonOSAScriptHelper service to be available, which it is when running
/// tests inside Xcode with the built app bundle present.
@Suite("hs.osascript tests", .serialized)
struct HSOSAScriptIntegrationTests {

    // MARK: - Test Lifecycle

    init() async {
        await JSTestHarness.drainMainActorQueue()
    }

    // MARK: - Module API Tests

    @Test("hs.osascript is accessible as an object")
    func testModuleAccess() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        #expect(harness.evalTypeOf("hs.osascript") == "object")
    }

    @Test("hs.osascript exposes all expected functions")
    func testModuleFunctions() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        #expect(harness.evalTypeOf("hs.osascript.applescript") == "function")
        #expect(harness.evalTypeOf("hs.osascript.javascript") == "function")
        #expect(harness.evalTypeOf("hs.osascript.applescriptFromFile") == "function")
        #expect(harness.evalTypeOf("hs.osascript.javascriptFromFile") == "function")
        #expect(harness.evalTypeOf("hs.osascript._execute") == "function")
        #expect(harness.evalTypeOf("hs.osascript.applescriptSync") == "function")
        #expect(harness.evalTypeOf("hs.osascript.javascriptSync") == "function")
        #expect(harness.evalTypeOf("hs.osascript.applescriptSyncFromFile") == "function")
        #expect(harness.evalTypeOf("hs.osascript.javascriptSyncFromFile") == "function")
        #expect(harness.evalTypeOf("hs.osascript._executeSync") == "function")
    }

    // MARK: - Promise Return Type Tests

    @Test("applescript() returns a Promise")
    func testAppleScriptReturnsPromise() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.expectTrue("hs.osascript.applescript('return 1') instanceof Promise")
    }

    @Test("javascript() returns a Promise")
    func testJavaScriptReturnsPromise() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.expectTrue("hs.osascript.javascript('1') instanceof Promise")
    }

    // MARK: - Result Structure Tests

    @Test("Result object always contains success, result, and raw fields")
    func testResultStructure() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") {
            resolved = true
        }

        harness.eval("""
        var r;
        hs.osascript.applescript('return "test"').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        harness.expectTrue("r !== undefined && r !== null")
        harness.expectTrue("'success' in r")
        harness.expectTrue("'result' in r")
        harness.expectTrue("'raw' in r")
        #expect(harness.evalTypeOf("r.success") == "boolean")
        #expect(harness.evalTypeOf("r.raw") == "string")
    }

    // MARK: - AppleScript Type Mapping Tests

    @Test("applescript() maps a string return value correctly")
    func testAppleScriptReturnsString() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.applescript('return "hello from applescript"').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", "hello from applescript")
        harness.expectEqual("r.raw", "hello from applescript")
    }

    @Test("applescript() maps an integer return value correctly")
    func testAppleScriptReturnsInteger() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.applescript('return 42').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", 42)
    }

    @Test("applescript() maps boolean true correctly")
    func testAppleScriptReturnsBooleanTrue() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.applescript('return true').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        #expect(harness.evalBool("r.result") == true)
    }

    @Test("applescript() maps boolean false correctly")
    func testAppleScriptReturnsBooleanFalse() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.applescript('return false').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        #expect(harness.evalBool("r.result") == false)
    }

    @Test("applescript() maps a list return value to a JS array")
    func testAppleScriptReturnsList() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.applescript('return {1, 2, 3}').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        harness.expectTrue("Array.isArray(r.result)")
        harness.expectEqual("r.result.length", 3)
        harness.expectEqual("r.result[0]", 1)
        harness.expectEqual("r.result[1]", 2)
        harness.expectEqual("r.result[2]", 3)
    }

    @Test("applescript() maps a record return value to a JS object")
    func testAppleScriptReturnsRecord() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        // Identifiers that are not AE keywords are stored in the record's 'usrf'
        // field, keyed by the identifier as written.
        harness.eval("""
        var r;
        hs.osascript.applescript('return {firstName: "Alice", personAge: 30}').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        harness.expectTrue("typeof r.result === 'object' && r.result !== null")
        harness.expectEqual("r.result.firstName", "Alice")
        harness.expectEqual("r.result.personAge", 30)
    }

    @Test("applescript() maps missing value to null")
    func testAppleScriptReturnsMissingValue() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.applescript('return missing value').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        harness.expectTrue("r.result === null")
    }

    // MARK: - Record And Value Conversion Tests

    @Test("Record fields keyed by AE keywords keep their AppleScript names")
    func testRecordKeepsKeywordFields() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        // 'name' is the keyword 'pnam'; 'firstName' is a user-defined ('usrf') key.
        harness.eval("var r = hs.osascript.applescriptSync('return {name:\"Bob\", firstName:\"Alice\"}');")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result.name", "Bob")
        harness.expectEqual("r.result.firstName", "Alice")
        harness.expectEqual("Object.keys(r.result).length", 2)
    }

    @Test("Keyword record fields keep their values' types")
    func testRecordKeywordFieldTypes() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var r = hs.osascript.applescriptSync('return {bounds:{1, 2, 3, 4}, size:10}');")
        #expect(harness.evalBool("r.success") == true)
        harness.expectTrue("Array.isArray(r.result.bounds)")
        harness.expectEqual("r.result.bounds.join(',')", "1,2,3,4")
        harness.expectEqual("r.result.size", 10)
    }

    @Test("Multi-word keywords from Standard Additions are named as AppleScript shows them")
    func testRecordStandardAdditionsKeys() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var r = hs.osascript.applescriptSync('return info for POSIX file \"/tmp\"');")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result.name", "tmp")
        #expect(harness.evalBool("r.result.folder") == true)
        harness.expectEqual("r.result['displayed name']", "tmp")
        harness.expectTrue("typeof r.result['creation date'] === 'string'")
        harness.expectTrue("!isNaN(Date.parse(r.result['creation date']))")
    }

    @Test("A record typed as a class gets a class field")
    func testTypedRecordHasClass() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        // AppleScript returns a record with a 'class' field as a descriptor of that
        // class's type ('long' here), rather than as a plain 'reco'.
        harness.eval("var r = hs.osascript.applescriptSync('return {class:integer, id:3}');")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result.class", "integer")
        harness.expectEqual("r.result.id", 3)
        harness.expectEqual("r.raw", "{class:integer, id:3}")
    }

    @Test("A keyword field whose name is taken by a user-defined key is kept in raw form")
    func testRecordKeyCollision() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var r = hs.osascript.applescriptSync('return {name:1, |name|:2}');")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result.name", 2)
        harness.expectEqual("r.result['«class pnam»']", 1)

        // Even when the raw form is taken too, the field is kept.
        harness.eval("var r2 = hs.osascript.applescriptSync('return {name:1, |name|:2, |«class pnam»|:3}');")
        #expect(harness.evalBool("r2.success") == true)
        harness.expectEqual("r2.result.name", 2)
        harness.expectEqual("r2.result['«class pnam»']", 3)
        harness.expectEqual("r2.result['«class pnam» 2']", 1)
    }

    @Test("Application properties are named with the application's terminology")
    func testAppPropertiesRecord() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        // Built from Finder's terms without sending Finder any events (compiling the
        // tell block reads Finder's terminology, and `a reference to` isn't evaluated),
        // so this needs no Automation permission. With a Finder class as its 'class',
        // the record is typed as 'cfol', like the result of `properties of home`.
        harness.eval("""
        var r = hs.osascript.applescriptSync('tell application "Finder" to return {class:folder, owner privileges:read write, disk:a reference to startup disk}');
        """)
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result.class", "folder")
        // Finder's own terms, and one of its enumerations.
        harness.expectEqual("r.result['owner privileges']", "read write")
        // Object specifiers are shown as AppleScript source.
        harness.expectEqual("r.result.disk", "startup disk of application \"Finder\"")
    }

    @Test("raw shows records and lists as AppleScript source")
    func testRawForRecordsAndLists() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var rRec = hs.osascript.applescriptSync('return {name:\"Bob\", firstName:\"Alice\"}');")
        harness.expectEqual("rRec.raw", "{name:\"Bob\", firstName:\"Alice\"}")

        harness.eval("var rList = hs.osascript.applescriptSync('return {1, 2, 3}');")
        harness.expectEqual("rList.raw", "{1, 2, 3}")
    }

    @Test("Dates become ISO 8601 strings")
    func testDates() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var rAS = hs.osascript.applescriptSync('return current date');")
        #expect(harness.evalBool("rAS.success") == true)
        harness.expectTrue("typeof rAS.result === 'string' && !isNaN(Date.parse(rAS.result))")
        harness.expectTrue("rAS.raw.indexOf('date ') === 0")

        harness.eval("var rJS = hs.osascript.javascriptSync('new Date(86400000)');")
        harness.expectEqual("rJS.result", "1970-01-02T00:00:00Z")
    }

    @Test("File references become POSIX paths")
    func testFileReferences() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var rFile = hs.osascript.applescriptSync('return POSIX file \"/tmp\"');")
        harness.expectEqual("rFile.result", "/tmp")

        harness.eval("var rAlias = hs.osascript.applescriptSync('return path to home folder');")
        harness.expectTrue("rAlias.result.indexOf('/') === 0 && rAlias.result.slice(-1) === '/'")

        harness.eval("var rPath = hs.osascript.javascriptSync('Path(\"/tmp\")');")
        harness.expectEqual("rPath.result", "/private/tmp")
    }

    @Test("Types and constants become their names")
    func testTypesAndConstants() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var r = hs.osascript.applescriptSync('return {integer, text, yes, missing value}');")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result[0]", "integer")
        harness.expectEqual("r.result[1]", "text")
        harness.expectEqual("r.result[2]", "yes")
        harness.expectTrue("r.result[3] === null")
    }

    // MARK: - AppleScript Error Handling Tests

    @Test("applescript() resolves with success=false on syntax error")
    func testAppleScriptSyntaxError() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.applescript('this is not valid applescript @@@').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve even on error")
        #expect(harness.evalBool("r.success") == false)
        harness.expectTrue("r.result === null")
        harness.expectTrue("r.raw.length > 0")
    }

    @Test("applescript() resolves with success=false on runtime error")
    func testAppleScriptRuntimeError() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.applescript('error "intentional test error"').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve even on runtime error")
        #expect(harness.evalBool("r.success") == false)
        harness.expectTrue("r.result === null")
        harness.expectTrue("r.raw.length > 0")
    }

    @Test("Promise never rejects — even for script errors")
    func testPromiseNeverRejects() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        var rejected = false
        harness.registerCallback("onResolve") { resolved = true }
        harness.registerCallback("onReject") { rejected = true }

        harness.eval("""
        hs.osascript.applescript('this is not valid @@@')
            .then(function() { __test_callback('onResolve'); })
            .catch(function() { __test_callback('onReject'); });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved || rejected }
        #expect(completed, "Promise should settle")
        #expect(resolved, "Promise should resolve, not reject")
        #expect(!rejected, "Promise must NOT reject")
    }

    // MARK: - OSA JavaScript Tests

    @Test("javascript() evaluates arithmetic and returns the result")
    func testJavaScriptArithmetic() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.javascript('1 + 1').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", 2)
    }

    @Test("javascript() returns a string result")
    func testJavaScriptString() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.javascript('"hello from osa js"').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", "hello from osa js")
    }

    @Test("javascript() resolves with success=false on error")
    func testJavaScriptError() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.javascript('throw new Error("intentional error")').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve even on JS error")
        #expect(harness.evalBool("r.success") == false)
        harness.expectTrue("r.result === null")
        harness.expectTrue("r.raw.length > 0")
    }

    @Test("javascript() can query Finder's name via OSA JXA")
    func testJavaScriptFinderName() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.javascript('Application("Finder").name()').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", "Finder")
    }

    // MARK: - File-Based Tests

    @Test("applescriptFromFile() resolves with success=false for non-existent file")
    func testAppleScriptFromFileMissing() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.applescriptFromFile('/nonexistent/path/script.applescript').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 2.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == false)
        harness.expectTrue("r.result === null")
        harness.expectTrue("r.raw.indexOf('Failed to read file:') !== -1")
    }

    @Test("javascriptFromFile() resolves with success=false for non-existent file")
    func testJavaScriptFromFileMissing() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.javascriptFromFile('/nonexistent/path/script.js').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 2.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == false)
        harness.expectTrue("r.result === null")
        harness.expectTrue("r.raw.indexOf('Failed to read file:') !== -1")
    }

    @Test("applescriptFromFile() executes a valid script file")
    func testAppleScriptFromFile() async {
        let tmpPath = NSTemporaryDirectory() + "hs_osa_test_\(UUID().uuidString).applescript"
        try? "return \"from file\"".write(toFile: tmpPath, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: tmpPath) }

        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.applescriptFromFile('\(tmpPath)').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", "from file")
    }

    @Test("javascriptFromFile() executes a valid script file")
    func testJavaScriptFromFile() async {
        let tmpPath = NSTemporaryDirectory() + "hs_osa_test_\(UUID().uuidString).js"
        try? "2 + 2".write(toFile: tmpPath, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: tmpPath) }

        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.javascriptFromFile('\(tmpPath)').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", 4)
    }

    // MARK: - Low-level _execute Tests

    @Test("_execute() with 'AppleScript' language behaves like applescript()")
    func testExecuteAppleScript() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript._execute('return "via execute"', 'AppleScript').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", "via execute")
    }

    @Test("_execute() with 'JavaScript' language behaves like javascript()")
    func testExecuteJavaScript() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript._execute('3 * 3', 'JavaScript').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", 9)
    }

    // MARK: - Real-World Use Case Tests

    @Test("Get macOS system version via AppleScript")
    func testGetSystemVersion() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var r;
        hs.osascript.applescript('return system version of (system info)').then(function(result) {
            r = result;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 5.0) { resolved }
        #expect(completed, "Promise should resolve")
        #expect(harness.evalBool("r.success") == true)
        harness.expectTrue("typeof r.result === 'string' && r.result.length > 0")
    }

    @Test("Sequential script execution completes in order")
    func testSequentialExecution() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var results = [];
        hs.osascript.applescript('return 1')
            .then(function(r1) {
                results.push(r1.result);
                return hs.osascript.applescript('return 2');
            })
            .then(function(r2) {
                results.push(r2.result);
                return hs.osascript.applescript('return 3');
            })
            .then(function(r3) {
                results.push(r3.result);
                __test_callback('onResolve');
            });
        """)

        let completed = await harness.waitForAsync(timeout: 15.0) { resolved }
        #expect(completed, "All chained scripts should complete")
        harness.expectEqual("results.length", 3)
        harness.expectEqual("results[0]", 1)
        harness.expectEqual("results[1]", 2)
        harness.expectEqual("results[2]", 3)
    }

    @Test("A failed call does not prevent subsequent calls from succeeding")
    func testErrorDoesNotPoisonSubsequentCalls() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var secondResult;
        hs.osascript.applescript('invalid @@@').then(function(r1) {
            // r1.success === false; now run a valid script
            return hs.osascript.applescript('return 99');
        }).then(function(r2) {
            secondResult = r2;
            __test_callback('onResolve');
        });
        """)

        let completed = await harness.waitForAsync(timeout: 10.0) { resolved }
        #expect(completed, "Second call should complete")
        #expect(harness.evalBool("secondResult.success") == true)
        harness.expectEqual("secondResult.result", 99)
    }

    // MARK: - Synchronous API Tests

    @Test("applescriptSync() returns a result object synchronously")
    func testAppleScriptSyncReturnsObject() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var r = hs.osascript.applescriptSync('return \"sync hello\"');")
        harness.expectTrue("r !== null && r !== undefined")
        harness.expectTrue("'success' in r && 'result' in r && 'raw' in r")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", "sync hello")
        harness.expectEqual("r.raw", "sync hello")
    }

    @Test("javascriptSync() returns a result object synchronously")
    func testJavaScriptSyncReturnsObject() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var r = hs.osascript.javascriptSync('6 * 7');")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", 42)
    }

    @Test("applescriptSync() maps types correctly")
    func testAppleScriptSyncTypeMapping() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var rStr = hs.osascript.applescriptSync('return \"hello\"');")
        harness.expectEqual("rStr.result", "hello")

        harness.eval("var rNum = hs.osascript.applescriptSync('return 99');")
        harness.expectEqual("rNum.result", 99)

        harness.eval("var rBool = hs.osascript.applescriptSync('return true');")
        #expect(harness.evalBool("rBool.result") == true)

        harness.eval("var rNull = hs.osascript.applescriptSync('return missing value');")
        harness.expectTrue("rNull.result === null")
    }

    @Test("applescriptSync() returns success=false on script error")
    func testAppleScriptSyncError() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var r = hs.osascript.applescriptSync('this is not valid @@@');")
        #expect(harness.evalBool("r.success") == false)
        harness.expectTrue("r.result === null")
        harness.expectTrue("r.raw.length > 0")
    }

    @Test("javascriptSync() returns success=false on script error")
    func testJavaScriptSyncError() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var r = hs.osascript.javascriptSync('throw new Error(\"sync error\")');")
        #expect(harness.evalBool("r.success") == false)
        harness.expectTrue("r.result === null")
        harness.expectTrue("r.raw.length > 0")
    }

    @Test("applescriptSyncFromFile() executes a valid script file")
    func testAppleScriptSyncFromFile() {
        let tmpPath = NSTemporaryDirectory() + "hs_osa_sync_test_\(UUID().uuidString).applescript"
        try? "return \"sync from file\"".write(toFile: tmpPath, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: tmpPath) }

        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var r = hs.osascript.applescriptSyncFromFile('\(tmpPath)');")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", "sync from file")
    }

    @Test("applescriptSyncFromFile() returns success=false for non-existent file")
    func testAppleScriptSyncFromFileMissing() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var r = hs.osascript.applescriptSyncFromFile('/nonexistent/sync.applescript');")
        #expect(harness.evalBool("r.success") == false)
        harness.expectTrue("r.result === null")
        harness.expectTrue("r.raw.indexOf('Failed to read file:') !== -1")
    }

    @Test("javascriptSyncFromFile() executes a valid script file")
    func testJavaScriptSyncFromFile() {
        let tmpPath = NSTemporaryDirectory() + "hs_osa_sync_test_\(UUID().uuidString).js"
        try? "3 + 3".write(toFile: tmpPath, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: tmpPath) }

        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var r = hs.osascript.javascriptSyncFromFile('\(tmpPath)');")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", 6)
    }

    @Test("javascriptSyncFromFile() returns success=false for non-existent file")
    func testJavaScriptSyncFromFileMissing() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var r = hs.osascript.javascriptSyncFromFile('/nonexistent/sync.js');")
        #expect(harness.evalBool("r.success") == false)
        harness.expectTrue("r.result === null")
        harness.expectTrue("r.raw.indexOf('Failed to read file:') !== -1")
    }

    @Test("_executeSync() with 'AppleScript' language behaves like applescriptSync()")
    func testExecuteSyncAppleScript() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var r = hs.osascript._executeSync('return \"via executeSync\"', 'AppleScript');")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", "via executeSync")
    }

    @Test("_executeSync() with 'JavaScript' language behaves like javascriptSync()")
    func testExecuteSyncJavaScript() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        harness.eval("var r = hs.osascript._executeSync('5 * 5', 'JavaScript');")
        #expect(harness.evalBool("r.success") == true)
        harness.expectEqual("r.result", 25)
    }

    // MARK: - Real-World Use Case Tests (Concurrent)

    @Test("Multiple concurrent calls all resolve")
    func testConcurrentCalls() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        var results = [];
        function onResult(r) {
            results.push(r.result);
            if (results.length === 3) {
                __test_callback('onResolve');
            }
        }
        hs.osascript.applescript('return 10').then(onResult);
        hs.osascript.applescript('return 20').then(onResult);
        hs.osascript.applescript('return 30').then(onResult);
        """)

        let completed = await harness.waitForAsync(timeout: 15.0) { resolved }
        #expect(completed, "All three concurrent calls should complete")
        harness.expectEqual("results.length", 3)
        // Results can arrive in any order, but all three values must be present
        harness.expectTrue("results.indexOf(10) !== -1")
        harness.expectTrue("results.indexOf(20) !== -1")
        harness.expectTrue("results.indexOf(30) !== -1")
    }

    @Test("A slow script does not delay a fast one started after it")
    func testSlowScriptDoesNotBlockFastScript() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        // If the helper ran scripts one at a time, "fast" would have to wait
        // for the 3 second delay and would finish second.
        harness.eval("""
        var order = [];
        function onResult(r) {
            order.push(r.result);
            if (order.length === 2) {
                __test_callback('onResolve');
            }
        }
        hs.osascript.applescript('delay 3\\nreturn "slow"').then(onResult);
        hs.osascript.applescript('return "fast"').then(onResult);
        """)

        let completed = await harness.waitForAsync(timeout: 15.0) { resolved }
        #expect(completed, "Both scripts should complete")
        harness.expectEqual("order.length", 2)
        harness.expectEqual("order[0]", "fast")
        harness.expectEqual("order[1]", "slow")
    }

    @Test("A sync call is not held up by a slow async script")
    func testSyncCallNotBlockedBySlowAsyncScript() async {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        var resolved = false
        harness.registerCallback("onResolve") { resolved = true }

        harness.eval("""
        hs.osascript.applescript('delay 5\\nreturn "slow"').then(function() {
            __test_callback('onResolve');
        });
        """)

        // Give the slow script time to reach the helper before the sync call.
        try? await Task.sleep(for: .milliseconds(500))

        let clock = ContinuousClock()
        let elapsed = clock.measure {
            harness.eval("var syncResult = hs.osascript.applescriptSync('return 7');")
        }
        #expect(harness.evalBool("syncResult.success") == true)
        harness.expectEqual("syncResult.result", 7)
        #expect(elapsed < .seconds(3), "Sync call took \(elapsed); it should not wait for the slow script")

        // Let the slow script finish so it doesn't outlive the test.
        let completed = await harness.waitForAsync(timeout: 15.0) { resolved }
        #expect(completed, "Slow script should complete")
    }

    // MARK: - GUI Session Tests

    @Test("Scripts run in the user's GUI session")
    func testScriptsRunInGUISession() {
        let harness = JSTestHarness()
        harness.loadModule(HSOSAScriptModule.self, as: "osascript")

        // Calls made through JXA's ObjC bridge run in the helper process itself.
        // CGSessionCopyCurrentDictionary() returns NULL outside a Quartz GUI session,
        // which is where the helper ran before it joined Hammerspoon's session (#689).
        harness.eval(#"""
        var r = hs.osascript.javascriptSync('ObjC.import("CoreGraphics"); ObjC.castRefToObject($.CGSessionCopyCurrentDictionary()).count === undefined ? "none" : "session"');
        """#)
        #expect(harness.evalBool("r.success") == true)
        #expect(harness.evalString("r.result") == "session")
    }
}
