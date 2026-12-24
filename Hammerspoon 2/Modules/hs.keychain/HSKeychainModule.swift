//
//  HSKeychainModule.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore

// MARK: - Declare our JavaScript API

/// Store small secrets, such as passwords, API tokens and TOTP seeds, in the macOS keychain,
/// so they don't have to live in your config files.
///
/// Each secret is identified by a `service` and an `account`, both strings of your choosing.
/// A good convention is to use a host name or a Spoon's name as the service, and a user name
/// as the account.
///
/// Secrets are kept in Hammerspoon 2's own part of the keychain (its keychain access group).
/// Other apps can't read, list or even see them, and Hammerspoon 2 can't see any other app's
/// items, such as the passwords saved in the Passwords app. Bear in mind that any code running
/// in Hammerspoon 2, including every Spoon you load, can read every secret stored here, unless
/// it's stored with `requireUserPresence`.
///
/// Secrets can be read while the screen is locked, once you've logged in, so timers and
/// watchers can use them. Reading a secret is asynchronous, because macOS may need to ask you
/// to authenticate first.
///
/// Errors are thrown (or rejected, for `get()`) as `Error`s with a `code` property:
///
/// | Code | Meaning |
/// |------|---------|
/// | `EINVALIDARG` | An argument or option is missing or malformed |
/// | `ENOENTITLEMENT` | This copy of Hammerspoon 2 can't use the keychain, see `isAvailable` |
/// | `ECANCELED` | You cancelled the authentication prompt |
/// | `EAUTH` | Authentication failed |
/// | `EINTERACTION` | The keychain needed to ask you something, but couldn't |
/// | `EUNAVAILABLE` | The keychain isn't available, e.g. before you've logged in |
/// | `ENOENT` | A file to import can't be read |
/// | `EEXIST` | A certificate or private key to import is already stored under another name |
/// | `EKEYCHAIN` | Any other keychain error. The message includes its `OSStatus`, which is also in the `status` property |
///
/// ## Quick start
///
/// Store a secret once, from the Console:
///
/// ```js
/// hs.keychain.set("api.example.com", "me", "my-api-token")
/// ```
///
/// Then use it in your config:
///
/// ```js
/// hs.keychain.get("api.example.com", "me").then(token => {
///     return fetch("https://api.example.com/things", {
///         headers: { Authorization: `Bearer ${token}` }
///     })
/// }).then(response => response.json())
///   .then(things => console.log(`${things.length} things`))
///   .catch(err => console.error(err.message))
/// ```
///
/// ## HTTP basic authentication
///
/// ```js
/// const user = "me"
/// hs.keychain.get("intranet.example.com", user).then(password => {
///     return fetch("https://intranet.example.com/status", {
///         headers: { Authorization: "Basic " + hs.hashing.base64Encode(`${user}:${password}`) }
///     })
/// }).then(response => console.log(`Status: ${response.status}`))
///   .catch(err => console.error(err.message))
/// ```
///
/// ## Certificates
///
/// Certificates, and certificates with their private keys (identities), can be stored under a
/// name of your choosing, and then used by name for TLS, so neither the certificate files nor
/// their passphrases have to stay on disk or in your config:
///
/// - `hs.httpserver`'s `setTLSFromKeychain(name)` and `hs.socket`'s
///   `enableServerTLSFromKeychain(name)` serve TLS with an identity
/// - `hs.mqtt`'s `caCertificate: "keychain:<name>"` option trusts certificates, and its
///   `clientCertificate: "keychain:<name>"` option identifies the client with an identity
///
/// Those look for a certificate stored here first, then for one in your login keychain.
///
/// ```js
/// // Once, from the Console:
/// hs.keychain.importIdentity("my server", "~/Downloads/server.p12", "the passphrase")
///
/// // Then in your config:
/// const server = hs.httpserver.create().setPort(8443).setTLSFromKeychain("my server")
/// ```
@objc protocol HSKeychainModuleAPI: JSExport {
    /// Whether this copy of Hammerspoon 2 can use the keychain. Copies built without code
    /// signing (such as development builds made with signing turned off) can't, and every
    /// other function then throws an `ENOENTITLEMENT` error.
    /// - Example:
    /// ```js
    /// if (!hs.keychain.isAvailable) {
    ///     console.error("The keychain isn't available")
    /// }
    /// ```
    @objc var isAvailable: Bool { get }

    /// Store a secret, replacing any secret already stored for the same service and account.
    /// - Parameter service: What the secret is for, such as a host name or a Spoon's name. Can't be empty.
    /// - Parameter account: Whose secret it is, such as a user name. Can't be empty.
    /// - Parameter secret: The secret itself
    /// - Parameter options?: How to store the secret
    ///   - label?: {string} A name for the secret, shown by `items()`
    ///   - comment?: {string} A note about the secret, shown by `items()`
    ///   - requireUserPresence?: {boolean} Ask you to authenticate (with Touch ID, an Apple
    ///     Watch, or your password) each time the secret is read. Such secrets aren't listed by
    ///     `items()`, but can be replaced and removed without authenticating. Defaults to false.
    ///   - synchronizable?: {boolean} Sync the secret to your other Macs through iCloud
    ///     Keychain. Defaults to false. Can't be combined with `requireUserPresence`.
    /// - Throws: true
    /// - Example:
    /// ```js
    /// try {
    ///     hs.keychain.set("TOTP", "github", "JBSWY3DPEHPK3PXP", { label: "GitHub 2FA seed" })
    ///     hs.keychain.set("bank.example.com", "me", "hunter2", { requireUserPresence: true })
    /// } catch (err) {
    ///     console.error(err.message)
    /// }
    /// ```
    @objc func set(_ service: String, _ account: String, _ secret: String, _ options: [String: Any]?)

    /// Read a secret. If it was stored with `requireUserPresence`, macOS asks you to
    /// authenticate first, and the Promise settles once you have.
    /// - Parameter service: The service the secret was stored with
    /// - Parameter account: The account the secret was stored with
    /// - Parameter reason?: Why the secret is needed, shown in the authentication prompt, as in
    ///   "Hammerspoon 2 is trying to *reason*"
    /// - Returns: {Promise<string|null>} A Promise that resolves to the secret, or null if
    ///   there's no secret for that service and account, and rejects with an `Error` if it
    ///   can't be read (e.g. with code `ECANCELED` if you cancel the authentication prompt)
    /// - Example:
    /// ```js
    /// hs.keychain.get("TOTP", "github", "show your GitHub code")
    ///     .then(seed => {
    ///         if (seed === null) console.log("No seed stored")
    ///         else console.log(`The seed is ${seed.length} characters long`)
    ///     })
    ///     .catch(err => console.error(err.message))
    /// ```
    @objc func get(_ service: String, _ account: String, _ reason: JSOptionalString) -> JSPromise?

    /// Remove a secret
    /// - Parameter service: The service the secret was stored with
    /// - Parameter account: The account the secret was stored with
    /// - Returns: true if the secret was removed, false if there was no such secret
    /// - Throws: true
    /// - Example:
    /// ```js
    /// try {
    ///     if (!hs.keychain.remove("TOTP", "github")) console.log("There was no such secret")
    /// } catch (err) {
    ///     console.error(err.message)
    /// }
    /// ```
    @objc func remove(_ service: String, _ account: String) -> Bool

    /// List the stored secrets, without the secrets themselves. Secrets stored with
    /// `requireUserPresence` aren't listed, because macOS won't reveal anything about them,
    /// not even that they exist, until you authenticate, and listing never asks you to.
    /// - Parameter service?: Only list the secrets for this service. Lists every secret if omitted.
    /// - Returns: {Array<{service: string, account: string, label?: string, comment?: string, created?: Date, modified?: Date, synchronizable: boolean}>}
    ///   The stored secrets, sorted by service and then account
    /// - Throws: true
    /// - Example:
    /// ```js
    /// try {
    ///     const accounts = hs.keychain.items("TOTP").map(item => item.account)
    ///     console.log(`TOTP seeds are stored for: ${accounts.join(", ")}`)
    /// } catch (err) {
    ///     console.error(err.message)
    /// }
    /// ```
    @objc func items(_ service: JSOptionalString) -> [[String: Any]]

    /// Store a certificate and its private key (an identity) from a PKCS#12 (`.p12`) file,
    /// replacing any certificates already stored under the same name. Once stored, the private key
    /// can be used for TLS, but can't be read back out. The file can be deleted afterwards.
    ///
    /// A PKCS#12 file can be exported from Keychain Access, or made from a certificate and key
    /// with `openssl pkcs12 -export -in cert.pem -inkey key.pem -out identity.p12`.
    /// - Parameter name: The name to store it under, which is how other modules find it. Can't be empty.
    /// - Parameter path: The path of the PKCS#12 file
    /// - Parameter passphrase?: The file's passphrase, if it has one
    /// - Throws: true
    /// - Example:
    /// ```js
    /// try {
    ///     hs.keychain.importIdentity("my server", "~/Downloads/server.p12", "the passphrase")
    /// } catch (err) {
    ///     console.error(err.message)
    /// }
    /// ```
    @objc func importIdentity(_ name: String, _ path: String, _ passphrase: JSOptionalString)

    /// Store the certificates in a PEM or DER file, such as a private certificate authority's, so
    /// other modules can trust them, replacing any certificates already stored under the same name.
    /// A PEM file may hold several certificates, which are all stored under the name.
    /// - Parameter name: The name to store them under, which is how other modules find them. Can't be empty.
    /// - Parameter path: The path of the PEM or DER file
    /// - Throws: true
    /// - Example:
    /// ```js
    /// try {
    ///     hs.keychain.importCertificate("home CA", "~/Downloads/ca.pem")
    /// } catch (err) {
    ///     console.error(err.message)
    /// }
    /// ```
    @objc func importCertificate(_ name: String, _ path: String)

    /// Remove the certificates, and any private key, stored under a name
    /// - Parameter name: The name they were stored under
    /// - Returns: true if they were removed, false if nothing was stored under that name
    /// - Throws: true
    /// - Example:
    /// ```js
    /// try {
    ///     if (!hs.keychain.removeCertificate("my server")) console.log("There was no such certificate")
    /// } catch (err) {
    ///     console.error(err.message)
    /// }
    /// ```
    @objc func removeCertificate(_ name: String) -> Bool

    /// List the stored certificates
    /// - Returns: {Array<{name: string, subject?: string, expires?: Date, hasPrivateKey: boolean}>}
    ///   The stored certificates, sorted by name. `subject` is the certificate's subject, usually
    ///   its common name, and `hasPrivateKey` is true for an identity stored with `importIdentity()`.
    /// - Throws: true
    /// - Example:
    /// ```js
    /// try {
    ///     for (const cert of hs.keychain.certificates()) {
    ///         console.log(`${cert.name}: ${cert.subject}, expires ${cert.expires}`)
    ///     }
    /// } catch (err) {
    ///     console.error(err.message)
    /// }
    /// ```
    @objc func certificates() -> [[String: Any]]
}

// MARK: - Implementation

@_documentation(visibility: private)
@MainActor
@objc class HSKeychainModule: NSObject, HSModuleAPI, HSKeychainModuleAPI {
    var moduleName = "hs.keychain"
    let engineID: UUID
    private let store: any KeychainStore

    /// A get() that hasn't finished, perhaps because macOS is waiting for the user to authenticate
    private struct PendingRead {
        let holder: JSPromiseHolder
        let authentication: KeychainAuthentication
    }
    private var pendingReads: [UUID: PendingRead] = [:]

    /// Tests use this to stand in a fake store
    init(engineID: UUID, store: any KeychainStore) {
        self.engineID = engineID
        self.store = store
        super.init()
        AKGarbage("Init of \(moduleName): \(engineID)")
    }

    required convenience init(engineID: UUID) {
        self.init(engineID: engineID, store: SecurityKeychainStore())
    }

    isolated deinit {
        AKGarbage("Deinit of \(moduleName): \(engineID)")
    }

    @objc func toString() -> String {
        "<\(moduleName)\(store.isAvailable ? "" : " (unavailable)")>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    func shutdown() {
        // Dismiss any authentication prompt, and drop the old config's promises without settling
        // them, so their handlers never run after a reload
        for read in pendingReads.values {
            read.authentication.cancel()
        }
        pendingReads = [:]
    }

    /// How many get()s haven't finished. For tests.
    var pendingReadCount: Int { pendingReads.count }

    // MARK: - HSKeychainModuleAPI

    @objc var isAvailable: Bool {
        store.isAvailable
    }

    @objc func set(_ service: String, _ account: String, _ secret: String, _ options: [String: Any]?) {
        do throws(KeychainError) {
            let arguments = Arguments()
            let write = try Self.makeWrite(service: try arguments.service(at: 0),
                                           account: try arguments.account(at: 1),
                                           secret: try arguments.requiredString(at: 2, named: "secret"),
                                           options: try arguments.options(at: 3, bridged: options))
            try store.set(write)
        } catch {
            fail("set", error)
        }
    }

    @objc func get(_ service: String, _ account: String, _ reason: JSOptionalString) -> JSPromise? {
        guard let context = JSContext.current() else { return nil }
        // Read the arguments now: inside the Promise executor, they'd be the executor's own
        let request = Result { () throws(KeychainError) in
            let arguments = Arguments()
            return (service: try arguments.service(at: 0), account: try arguments.account(at: 1),
                    reason: try arguments.optionalString(at: 2, named: "reason"))
        }

        return wrapAsyncInJSPromise(in: context) { [weak self] holder in
            switch request {
            case .failure(let error):
                Self.reject(holder, "get", error)
            case .success(let request):
                self?.startRead(holder: holder, service: request.service, account: request.account,
                                reason: request.reason)
            }
        }
    }

    @objc func remove(_ service: String, _ account: String) -> Bool {
        do throws(KeychainError) {
            let arguments = Arguments()
            return try store.remove(service: try arguments.service(at: 0), account: try arguments.account(at: 1))
        } catch {
            fail("remove", error)
            return false
        }
    }

    @objc func items(_ service: JSOptionalString) -> [[String: Any]] {
        do throws(KeychainError) {
            let service = try Arguments().optionalString(at: 0, named: "service")
            if service?.isEmpty == true {
                throw .invalidArgument("service can't be empty")
            }
            return try store.items(service: service).map(\.dictionary)
        } catch {
            fail("items", error)
            return []
        }
    }

    @objc func importIdentity(_ name: String, _ path: String, _ passphrase: JSOptionalString) {
        do throws(KeychainError) {
            let arguments = Arguments()
            let name = try arguments.name(at: 0)
            let path = try arguments.requiredString(at: 1, named: "path")
            let passphrase = try arguments.optionalString(at: 2, named: "passphrase") ?? ""
            let data = try Self.readFile(path)
            try store.importIdentity(name: name, pkcs12: data, passphrase: passphrase)
        } catch {
            fail("importIdentity", error)
        }
    }

    @objc func importCertificate(_ name: String, _ path: String) {
        do throws(KeychainError) {
            let arguments = Arguments()
            let name = try arguments.name(at: 0)
            let path = try arguments.requiredString(at: 1, named: "path")
            guard let der = CertificateFiles.derCertificates(in: try Self.readFile(path)) else {
                throw .invalidArgument("\(path) isn't a PEM or DER certificate file")
            }
            try store.importCertificates(name: name, der: der)
        } catch {
            fail("importCertificate", error)
        }
    }

    @objc func removeCertificate(_ name: String) -> Bool {
        do throws(KeychainError) {
            return try store.removeCertificates(name: try Arguments().name(at: 0))
        } catch {
            fail("removeCertificate", error)
            return false
        }
    }

    @objc func certificates() -> [[String: Any]] {
        do throws(KeychainError) {
            return try store.certificates().map(\.dictionary)
        } catch {
            fail("certificates", error)
            return []
        }
    }

    private static func readFile(_ path: String) throws(KeychainError) -> Data {
        let expanded = (path as NSString).expandingTildeInPath
        do {
            return try Data(contentsOf: URL(fileURLWithPath: expanded))
        } catch {
            throw KeychainError(code: "ENOENT", message: "can't read \(path): \(error.localizedDescription)", status: nil)
        }
    }

    // MARK: - Reading

    private func startRead(holder: JSPromiseHolder, service: String, account: String, reason: String?) {
        let id = UUID()
        let authentication = KeychainAuthentication(reason: reason)
        pendingReads[id] = PendingRead(holder: holder, authentication: authentication)
        let store = store
        Task { [weak self] in
            let result = await Self.readSecret(store, service: service, account: account, authentication: authentication)
            self?.finishRead(id, result)
        }
    }

    private func finishRead(_ id: UUID, _ result: Result<String?, KeychainError>) {
        // Gone if the module was shut down meanwhile
        guard let read = pendingReads.removeValue(forKey: id) else { return }
        switch result {
        case .success(let secret):
            read.holder.resolveWith(secret ?? NSNull())
        case .failure(let error):
            Self.reject(read.holder, "get", error)
        }
    }

    /// Reads off the main thread, since macOS may block the read while it asks the user to authenticate
    @concurrent
    private nonisolated static func readSecret(_ store: any KeychainStore, service: String, account: String,
                                               authentication: KeychainAuthentication) async -> Result<String?, KeychainError> {
        Result { () throws(KeychainError) in
            try store.secret(service: service, account: account, authentication: authentication)
        }
    }

    // MARK: - Arguments

    /// The JS values the current call was made with. JSExport turns an omitted String argument
    /// into the string "undefined", null into "null", and a number into its digits, so the
    /// bridged Swift parameters can't tell those apart from real strings.
    private struct Arguments {
        let values: [JSValue] = JSContext.currentArguments() as? [JSValue] ?? []

        func isPresent(at index: Int) -> Bool {
            index < values.count && !values[index].isUndefined && !values[index].isNull
        }

        func requiredString(at index: Int, named name: String) throws(KeychainError) -> String {
            guard index < values.count, values[index].isString, let value = values[index].toString() else {
                throw .invalidArgument("\(name) must be a string")
            }
            return value
        }

        func optionalString(at index: Int, named name: String) throws(KeychainError) -> String? {
            guard isPresent(at: index) else { return nil }
            return try requiredString(at: index, named: name)
        }

        /// The options object, as JSExport bridged it, or nil if it was omitted
        func options(at index: Int, bridged: [String: Any]?) throws(KeychainError) -> [String: Any]? {
            guard isPresent(at: index) else { return nil }
            guard values[index].isObject, !values[index].isArray else {
                throw .invalidArgument("options must be an object")
            }
            return bridged ?? [:]
        }

        func service(at index: Int) throws(KeychainError) -> String {
            let service = try requiredString(at: index, named: "service")
            guard !service.isEmpty else { throw .invalidArgument("service can't be empty") }
            return service
        }

        func account(at index: Int) throws(KeychainError) -> String {
            let account = try requiredString(at: index, named: "account")
            guard !account.isEmpty else { throw .invalidArgument("account can't be empty") }
            return account
        }

        func name(at index: Int) throws(KeychainError) -> String {
            let name = try requiredString(at: index, named: "name")
            guard !name.isEmpty else { throw .invalidArgument("name can't be empty") }
            return name
        }
    }

    private static let optionNames: Set<String> = ["label", "comment", "requireUserPresence", "synchronizable"]

    static func makeWrite(service: String, account: String, secret: String,
                          options: [String: Any]?) throws(KeychainError) -> KeychainWrite {
        var write = KeychainWrite(service: service, account: account, secret: secret)
        guard let options else { return write }

        if let unknown = options.keys.first(where: { !optionNames.contains($0) }) {
            throw .invalidArgument("unknown option '\(unknown)'")
        }
        func string(_ key: String) throws(KeychainError) -> String? {
            guard let value = options[key], !(value is NSNull) else { return nil }
            guard let string = value as? String else { throw .invalidArgument("option '\(key)' must be a string") }
            return string
        }
        func bool(_ key: String) throws(KeychainError) -> Bool {
            guard let value = options[key], !(value is NSNull) else { return false }
            // JS booleans arrive as NSNumber, but so do numbers, which aren't accepted
            guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
                throw .invalidArgument("option '\(key)' must be a boolean")
            }
            return number.boolValue
        }
        write.label = try string("label")
        write.comment = try string("comment")
        write.requireUserPresence = try bool("requireUserPresence")
        write.synchronizable = try bool("synchronizable")
        if write.requireUserPresence && write.synchronizable {
            // Access control is tied to this Mac, so an item that has it can't sync
            throw .invalidArgument("requireUserPresence and synchronizable can't be combined")
        }
        return write
    }

    // MARK: - Errors

    private func fail(_ function: String, _ error: KeychainError) {
        guard let context = JSContext.current() else { return }
        context.exception = Self.makeError(function, error, in: context)
    }

    private static func reject(_ holder: JSPromiseHolder, _ function: String, _ error: KeychainError) {
        holder.rejectWith(code: error.code, message: "hs.keychain.\(function)(): \(error.message)",
                          properties: error.status.map { ["status": Int($0)] } ?? [:])
    }

    private static func makeError(_ function: String, _ error: KeychainError, in context: JSContext) -> JSValue? {
        let value = JSValue(newErrorFromMessage: "hs.keychain.\(function)(): \(error.message)", in: context)
        value?.setValue(error.code, forProperty: "code")
        if let status = error.status {
            value?.setValue(Int(status), forProperty: "status")
        }
        return value
    }
}
