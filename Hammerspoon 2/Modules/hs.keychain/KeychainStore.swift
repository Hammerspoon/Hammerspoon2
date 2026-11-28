//
//  KeychainStore.swift
//  Hammerspoon 2
//

import Foundation
import Security
import LocalAuthentication
import Synchronization

// MARK: - Errors

/// Why a keychain operation failed. `code` becomes the `code` property of the JS Error.
nonisolated struct KeychainError: Error, Sendable, Equatable {
    let code: String
    let message: String
    /// The Security framework `OSStatus`, when the failure came from it
    let status: OSStatus?

    static func invalidArgument(_ message: String) -> KeychainError {
        KeychainError(code: "EINVALIDARG", message: message, status: nil)
    }

    static let missingEntitlement = KeychainError(
        code: "ENOENTITLEMENT",
        message: "this copy of Hammerspoon 2 isn't signed with a keychain access group, so it can't use the keychain "
            + "(builds made without code signing, such as CI and VM test builds, can't)",
        status: errSecMissingEntitlement
    )

    /// Maps a failing `OSStatus` from the Security framework to an error
    init(status: OSStatus) {
        if status == errSecMissingEntitlement {
            self = .missingEntitlement
            return
        }
        self.status = status
        let description = SecCopyErrorMessageString(status, nil) as String? ?? "unknown error"
        switch status {
        case errSecUserCanceled:
            code = "ECANCELED"
        case errSecAuthFailed:
            code = "EAUTH"
        case errSecInteractionNotAllowed:
            code = "EINTERACTION"
        case errSecNotAvailable, errSecNoSuchKeychain:
            code = "EUNAVAILABLE"
        default:
            code = "EKEYCHAIN"
        }
        message = "\(description) (OSStatus \(status))"
    }

    /// A certificate or private key to import is already stored, under `name` if it's known
    static func alreadyStored(as name: String?) -> KeychainError {
        let under = name.map { "under the name \"\($0)\"" } ?? "under another name"
        return KeychainError(code: "EEXIST",
                             message: "that certificate or private key is already stored \(under), remove it first",
                             status: errSecDuplicateItem)
    }

    init(code: String, message: String, status: OSStatus?) {
        self.code = code
        self.message = message
        self.status = status
    }
}

// MARK: - Values

/// A secret to store, and how to protect it
nonisolated struct KeychainWrite: Sendable, Equatable {
    var service: String
    var account: String
    var secret: String
    var label: String?
    var comment: String?
    /// Sync the item to the user's other devices through iCloud Keychain
    var synchronizable = false
    /// Require Touch ID, an Apple Watch or the user's password each time the secret is read
    var requireUserPresence = false
}

/// What can be known about a stored item without reading its secret
nonisolated struct KeychainItemInfo: Sendable, Equatable {
    var service: String
    var account: String
    var label: String?
    var comment: String?
    var created: Date?
    var modified: Date?
    var synchronizable: Bool

    var dictionary: [String: Any] {
        var result: [String: Any] = [
            "service": service,
            "account": account,
            "synchronizable": synchronizable,
        ]
        result["label"] = label
        result["comment"] = comment
        result["created"] = created
        result["modified"] = modified
        return result
    }
}

/// What can be known about a stored certificate
nonisolated struct KeychainCertificateInfo: Sendable, Equatable {
    var name: String
    /// The certificate's subject, usually its common name
    var subject: String?
    var expires: Date?
    /// Whether its private key is stored with it, making it an identity that can be used for TLS
    var hasPrivateKey: Bool

    var dictionary: [String: Any] {
        var result: [String: Any] = ["name": name, "hasPrivateKey": hasPrivateKey]
        result["subject"] = subject
        result["expires"] = expires
        return result
    }
}

// MARK: - Authentication

/// The authentication session for one read, so a read that's waiting for the user to
/// authenticate can be cancelled (e.g. by a config reload), which dismisses the prompt.
nonisolated final class KeychainAuthentication: @unchecked Sendable {
    /// Why the secret is needed, shown in the authentication prompt
    let reason: String?
    /// LAContext isn't marked Sendable, but its only use on another thread is invalidate(), which
    /// exists to cancel an evaluation running elsewhere. Everything else is set up in init.
    let context: LAContext
    private let cancelled = Mutex(false)

    init(reason: String?) {
        self.reason = reason
        context = LAContext()
        if let reason {
            context.localizedReason = reason
        }
    }

    var isCancelled: Bool { cancelled.withLock { $0 } }

    func cancel() {
        cancelled.withLock { $0 = true }
        context.invalidate()
    }
}

// MARK: - Store

/// The keychain operations hs.keychain needs, so tests can stand in a fake: builds without code
/// signing (CI, the hs2vm VMs) have no keychain access group, so the real keychain refuses them.
///
/// Every method may be called from any thread. `secret` can block while macOS asks the user to
/// authenticate, so it must not be called on the main thread.
nonisolated protocol KeychainStore: Sendable {
    /// Whether this process can use the keychain at all
    var isAvailable: Bool { get }
    /// Adds the item, replacing any item with the same service and account
    func set(_ item: KeychainWrite) throws(KeychainError)
    /// The item's secret, or nil if there's no such item. May block until the user authenticates,
    /// or `authentication` is cancelled.
    func secret(service: String, account: String,
                authentication: KeychainAuthentication) throws(KeychainError) -> String?
    /// Removes the item. Returns false if there was no such item.
    func remove(service: String, account: String) throws(KeychainError) -> Bool
    /// Every item, or every item for one service, without their secrets
    func items(service: String?) throws(KeychainError) -> [KeychainItemInfo]

    /// Stores the certificate and private key in a PKCS#12 archive under `name`, replacing
    /// anything already stored under that name
    func importIdentity(name: String, pkcs12: Data, passphrase: String) throws(KeychainError)
    /// Stores DER-encoded certificates under `name`, replacing anything already stored under that name
    func importCertificates(name: String, der: [Data]) throws(KeychainError)
    /// Removes the certificates and private key stored under `name`. Returns false if there were none.
    func removeCertificates(name: String) throws(KeychainError) -> Bool
    /// Every stored certificate
    func certificates() throws(KeychainError) -> [KeychainCertificateInfo]
}

/// The data protection keychain (the iOS-style one), restricted to Hammerspoon 2's own keychain
/// access group. Unlike the legacy file-based keychain, nothing outside that access group can
/// read, list, or even see these items, and items can require user presence or sync via iCloud.
nonisolated struct SecurityKeychainStore: KeychainStore {
    /// The access group items are stored in: the first `keychain-access-groups` entitlement,
    /// with its team ID prefix already expanded (e.g. "ABCDE12345.net.tenshu.Hammerspoon-2.keychainGroup").
    /// Nil when the process isn't signed with one.
    let accessGroup: String?

    init(accessGroup: String? = SecurityKeychainStore.entitledAccessGroup()) {
        self.accessGroup = accessGroup
    }

    var isAvailable: Bool { accessGroup != nil }

    /// Reads this process's own `keychain-access-groups` entitlement
    static func entitledAccessGroup() -> String? {
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, "keychain-access-groups" as CFString, nil),
              let groups = value as? [String] else {
            return nil
        }
        return groups.first
    }

    private func baseQuery(service: String?, account: String?) throws(KeychainError) -> [CFString: Any] {
        guard let accessGroup else { throw .missingEntitlement }
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain: true,
            kSecAttrAccessGroup: accessGroup,
            // Without this, queries only match items that don't sync
            kSecAttrSynchronizable: kSecAttrSynchronizableAny,
        ]
        query[kSecAttrService] = service
        query[kSecAttrAccount] = account
        return query
    }

    func set(_ item: KeychainWrite) throws(KeychainError) {
        guard let accessGroup else { throw .missingEntitlement }
        var attributes: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain: true,
            kSecAttrAccessGroup: accessGroup,
            kSecAttrService: item.service,
            kSecAttrAccount: item.account,
            kSecAttrSynchronizable: item.synchronizable,
            kSecValueData: Data(item.secret.utf8),
        ]
        attributes[kSecAttrLabel] = item.label
        attributes[kSecAttrComment] = item.comment

        // After first unlock, rather than while unlocked, so a config can still read its secrets
        // while the screen is locked (e.g. a timer making an authenticated HTTP request).
        // Items that sync can't be limited to this device.
        let accessible = item.synchronizable
            ? kSecAttrAccessibleAfterFirstUnlock
            : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let protection: (key: CFString, value: Any)
        if item.requireUserPresence {
            var error: Unmanaged<CFError>?
            guard let access = unsafe SecAccessControlCreateWithFlags(nil, accessible, .userPresence, &error) else {
                let message = unsafe error?.takeRetainedValue().localizedDescription ?? "unknown error"
                throw KeychainError(code: "EKEYCHAIN", message: "couldn't create access control: \(message)", status: nil)
            }
            protection = (kSecAttrAccessControl, access)
        } else {
            protection = (kSecAttrAccessible, accessible)
        }
        attributes[protection.key] = protection.value

        var status = SecItemAdd(attributes as CFDictionary, nil)
        if status == errSecDuplicateItem {
            status = try replace(item, attributes: attributes, protection: protection)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }

        // Whether an item syncs is part of its identity, so an item with the same service and
        // account that does the opposite is a separate item. Remove it, or there'd be two.
        var other = try baseQuery(service: item.service, account: item.account)
        other[kSecAttrSynchronizable] = !item.synchronizable
        status = SecItemDelete(other as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    /// Replaces an existing item with the same identity as `item`, returning the final status
    private func replace(_ item: KeychainWrite, attributes: [CFString: Any],
                         protection: (key: CFString, value: Any)) throws(KeychainError) -> OSStatus {
        var existing = try baseQuery(service: item.service, account: item.account)
        existing[kSecAttrSynchronizable] = item.synchronizable

        // Update in place where possible, so a concurrent get() never finds the secret missing.
        // An item that requires user presence can't even be found without authenticating, so
        // never let the update ask: it fails instead, and the item is replaced below.
        let noInteraction = LAContext()
        noInteraction.interactionNotAllowed = true
        var lookup = existing
        lookup[kSecUseAuthenticationContext] = noInteraction
        let changes: [CFString: Any] = [
            kSecValueData: Data(item.secret.utf8),
            // Empty clears them: set() replaces a secret's label and comment too
            kSecAttrLabel: item.label ?? "",
            kSecAttrComment: item.comment ?? "",
            protection.key: protection.value,
        ]
        var status = SecItemUpdate(lookup as CFDictionary, changes as CFDictionary)
        switch status {
        case errSecSuccess:
            return status
        case errSecItemNotFound:
            // Removed since the add found it
            return SecItemAdd(attributes as CFDictionary, nil)
        default:
            // Deleting needs no authentication, even for an item that requires user presence.
            // The add only failed because the item existed, so it won't fail for another reason
            // once it's gone.
            status = SecItemDelete(existing as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { return status }
            return SecItemAdd(attributes as CFDictionary, nil)
        }
    }

    func secret(service: String, account: String,
                authentication: KeychainAuthentication) throws(KeychainError) -> String? {
        var query = try baseQuery(service: service, account: account)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        query[kSecUseAuthenticationContext] = authentication.context

        var result: CFTypeRef?
        let status = unsafe SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data, let secret = String(data: data, encoding: .utf8) else {
                throw KeychainError(code: "EKEYCHAIN", message: "the stored secret isn't text", status: nil)
            }
            return secret
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError(status: status)
        }
    }

    func remove(service: String, account: String) throws(KeychainError) -> Bool {
        let status = SecItemDelete(try baseQuery(service: service, account: account) as CFDictionary)
        switch status {
        case errSecSuccess: return true
        case errSecItemNotFound: return false
        default: throw KeychainError(status: status)
        }
    }

    func items(service: String?) throws(KeychainError) -> [KeychainItemInfo] {
        var query = try baseQuery(service: service, account: nil)
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitAll
        // macOS won't reveal even the attributes of an item that requires user presence without
        // authenticating, and an LAContext with interactionNotAllowed fails the whole query if
        // there's one. Skipping those items is the only way to list the rest without a prompt.
        query[kSecUseAuthenticationUI] = (AuthenticationUISkip() as any AuthenticationUISkipProviding).value

        var result: CFTypeRef?
        let status = unsafe SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            let rows = result as? [[String: Any]] ?? []
            return rows.map { row in
                KeychainItemInfo(
                    service: row[kSecAttrService as String] as? String ?? "",
                    account: row[kSecAttrAccount as String] as? String ?? "",
                    // An update clears them by setting them empty
                    label: (row[kSecAttrLabel as String] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    comment: (row[kSecAttrComment as String] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    created: row[kSecAttrCreationDate as String] as? Date,
                    modified: row[kSecAttrModificationDate as String] as? Date,
                    synchronizable: (row[kSecAttrSynchronizable as String] as? NSNumber)?.boolValue ?? false
                )
            }
            .sorted { ($0.service, $0.account) < ($1.service, $1.account) }
        case errSecItemNotFound:
            return []
        default:
            throw KeychainError(status: status)
        }
    }

    // MARK: Certificates

    /// The attributes shared by every certificate and key query and add
    private func certificateQuery(_ itemClass: CFString, name: String?) throws(KeychainError) -> [CFString: Any] {
        guard let accessGroup else { throw .missingEntitlement }
        var query: [CFString: Any] = [
            kSecClass: itemClass,
            kSecUseDataProtectionKeychain: true,
            kSecAttrAccessGroup: accessGroup,
        ]
        query[kSecAttrLabel] = name
        return query
    }

    func importIdentity(name: String, pkcs12: Data, passphrase: String) throws(KeychainError) {
        guard isAvailable else { throw .missingEntitlement }
        let identity = try CertificateFiles.identity(pkcs12: pkcs12, passphrase: passphrase)
        var certificate: SecCertificate?
        var key: SecKey?
        guard unsafe SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let certificate,
              unsafe SecIdentityCopyPrivateKey(identity, &key) == errSecSuccess, let key else {
            throw KeychainError(code: "EKEYCHAIN", message: "the PKCS#12 archive's identity can't be read", status: nil)
        }
        try store(name: name, refs: [certificate, key])
    }

    func importCertificates(name: String, der: [Data]) throws(KeychainError) {
        guard isAvailable else { throw .missingEntitlement }
        var certificates: [SecCertificate] = []
        for data in der {
            guard let certificate = SecCertificateCreateWithData(nil, data as CFData) else {
                throw .invalidArgument("that isn't a DER or PEM certificate")
            }
            certificates.append(certificate)
        }
        try store(name: name, refs: certificates)
    }

    /// Adds certificates and keys under `name`, replacing what was stored under it. Nothing stored
    /// under any name is changed unless every one of them can be added.
    private func store(name: String, refs: [AnyObject]) throws(KeychainError) {
        // Add the new items under a temporary name, so what's stored under `name` stays untouched
        // until all of them are in
        let pending = "\(name) (importing \(UUID().uuidString))"
        var kept: [[CFString: Any]] = []
        do throws(KeychainError) {
            for ref in refs {
                let itemClass = CFGetTypeID(ref) == SecKeyGetTypeID() ? kSecClassKey : kSecClassCertificate
                var match = try certificateQuery(itemClass, name: nil)
                match[kSecValueRef] = ref
                if let label = try label(of: match) {
                    // Already stored: fine if it's under this name, e.g. a renewed certificate for the same key
                    guard label == name else { throw .alreadyStored(as: label) }
                    kept.append(match)
                    continue
                }
                var attributes = try certificateQuery(itemClass, name: pending)
                // Like secrets, usable while the screen is locked, e.g. by a server started by a timer.
                // Never synced: a private key should stay on the Mac it was imported on.
                attributes[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                attributes[kSecValueRef] = ref
                let status = SecItemAdd(attributes as CFDictionary, nil)
                guard status == errSecSuccess else {
                    throw status == errSecDuplicateItem ? .alreadyStored(as: nil) : KeychainError(status: status)
                }
            }
        } catch {
            _ = try? removeCertificates(name: pending)
            throw error
        }

        // Swap them in, keeping any items already stored under `name` that were imported again
        for match in kept {
            try relabel(match, to: pending)
        }
        _ = try removeCertificates(name: name)
        for itemClass in [kSecClassCertificate, kSecClassKey] {
            try relabel(try certificateQuery(itemClass, name: pending), to: name)
        }
    }

    /// The label of the stored item `match` finds, or nil if there's no such item
    private func label(of match: [CFString: Any]) throws(KeychainError) -> String? {
        var query = match
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = unsafe SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return (result as? [String: Any])?[kSecAttrLabel as String] as? String ?? ""
        case errSecItemNotFound: return nil
        default: throw KeychainError(status: status)
        }
    }

    private func relabel(_ query: [CFString: Any], to label: String) throws(KeychainError) {
        let status = SecItemUpdate(query as CFDictionary, [kSecAttrLabel: label] as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    func removeCertificates(name: String) throws(KeychainError) -> Bool {
        var removed = false
        for itemClass in [kSecClassCertificate, kSecClassKey] {
            let status = SecItemDelete(try certificateQuery(itemClass, name: name) as CFDictionary)
            switch status {
            case errSecSuccess: removed = true
            case errSecItemNotFound: break
            default: throw KeychainError(status: status)
            }
        }
        return removed
    }

    func certificates() throws(KeychainError) -> [KeychainCertificateInfo] {
        let rows = try attributes(of: kSecClassCertificate, returningRefs: true)
        // A certificate's public key hash is its private key's application label
        let keyHashes = Set(try attributes(of: kSecClassKey, returningRefs: false).compactMap {
            $0[kSecAttrApplicationLabel as String] as? Data
        })
        return rows.map { row in
            // swiftlint:disable:next force_cast
            let certificate = row[kSecValueRef as String].map { $0 as! SecCertificate }
            return KeychainCertificateInfo(
                name: row[kSecAttrLabel as String] as? String ?? "",
                subject: certificate.flatMap { SecCertificateCopySubjectSummary($0) as String? },
                expires: certificate.flatMap { SecCertificateCopyNotValidAfterDate($0) as Date? },
                hasPrivateKey: (row[kSecAttrPublicKeyHash as String] as? Data).map(keyHashes.contains) ?? false
            )
        }
        .sorted { ($0.name, $0.subject ?? "") < ($1.name, $1.subject ?? "") }
    }

    private func attributes(of itemClass: CFString, returningRefs: Bool) throws(KeychainError) -> [[String: Any]] {
        var query = try certificateQuery(itemClass, name: nil)
        query[kSecReturnAttributes] = true
        query[kSecReturnRef] = returningRefs
        query[kSecMatchLimit] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = unsafe SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? [[String: Any]] ?? []
        case errSecItemNotFound: return []
        default: throw KeychainError(status: status)
        }
    }

    /// The identity stored under `name`, or nil if there's no certificate with a private key stored under it
    func identity(named name: String) throws(KeychainError) -> SecIdentity? {
        var query = try certificateQuery(kSecClassIdentity, name: name)
        query[kSecReturnRef] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = unsafe SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result.flatMap(CertificateFiles.asIdentity)
        case errSecItemNotFound: return nil
        default: throw KeychainError(status: status)
        }
    }

    /// The certificates stored under `name`, empty if there are none
    func certificates(named name: String) throws(KeychainError) -> [SecCertificate] {
        var query = try certificateQuery(kSecClassCertificate, name: name)
        query[kSecReturnRef] = true
        query[kSecMatchLimit] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = unsafe SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? [SecCertificate] ?? []
        case errSecItemNotFound: return []
        default: throw KeychainError(status: status)
        }
    }
}

// kSecUseAuthenticationUISkip is deprecated in favour of LAContext.interactionNotAllowed, which
// can't do the same job (see items()). Reading it through a protocol witness keeps the
// deprecation warning out of the build.
private nonisolated protocol AuthenticationUISkipProviding {
    var value: CFString { get }
}

private nonisolated struct AuthenticationUISkip: AuthenticationUISkipProviding {
    @available(macOS, deprecated: 11.0)
    var value: CFString { kSecUseAuthenticationUISkip }
}
