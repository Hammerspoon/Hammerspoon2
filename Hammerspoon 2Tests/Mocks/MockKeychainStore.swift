//
//  MockKeychainStore.swift
//  Hammerspoon 2Tests
//

import Foundation
import Synchronization
@testable import Hammerspoon_2

/// An in-memory KeychainStore, since test builds made without code signing (CI, hs2vm) can't use
/// the real keychain. It records what it was asked, and can be made to fail.
nonisolated final class MockKeychainStore: KeychainStore {
    struct State {
        var items: [String: (write: KeychainWrite, created: Date)] = [:]
        var lastReason: String??
        /// Thrown by every operation while set
        var failure: KeychainError?
        /// Makes secret() block until its authentication is cancelled, like a read waiting for
        /// the user to authenticate
        var readsWaitForCancellation = false
        var readsStarted = 0
        /// Stored certificates by name: an identity's PKCS#12 archive and passphrase, or DER certificates
        var certificates: [String: StoredCertificates] = [:]
    }

    enum StoredCertificates: Equatable {
        case identity(pkcs12: Data, passphrase: String)
        case certificates([Data])
    }

    let state = Mutex(State())
    let isAvailable = true

    private static func key(_ service: String, _ account: String) -> String { "\(service)\u{0}\(account)" }

    func set(_ item: KeychainWrite) throws(KeychainError) {
        try state.withLock { state throws(KeychainError) in
            if let failure = state.failure { throw failure }
            state.items[Self.key(item.service, item.account)] = (item, Date())
        }
    }

    func secret(service: String, account: String,
                authentication: KeychainAuthentication) throws(KeychainError) -> String? {
        let waits = state.withLock { state in
            state.readsStarted += 1
            return state.readsWaitForCancellation
        }
        if waits {
            let deadline = Date(timeIntervalSinceNow: 5)
            while !authentication.isCancelled && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.01)
            }
            throw KeychainError(status: errSecUserCanceled)
        }
        return try state.withLock { state throws(KeychainError) in
            state.lastReason = .some(authentication.reason)
            if let failure = state.failure { throw failure }
            return state.items[Self.key(service, account)]?.write.secret
        }
    }

    func remove(service: String, account: String) throws(KeychainError) -> Bool {
        try state.withLock { state throws(KeychainError) in
            if let failure = state.failure { throw failure }
            return state.items.removeValue(forKey: Self.key(service, account)) != nil
        }
    }

    func items(service: String?) throws(KeychainError) -> [KeychainItemInfo] {
        try state.withLock { state throws(KeychainError) in
            if let failure = state.failure { throw failure }
            return state.items.values
                .filter { service == nil || $0.write.service == service }
                .map {
                    KeychainItemInfo(service: $0.write.service, account: $0.write.account, label: $0.write.label,
                                     comment: $0.write.comment, created: $0.created, modified: $0.created,
                                     synchronizable: $0.write.synchronizable)
                }
                .sorted { ($0.service, $0.account) < ($1.service, $1.account) }
        }
    }

    func write(service: String, account: String) -> KeychainWrite? {
        state.withLock { $0.items[Self.key(service, account)]?.write }
    }

    func importIdentity(name: String, pkcs12: Data, passphrase: String) throws(KeychainError) {
        try state.withLock { state throws(KeychainError) in
            if let failure = state.failure { throw failure }
            state.certificates[name] = .identity(pkcs12: pkcs12, passphrase: passphrase)
        }
    }

    func importCertificates(name: String, der: [Data]) throws(KeychainError) {
        try state.withLock { state throws(KeychainError) in
            if let failure = state.failure { throw failure }
            state.certificates[name] = .certificates(der)
        }
    }

    func removeCertificates(name: String) throws(KeychainError) -> Bool {
        try state.withLock { state throws(KeychainError) in
            if let failure = state.failure { throw failure }
            return state.certificates.removeValue(forKey: name) != nil
        }
    }

    func certificates() throws(KeychainError) -> [KeychainCertificateInfo] {
        try state.withLock { state throws(KeychainError) in
            if let failure = state.failure { throw failure }
            return state.certificates.map { name, stored in
                if case .identity = stored {
                    return KeychainCertificateInfo(name: name, subject: "identity", expires: Date(timeIntervalSince1970: 0),
                                                   hasPrivateKey: true)
                }
                return KeychainCertificateInfo(name: name, subject: nil, expires: nil, hasPrivateKey: false)
            }
            .sorted { $0.name < $1.name }
        }
    }

    func storedCertificates(named name: String) -> StoredCertificates? {
        state.withLock { $0.certificates[name] }
    }
}
