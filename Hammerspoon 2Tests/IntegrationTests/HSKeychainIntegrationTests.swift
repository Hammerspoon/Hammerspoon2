//
//  HSKeychainIntegrationTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
import Security
import Synchronization
@testable import Hammerspoon_2

/// Builds made without code signing (CI, hs2vm) have no keychain access group, so only a signed
/// local build can run the real-keychain tests
private nonisolated func hasKeychainEntitlement() -> Bool {
    SecurityKeychainStore.entitledAccessGroup() != nil
}

/// Evaluates `promise`, and waits for it to settle into `__value` or `__error`
private func settle(_ harness: JSTestHarness, _ promise: String) async -> Bool {
    harness.eval("""
        var __settled = false, __value = undefined, __error = undefined;
        (\(promise)).then(v => { __value = v; __settled = true }, e => { __error = e; __settled = true });
        """)
    return await harness.waitForAsync(timeout: 5) { harness.evalBool("__settled") == true }
}

@Suite("hs.keychain tests")
struct HSKeychainTests {

    // MARK: - API structure

    @Suite("hs.keychain API structure")
    struct HSKeychainStructureTests {
        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSKeychainModule(engineID: UUID(), store: MockKeychainStore()), as: "keychain")
            return harness
        }

        @Test("functions are functions", arguments: ["set", "get", "remove", "items", "importIdentity", "importCertificate",
                                                     "removeCertificate", "certificates"])
        func testFunctions(name: String) {
            #expect(makeHarness().evalTypeOf("hs.keychain.\(name)") == "function")
        }

        @Test("isAvailable reflects the store")
        func testIsAvailable() {
            #expect(makeHarness().evalBool("hs.keychain.isAvailable") == true)

            let harness = JSTestHarness()
            harness.loadModule(HSKeychainModule(engineID: UUID(), store: SecurityKeychainStore(accessGroup: nil)),
                               as: "keychain")
            #expect(harness.evalBool("hs.keychain.isAvailable") == false)
        }
    }

    // MARK: - Behaviour, against a fake store

    @Suite("hs.keychain behaviour")
    struct HSKeychainBehaviourTests {
        let store = MockKeychainStore()

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSKeychainModule(engineID: UUID(), store: store), as: "keychain")
            return harness
        }

        @Test("a stored secret can be read back")
        func testRoundTrip() async {
            let harness = makeHarness()
            harness.eval("hs.keychain.set('svc', 'alice', 's3cret')")
            #expect(!harness.hasException)

            #expect(await settle(harness, "hs.keychain.get('svc', 'alice')"))
            #expect(harness.evalString("__value") == "s3cret")
            #expect(harness.evalBool("__error === undefined") == true)
        }

        @Test("set replaces an existing secret")
        func testReplace() async {
            let harness = makeHarness()
            harness.eval("hs.keychain.set('svc', 'alice', 'one'); hs.keychain.set('svc', 'alice', 'two')")
            #expect(await settle(harness, "hs.keychain.get('svc', 'alice')"))
            #expect(harness.evalString("__value") == "two")
        }

        @Test("get resolves to null for a missing secret")
        func testGetMissing() async {
            let harness = makeHarness()
            #expect(await settle(harness, "hs.keychain.get('svc', 'nobody')"))
            #expect(harness.evalBool("__value === null") == true)
        }

        @Test("get passes its reason to the store, and an omitted reason as nil")
        func testReason() async {
            let harness = makeHarness()
            #expect(await settle(harness, "hs.keychain.get('svc', 'alice', 'log in')"))
            #expect(store.state.withLock { $0.lastReason } == .some("log in"))

            #expect(await settle(harness, "hs.keychain.get('svc', 'alice')"))
            #expect(store.state.withLock { $0.lastReason } == .some(nil))
        }

        @Test("get rejects a missing account with EINVALIDARG")
        func testGetMissingAccount() async {
            let harness = makeHarness()
            #expect(await settle(harness, "hs.keychain.get('svc')"))
            #expect(harness.evalString("__error.code") == "EINVALIDARG")
            #expect(harness.evalBool("__error instanceof Error") == true)
        }

        @Test("get rejects with the store's error code and OSStatus")
        func testGetFailure() async {
            store.state.withLock { $0.failure = KeychainError(status: errSecUserCanceled) }
            let harness = makeHarness()
            #expect(await settle(harness, "hs.keychain.get('svc', 'alice')"))
            #expect(harness.evalString("__error.code") == "ECANCELED")
            #expect(harness.evalInt("__error.status") == Int(errSecUserCanceled))
            #expect(harness.evalBool("__error.message.startsWith('hs.keychain.get(): ')") == true)
        }

        @Test("set passes its options to the store")
        func testOptions() throws {
            let harness = makeHarness()
            harness.eval("""
                hs.keychain.set('svc', 'alice', 'x', { label: 'L', comment: 'C', requireUserPresence: true })
                hs.keychain.set('svc', 'bob', 'y', { synchronizable: true })
                """)
            #expect(!harness.hasException)

            let alice = try #require(store.write(service: "svc", account: "alice"))
            #expect(alice == KeychainWrite(service: "svc", account: "alice", secret: "x", label: "L", comment: "C",
                                           synchronizable: false, requireUserPresence: true))
            let bob = try #require(store.write(service: "svc", account: "bob"))
            #expect(bob.synchronizable && !bob.requireUserPresence && bob.label == nil)
        }

        @Test("set throws EINVALIDARG for bad arguments", arguments: [
            "hs.keychain.set('', 'alice', 'x')",
            "hs.keychain.set('svc', '', 'x')",
            "hs.keychain.set('svc')",
            "hs.keychain.set('svc', 'alice')",
            "hs.keychain.set('svc', 'alice', null)",
            "hs.keychain.set('svc', 'alice', 42)",
            "hs.keychain.set(null, 'alice', 'x')",
            "hs.keychain.set('svc', 'alice', 'x', [1])",
            "hs.keychain.set('svc', 'alice', 'x', { lable: 'typo' })",
            "hs.keychain.set('svc', 'alice', 'x', { label: 42 })",
            "hs.keychain.set('svc', 'alice', 'x', { synchronizable: 1 })",
            "hs.keychain.set('svc', 'alice', 'x', { synchronizable: true, requireUserPresence: true })",
        ])
        func testSetInvalid(script: String) {
            let harness = makeHarness()
            harness.eval("var err; try { \(script) } catch (e) { err = e }")
            #expect(harness.evalString("err && err.code") == "EINVALIDARG")
            #expect(store.state.withLock { $0.items.isEmpty })
        }

        @Test("set throws for options that aren't an object")
        func testSetStringOptions() {
            let harness = makeHarness()
            // JavaScriptCore refuses to bridge a string to a dictionary, so it throws a TypeError
            // of its own before set() runs
            harness.eval("var err; try { hs.keychain.set('svc', 'alice', 'x', 'not options') } catch (e) { err = e }")
            #expect(harness.evalBool("err instanceof Error") == true)
            #expect(store.state.withLock { $0.items.isEmpty })
        }

        @Test("set without a secret leaves the stored secret alone")
        func testSetMissingSecretKeepsSecret() async {
            let harness = makeHarness()
            harness.eval("hs.keychain.set('svc', 'alice', 'original')")
            harness.eval("var err; try { hs.keychain.set('svc', 'alice') } catch (e) { err = e }")
            #expect(harness.evalString("err.code") == "EINVALIDARG")
            #expect(store.write(service: "svc", account: "alice")?.secret == "original")
        }

        @Test("strings that JSExport would confuse with null or undefined are kept as they are")
        func testLiteralNullAndUndefinedStrings() async {
            let harness = makeHarness()
            harness.eval("""
                hs.keychain.set('null', 'undefined', 'a')
                hs.keychain.set('other', 'bob', 'b')
                """)
            #expect(!harness.hasException)
            #expect(harness.evalString("hs.keychain.items('null').map(i => i.account).join(',')") == "undefined")
            #expect(harness.evalInt("hs.keychain.items(null).length") == 2)
            #expect(harness.evalInt("hs.keychain.items(undefined).length") == 2)
            #expect(await settle(harness, "hs.keychain.get('null', 'undefined')"))
            #expect(harness.evalString("__value") == "a")
            #expect(harness.evalBool("hs.keychain.remove('null', 'undefined')") == true)
        }

        @Test("get rejects a reason that isn't a string")
        func testGetBadReason() async {
            let harness = makeHarness()
            #expect(await settle(harness, "hs.keychain.get('svc', 'alice', 5)"))
            #expect(harness.evalString("__error.code") == "EINVALIDARG")
        }

        @Test("shutdown cancels a read that's waiting to authenticate, without settling its promise")
        func testShutdownCancelsPendingRead() async {
            store.state.withLock { $0.readsWaitForCancellation = true }
            let module = HSKeychainModule(engineID: UUID(), store: store)
            let harness = JSTestHarness()
            harness.loadModule(module, as: "keychain")
            harness.eval("""
                var __settled = false;
                hs.keychain.get('svc', 'alice').then(() => { __settled = true }, () => { __settled = true });
                """)
            #expect(await harness.waitForAsync(timeout: 2) { store.state.withLock { $0.readsStarted } == 1 })
            #expect(module.pendingReadCount == 1)

            module.shutdown()
            #expect(module.pendingReadCount == 0)
            // The read ends (with ECANCELED) once cancelled, but its promise must stay unsettled
            _ = await harness.waitForAsync(timeout: 0.3) { false }
            #expect(harness.evalBool("__settled") == false)
        }

        @Test("set throws the store's error")
        func testSetFailure() {
            store.state.withLock { $0.failure = KeychainError(status: errSecInteractionNotAllowed) }
            let harness = makeHarness()
            harness.eval("var err; try { hs.keychain.set('svc', 'alice', 'x') } catch (e) { err = e }")
            #expect(harness.evalString("err.code") == "EINTERACTION")
            #expect(harness.evalInt("err.status") == Int(errSecInteractionNotAllowed))
        }

        @Test("remove reports whether there was a secret")
        func testRemove() async {
            let harness = makeHarness()
            harness.eval("hs.keychain.set('svc', 'alice', 'x')")
            #expect(harness.evalBool("hs.keychain.remove('svc', 'alice')") == true)
            #expect(harness.evalBool("hs.keychain.remove('svc', 'alice')") == false)
            #expect(await settle(harness, "hs.keychain.get('svc', 'alice')"))
            #expect(harness.evalBool("__value === null") == true)
        }

        @Test("items lists secrets without their values, optionally for one service")
        func testItems() {
            let harness = makeHarness()
            harness.eval("""
                hs.keychain.set('b', 'bob', 'secret-1', { label: 'Bob', comment: 'note' })
                hs.keychain.set('a', 'zed', 'secret-2')
                hs.keychain.set('a', 'amy', 'secret-3', { synchronizable: true })
                var all = hs.keychain.items()
                var onlyA = hs.keychain.items('a')
                """)
            #expect(!harness.hasException)
            #expect(harness.evalString("all.map(i => i.service + '/' + i.account).join(',')") == "a/amy,a/zed,b/bob")
            #expect(harness.evalString("onlyA.map(i => i.account).join(',')") == "amy,zed")
            #expect(harness.evalBool("JSON.stringify(all).includes('secret-')") == false)
            #expect(harness.evalString("all[2].label") == "Bob")
            #expect(harness.evalString("all[2].comment") == "note")
            #expect(harness.evalBool("all[2].created instanceof Date") == true)
            #expect(harness.evalBool("all[0].synchronizable") == true)
            #expect(harness.evalBool("all[1].synchronizable") == false)
            #expect(harness.evalBool("all[1].label === undefined") == true)
        }

        @Test("items rejects an empty service")
        func testItemsEmptyService() {
            let harness = makeHarness()
            harness.eval("var err; try { hs.keychain.items('') } catch (e) { err = e }")
            #expect(harness.evalString("err.code") == "EINVALIDARG")
        }

        @Test("without a keychain access group, everything fails with ENOENTITLEMENT")
        func testUnavailable() async throws {
            let harness = JSTestHarness()
            harness.loadModule(HSKeychainModule(engineID: UUID(), store: SecurityKeychainStore(accessGroup: nil)),
                               as: "keychain")
            let p12 = try writeServerPKCS12()
            defer { try? FileManager.default.removeItem(at: p12) }
            for script in ["hs.keychain.set('svc', 'a', 'x')", "hs.keychain.remove('svc', 'a')", "hs.keychain.items()",
                           "hs.keychain.importIdentity('n', '\(p12.path)', 'hammerspoon')",
                           "hs.keychain.removeCertificate('n')", "hs.keychain.certificates()"] {
                harness.eval("var err = undefined; try { \(script) } catch (e) { err = e }")
                #expect(harness.evalString("err && err.code") == "ENOENTITLEMENT", "\(script)")
            }
            #expect(await settle(harness, "hs.keychain.get('svc', 'a')"))
            #expect(harness.evalString("__error.code") == "ENOENTITLEMENT")
        }
    }

    // MARK: - Certificates, against a fake store

    @Suite("hs.keychain certificates")
    struct HSKeychainCertificateTests {
        let store = MockKeychainStore()

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSKeychainModule(engineID: UUID(), store: store), as: "keychain")
            return harness
        }

        @Test("importIdentity stores the file's contents and passphrase under the name")
        func testImportIdentity() throws {
            let p12 = try writeServerPKCS12()
            defer { try? FileManager.default.removeItem(at: p12) }
            let harness = makeHarness()
            harness.eval("hs.keychain.importIdentity('server', '\(p12.path)', 'hammerspoon')")
            harness.eval("hs.keychain.importIdentity('no passphrase', '\(p12.path)')")
            #expect(!harness.hasException)
            let data = try Data(contentsOf: p12)
            #expect(store.storedCertificates(named: "server") == .identity(pkcs12: data, passphrase: "hammerspoon"))
            #expect(store.storedCertificates(named: "no passphrase") == .identity(pkcs12: data, passphrase: ""))
        }

        @Test("importCertificate stores every certificate in a PEM file")
        func testImportCertificatePEM() throws {
            let pem = try writeServerCertificatePEM()
            defer { try? FileManager.default.removeItem(at: pem) }
            let text = try String(contentsOf: pem, encoding: .utf8)
            let twoCertificates = FileManager.default.temporaryDirectory.appendingPathComponent("hs2-\(UUID().uuidString).pem")
            try Data((text + text).utf8).write(to: twoCertificates)
            defer { try? FileManager.default.removeItem(at: twoCertificates) }

            let harness = makeHarness()
            harness.eval("hs.keychain.importCertificate('one', '\(pem.path)')")
            harness.eval("hs.keychain.importCertificate('two', '\(twoCertificates.path)')")
            #expect(!harness.hasException)
            guard case .certificates(let one) = store.storedCertificates(named: "one"),
                  case .certificates(let two) = store.storedCertificates(named: "two") else {
                Issue.record("certificates weren't stored")
                return
            }
            #expect(one.count == 1)
            #expect(two == one + one)
            #expect(SecCertificateCreateWithData(nil, one[0] as CFData) != nil)
        }

        @Test("importCertificate stores a DER file")
        func testImportCertificateDER() throws {
            let pem = try writeServerCertificatePEM()
            defer { try? FileManager.default.removeItem(at: pem) }
            let der = try #require(CertificateFiles.derCertificates(in: try Data(contentsOf: pem))?.first)
            let derFile = FileManager.default.temporaryDirectory.appendingPathComponent("hs2-\(UUID().uuidString).der")
            try der.write(to: derFile)
            defer { try? FileManager.default.removeItem(at: derFile) }

            let harness = makeHarness()
            harness.eval("hs.keychain.importCertificate('der', '\(derFile.path)')")
            #expect(!harness.hasException)
            #expect(store.storedCertificates(named: "der") == .certificates([der]))
        }

        @Test("bad arguments throw", arguments: [
            ("hs.keychain.importIdentity('', '/tmp/x.p12')", "EINVALIDARG"),
            ("hs.keychain.importIdentity(42, '/tmp/x.p12')", "EINVALIDARG"),
            ("hs.keychain.importIdentity('n')", "EINVALIDARG"),
            ("hs.keychain.importIdentity('n', '/nonexistent/x.p12')", "ENOENT"),
            ("hs.keychain.importIdentity('n', '/tmp', 7)", "EINVALIDARG"),
            ("hs.keychain.importCertificate('n', '/nonexistent/ca.pem')", "ENOENT"),
            ("hs.keychain.importCertificate('', '/tmp/ca.pem')", "EINVALIDARG"),
            ("hs.keychain.removeCertificate('')", "EINVALIDARG"),
            ("hs.keychain.removeCertificate()", "EINVALIDARG"),
        ])
        func testInvalidArguments(script: String, code: String) {
            let harness = makeHarness()
            harness.eval("var err; try { \(script) } catch (e) { err = e }")
            #expect(harness.evalString("err && err.code") == code)
            #expect(harness.evalString("err.message")?.hasPrefix("hs.keychain.") == true)
            #expect(store.state.withLock { $0.certificates.isEmpty })
        }

        @Test("importCertificate rejects a file that isn't certificates")
        func testNotCertificates() throws {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("hs2-\(UUID().uuidString).pem")
            try Data("not a certificate".utf8).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            let harness = makeHarness()
            harness.eval("var err; try { hs.keychain.importCertificate('n', '\(file.path)') } catch (e) { err = e }")
            #expect(harness.evalString("err.code") == "EINVALIDARG")
        }

        @Test("certificates lists, and removeCertificate removes, stored certificates")
        func testListAndRemove() throws {
            let p12 = try writeServerPKCS12()
            let pem = try writeServerCertificatePEM()
            defer {
                try? FileManager.default.removeItem(at: p12)
                try? FileManager.default.removeItem(at: pem)
            }
            let harness = makeHarness()
            harness.eval("""
                hs.keychain.importIdentity('server', '\(p12.path)', 'hammerspoon')
                hs.keychain.importCertificate('ca', '\(pem.path)')
                var certs = hs.keychain.certificates()
                """)
            #expect(!harness.hasException)
            #expect(harness.evalString("certs.map(c => c.name + ':' + c.hasPrivateKey).join(',')") == "ca:false,server:true")
            #expect(harness.evalString("certs[1].subject") == "identity")
            #expect(harness.evalBool("certs[1].expires instanceof Date") == true)
            #expect(harness.evalBool("certs[0].subject === undefined") == true)

            #expect(harness.evalBool("hs.keychain.removeCertificate('server')") == true)
            #expect(harness.evalBool("hs.keychain.removeCertificate('server')") == false)
            #expect(harness.evalString("hs.keychain.certificates().map(c => c.name).join(',')") == "ca")
        }

        @Test("store errors are thrown with their code")
        func testStoreError() throws {
            store.state.withLock { $0.failure = KeychainError(code: "EEXIST", message: "already stored", status: errSecDuplicateItem) }
            let pem = try writeServerCertificatePEM()
            defer { try? FileManager.default.removeItem(at: pem) }
            let harness = makeHarness()
            harness.eval("var err; try { hs.keychain.importCertificate('ca', '\(pem.path)') } catch (e) { err = e }")
            #expect(harness.evalString("err.code") == "EEXIST")
            #expect(harness.evalInt("err.status") == Int(errSecDuplicateItem))
        }
    }

    // MARK: - Reading certificate files

    @Suite("Certificate files")
    struct CertificateFileTests {
        @Test("a PKCS#12 archive with the wrong passphrase, or that isn't one, is rejected")
        func testBadPKCS12() throws {
            let p12 = try writeServerPKCS12()
            defer { try? FileManager.default.removeItem(at: p12) }
            let data = try Data(contentsOf: p12)
            #expect(throws: KeychainError.invalidArgument("the passphrase is wrong")) {
                try CertificateFiles.identity(pkcs12: data, passphrase: "wrong")
            }
            #expect((try? CertificateFiles.identity(pkcs12: Data("nope".utf8), passphrase: "")) == nil)
            #expect((try? CertificateFiles.identity(pkcs12: data, passphrase: "hammerspoon")) != nil)
        }

        @Test("PEM and DER certificates are recognised, and anything else isn't")
        func testDERCertificates() throws {
            let file = try writeServerCertificatePEM()
            defer { try? FileManager.default.removeItem(at: file) }
            let der = try #require(CertificateFiles.derCertificates(in: try Data(contentsOf: file)))
            #expect(der.count == 1)
            #expect(CertificateFiles.derCertificates(in: der[0]) == der)
            #expect(CertificateFiles.derCertificates(in: Data("-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----".utf8)) == nil)
            #expect(CertificateFiles.derCertificates(in: Data()) == nil)
            // One block that isn't Base64 invalidates the whole file, rather than being left out
            let pem = try String(contentsOf: file, encoding: .utf8)
            #expect(CertificateFiles.derCertificates(in: Data((pem + "-----BEGIN CERTIFICATE-----\nAAAAA\n-----END CERTIFICATE-----\n").utf8)) == nil)
        }

        @Test("an HTTP server whose TLS identity can't be loaded doesn't start without encryption", arguments: [
            "setTLSFromKeychain('hs.keychain test identity that does not exist')",
            "setTLSFromPKCS12('/nonexistent/server.p12', 'x')",
        ])
        func testHTTPServerWithoutIdentity(setter: String) {
            let harness = JSTestHarness()
            harness.loadModule(HSHTTPServerModule.self, as: "httpserver")
            harness.eval("var server = hs.httpserver.create().setPort(0).\(setter).start()")
            #expect(!harness.hasException)
            #expect(harness.evalInt("server.getPort()") == 0)
            #expect(harness.evalString("String(server)")?.contains("stopped") == true)
        }
    }

    // MARK: - The real keychain

    /// Uses a unique service per test, and removes it afterwards. Nothing here reads a secret
    /// stored with requireUserPresence, which would show an authentication prompt.
    @Suite("hs.keychain real keychain", .serialized,
           .enabled(if: hasKeychainEntitlement(), "This build isn't signed with a keychain access group"))
    struct HSKeychainRealTests {
        let service = "net.tenshu.Hammerspoon-2.tests.\(UUID().uuidString)"

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSKeychainModule.self, as: "keychain")
            harness.eval("var svc = '\(service)'")
            return harness
        }

        /// Removes every item the test stored. items() can't see the ones that require user
        /// presence, so the test names those.
        private func cleanUp(accounts: [String] = []) {
            let store = SecurityKeychainStore()
            let listed = ((try? store.items(service: service)) ?? []).map(\.account)
            for account in listed + accounts {
                _ = try? store.remove(service: service, account: account)
            }
        }

        @Test("set, get, replace, list and remove a secret")
        func testRoundTrip() async {
            defer { cleanUp() }
            let harness = makeHarness()
            #expect(harness.evalBool("hs.keychain.isAvailable") == true)

            harness.eval("hs.keychain.set(svc, 'alice', 'one', { label: 'Test item', comment: 'from a test' })")
            #expect(!harness.hasException)
            #expect(await settle(harness, "hs.keychain.get(svc, 'alice')"))
            #expect(harness.evalString("__value") == "one")

            harness.eval("hs.keychain.set(svc, 'alice', 'two ✓')")
            #expect(await settle(harness, "hs.keychain.get(svc, 'alice')"))
            #expect(harness.evalString("__value") == "two ✓")

            harness.eval("var items = hs.keychain.items(svc)")
            #expect(harness.evalInt("items.length") == 1)
            #expect(harness.evalString("items[0].account") == "alice")
            // Replacing a secret replaces its attributes too
            #expect(harness.evalBool("items[0].label === undefined") == true)
            #expect(harness.evalBool("items[0].modified instanceof Date") == true)

            #expect(harness.evalBool("hs.keychain.remove(svc, 'alice')") == true)
            #expect(harness.evalBool("hs.keychain.remove(svc, 'alice')") == false)
            #expect(await settle(harness, "hs.keychain.get(svc, 'alice')"))
            #expect(harness.evalBool("__value === null") == true)
        }

        @Test("a secret that requires user presence is replaced, left out of items() and removed without a prompt")
        func testUserPresenceItem() {
            defer { cleanUp(accounts: ["bob"]) }
            let harness = makeHarness()
            harness.eval("""
                hs.keychain.set(svc, 'alice', 'plain')
                hs.keychain.set(svc, 'bob', 'guarded', { requireUserPresence: true })
                hs.keychain.set(svc, 'bob', 'guarded again', { requireUserPresence: true })
                """)
            #expect(!harness.hasException)
            // macOS won't reveal anything about it without authenticating, so it isn't listed
            #expect(harness.evalString("hs.keychain.items(svc).map(i => i.account).join(',')") == "alice")
            #expect(harness.evalBool("hs.keychain.remove(svc, 'bob')") == true)
            #expect(harness.evalBool("hs.keychain.remove(svc, 'bob')") == false)
        }

        @Test("replacing a secret updates it in place, and can add or remove user presence")
        func testReplaceInPlaceAndChangeProtection() async {
            defer { cleanUp(accounts: ["carol"]) }
            let harness = makeHarness()
            harness.eval("hs.keychain.set(svc, 'carol', 'one', { label: 'L' })")
            let created = harness.evalDouble("hs.keychain.items(svc)[0].created.getTime()")
            // Creation dates have one-second resolution
            _ = await harness.waitForAsync(timeout: 1.1) { false }

            harness.eval("hs.keychain.set(svc, 'carol', 'two')")
            #expect(!harness.hasException)
            // Updated, not deleted and re-added
            #expect(harness.evalDouble("hs.keychain.items(svc)[0].created.getTime()") == created)
            #expect(harness.evalBool("hs.keychain.items(svc)[0].label === undefined") == true)
            #expect(await settle(harness, "hs.keychain.get(svc, 'carol')"))
            #expect(harness.evalString("__value") == "two")

            // Now protected, so it disappears from items()
            harness.eval("hs.keychain.set(svc, 'carol', 'three', { requireUserPresence: true })")
            #expect(!harness.hasException)
            #expect(harness.evalInt("hs.keychain.items(svc).length") == 0)

            // And unprotected again, readable without a prompt
            harness.eval("hs.keychain.set(svc, 'carol', 'four')")
            #expect(!harness.hasException)
            #expect(harness.evalInt("hs.keychain.items(svc).length") == 1)
            #expect(await settle(harness, "hs.keychain.get(svc, 'carol')"))
            #expect(harness.evalString("__value") == "four")
        }

        // MARK: Certificates

        /// Imports the test identity under a unique name, removing it when `body` is done
        private func withImportedIdentity(_ body: (JSTestHarness, String) async throws -> Void) async throws {
            let name = "\(service) identity"
            let p12 = try writeServerPKCS12()
            defer {
                try? FileManager.default.removeItem(at: p12)
                _ = try? SecurityKeychainStore().removeCertificates(name: name)
            }
            let harness = makeHarness()
            harness.eval("hs.keychain.importIdentity('\(name)', '\(p12.path)', 'hammerspoon')")
            #expect(!harness.hasException)
            try await body(harness, name)
        }

        @Test("an identity is imported, listed, found by name, replaced, refused under a second name and removed")
        func testIdentity() async throws {
            try await withImportedIdentity { harness, name in
                harness.eval("var certs = hs.keychain.certificates().filter(c => c.name === '\(name)')")
                #expect(harness.evalInt("certs.length") == 1)
                #expect(harness.evalString("certs[0].subject") == "hs-socket-test")
                #expect(harness.evalBool("certs[0].hasPrivateKey") == true)
                #expect(harness.evalBool("certs[0].expires.getFullYear() >= 2126") == true)
                #expect((try? KeychainCertificates.identity(named: name)) != nil)

                // Importing it again under the same name replaces it
                let p12 = try writeServerPKCS12()
                defer { try? FileManager.default.removeItem(at: p12) }
                harness.eval("hs.keychain.importIdentity('\(name)', '\(p12.path)', 'hammerspoon')")
                #expect(!harness.hasException)
                #expect(harness.evalInt("hs.keychain.certificates().filter(c => c.name === '\(name)').length") == 1)

                // But not under another name
                harness.eval("var err; try { hs.keychain.importIdentity('\(name) 2', '\(p12.path)', 'hammerspoon') } catch (e) { err = e }")
                #expect(harness.evalString("err && err.code") == "EEXIST")
                #expect(harness.evalInt("hs.keychain.certificates().filter(c => c.name.startsWith('\(name)')).length") == 1)
                #expect((try? KeychainCertificates.identity(named: name)) != nil)

                // A failed import leaves what's already stored under its name alone
                let other = try writeServerPKCS12(undefinedPassphrasePKCS12Base64)
                let otherName = "\(name) other"
                defer {
                    try? FileManager.default.removeItem(at: other)
                    _ = try? SecurityKeychainStore().removeCertificates(name: otherName)
                }
                harness.eval("hs.keychain.importIdentity('\(otherName)', '\(other.path)', 'undefined')")
                #expect(!harness.hasException)
                harness.eval("err = undefined; try { hs.keychain.importIdentity('\(otherName)', '\(p12.path)', 'hammerspoon') } catch (e) { err = e }")
                #expect(harness.evalString("err && err.code") == "EEXIST")
                #expect(harness.evalBool("err.message.includes('\(name)')") == true)
                #expect(harness.evalString("hs.keychain.certificates().filter(c => c.name === '\(otherName)').map(c => c.hasPrivateKey).join()") == "true")
                #expect((try? KeychainCertificates.identity(named: otherName)) != nil)

                // A different identity replaces the one stored under a name, certificate and key alike
                #expect(harness.evalBool("hs.keychain.removeCertificate('\(otherName)')") == true)
                harness.eval("hs.keychain.importIdentity('\(name)', '\(other.path)', 'undefined')")
                #expect(!harness.hasException)
                #expect(harness.evalString("hs.keychain.certificates().filter(c => c.name.startsWith('\(name)')).map(c => c.name + ':' + c.hasPrivateKey).join()") == "\(name):true")
                // The replaced identity is entirely gone, so it can be stored under another name
                harness.eval("hs.keychain.importIdentity('\(otherName)', '\(p12.path)', 'hammerspoon')")
                #expect(!harness.hasException)

                #expect(harness.evalBool("hs.keychain.removeCertificate('\(name)')") == true)
                #expect(harness.evalBool("hs.keychain.removeCertificate('\(name)')") == false)
                #expect((try? SecurityKeychainStore().identity(named: name)) == .some(nil))
            }
        }

        @Test("a certificate is imported without a private key, and found by name")
        func testCertificate() throws {
            let name = "\(service) CA"
            let pem = try writeServerCertificatePEM()
            defer {
                try? FileManager.default.removeItem(at: pem)
                _ = try? SecurityKeychainStore().removeCertificates(name: name)
            }
            let harness = makeHarness()
            harness.eval("hs.keychain.importCertificate('\(name)', '\(pem.path)')")
            #expect(!harness.hasException)
            harness.eval("var certs = hs.keychain.certificates().filter(c => c.name === '\(name)')")
            #expect(harness.evalInt("certs.length") == 1)
            #expect(harness.evalBool("certs[0].hasPrivateKey") == false)
            #expect((try? KeychainCertificates.certificates(named: name))?.count == 1)
            #expect((try? SecurityKeychainStore().identity(named: name)) == .some(nil))
        }

        @Test("hs.socket and hs.httpserver serve TLS with an identity from hs.keychain")
        func testServers() async throws {
            try await withImportedIdentity { harness, name in
                harness.loadModule(HSSocketModule.self, as: "socket")
                harness.loadModule(HSHTTPServerModule.self, as: "httpserver")
                harness.eval("""
                    var socketServer = hs.socket.create().setCallback((event, sock, data) => {
                        if (event === "connection") data.readUntil("\\n");
                        if (event === "data") sock.write("echo:" + hs.socket.decodeText(data));
                    }).enableServerTLSFromKeychain('\(name)').listen(0);
                    var httpServer = hs.httpserver.create().setPort(0).setTLSFromKeychain('\(name)')
                        .setCallback(() => ({ status: 200, body: "hello", headers: {} })).start();
                    """)
                #expect(await harness.waitForAsync(timeout: 2) {
                    harness.evalInt("socketServer.localPort") ?? 0 > 0 && harness.evalInt("httpServer.getPort()") ?? 0 > 0
                })
                let socketPort = try #require(harness.evalInt("socketServer.localPort"))
                let httpPort = try #require(harness.evalInt("httpServer.getPort()"))

                harness.eval("""
                    var replies = {};
                    function connect(label, port, request) {
                        return hs.socket.create().setCallback((event, sock, data) => {
                            if (event === "connected") sock.write(request).readBytes(5);
                            if (event === "data") replies[label] = hs.socket.decodeText(data);
                            if (event === "error") replies[label] = "error:" + data;
                        }).enableTLS("hs-socket-test", true).connect("127.0.0.1", port);
                    }
                    var socketClient = connect("socket", \(socketPort), "hi\\n");
                    var httpClient = connect("http", \(httpPort), "GET / HTTP/1.0\\r\\n\\r\\n");
                    """)
                #expect(await harness.waitForAsync(timeout: 5) { harness.evalInt("Object.keys(replies).length") == 2 })
                #expect(harness.evalString("replies.socket") == "echo:")
                #expect(harness.evalString("replies.http") == "HTTP/")
                harness.eval("socketServer.disconnect(); httpServer.stop()")
                #expect(!harness.hasException)
            }
        }

        @Test("hs.mqtt uses certificates and identities from hs.keychain")
        func testMQTT() async throws {
            try await withImportedIdentity { harness, name in
                harness.loadModule(HSMQTTModule.self, as: "mqtt")
                harness.eval("""
                    var client = hs.mqtt.create('mqtts://broker.local', {
                        caCertificate: 'keychain:\(name)', clientCertificate: 'keychain:\(name)'
                    })
                    """)
                #expect(harness.evalBool("client !== null") == true)
                #expect(!harness.hasException)
            }
        }
    }
}
