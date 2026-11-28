//
//  KeychainCertificates.swift
//  Hammerspoon 2
//

import Foundation
import Security

/// Reads certificates and identities from files, for hs.keychain and the modules that use TLS
nonisolated enum CertificateFiles {
    /// The identity (certificate and private key) in a PKCS#12 archive. It's kept in memory: on
    /// macOS, importing one without `kSecImportToMemoryOnly` also adds it to the login keychain.
    static func identity(pkcs12: Data, passphrase: String) throws(KeychainError) -> SecIdentity {
        let options: [String: Any] = [
            kSecImportExportPassphrase as String: passphrase,
            kSecImportToMemoryOnly as String: true,
        ]
        var items: CFArray?
        let status = unsafe SecPKCS12Import(pkcs12 as CFData, options as CFDictionary, &items)
        switch status {
        case errSecSuccess:
            break
        case errSecAuthFailed, errSecPkcs12VerifyFailure:
            throw .invalidArgument("the passphrase is wrong")
        case errSecDecode, errSecUnknownFormat:
            throw .invalidArgument("that isn't a PKCS#12 (.p12) archive")
        default:
            throw KeychainError(status: status)
        }
        let identity = (items as? [[String: Any]])?.lazy.compactMap { $0[kSecImportItemIdentity as String] }.first
        guard let identity = identity.flatMap(asIdentity) else {
            throw .invalidArgument("the PKCS#12 archive doesn't contain a certificate with its private key")
        }
        return identity
    }

    /// The DER-encoded certificates in a PEM file, which may hold several, or a DER file, which
    /// holds one. Nil if the data isn't certificates.
    static func derCertificates(in data: Data) -> [Data]? {
        let ders: [Data]
        if let text = String(data: data, encoding: .utf8), text.contains("-----BEGIN CERTIFICATE-----") {
            let blocks = text.components(separatedBy: "-----BEGIN CERTIFICATE-----")
                .dropFirst()
                .map { $0.components(separatedBy: "-----END CERTIFICATE-----")[0] }
            ders = blocks.compactMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }
            // A block that isn't Base64 makes the whole file invalid, rather than being left out
            guard ders.count == blocks.count else { return nil }
        } else {
            ders = [data]
        }
        let valid = ders.allSatisfy { SecCertificateCreateWithData(nil, $0 as CFData) != nil }
        return valid && !ders.isEmpty ? ders : nil
    }

    static func asIdentity(_ value: Any) -> SecIdentity? {
        let object = value as CFTypeRef
        guard CFGetTypeID(object) == SecIdentityGetTypeID() else { return nil }
        // swiftlint:disable:next force_cast
        return (object as! SecIdentity)
    }
}

/// Finds certificates by name for the modules that use TLS: first those stored with
/// hs.keychain's `importIdentity()` and `importCertificate()`, then those in the login keychain.
nonisolated enum KeychainCertificates {
    /// The identity (certificate and private key) called `name`: one stored with hs.keychain under
    /// that name, or else one in the login keychain whose certificate is called that, as Keychain
    /// Access shows it
    static func identity(named name: String,
                         store: SecurityKeychainStore = SecurityKeychainStore()) throws(KeychainError) -> SecIdentity {
        if store.isAvailable, let identity = try store.identity(named: name) {
            return identity
        }

        let query: [CFString: Any] = [
            kSecClass: kSecClassIdentity,
            kSecMatchLimit: kSecMatchLimitAll,
            kSecReturnRef: true,
        ]
        var result: CFTypeRef?
        let status = unsafe SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
        let match = (result as? [Any] ?? []).compactMap(CertificateFiles.asIdentity).first { identity in
            var certificate: SecCertificate?
            guard unsafe SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let certificate else {
                return false
            }
            return SecCertificateCopySubjectSummary(certificate) as String? == name
        }
        guard let match else {
            throw KeychainError(code: "ENOENT",
                                message: "there's no certificate called \"\(name)\" with a private key in the keychain",
                                status: nil)
        }
        return match
    }

    /// The certificates called `name`: those stored with hs.keychain under that name, or else
    /// those in the login keychain labelled that
    static func certificates(named name: String,
                             store: SecurityKeychainStore = SecurityKeychainStore()) throws(KeychainError) -> [SecCertificate] {
        if store.isAvailable {
            let certificates = try store.certificates(named: name)
            if !certificates.isEmpty { return certificates }
        }

        let query: [CFString: Any] = [
            kSecClass: kSecClassCertificate,
            kSecAttrLabel: name,
            kSecReturnRef: true,
            kSecMatchLimit: kSecMatchLimitAll,
        ]
        var result: CFTypeRef?
        let status = unsafe SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
        guard let certificates = result as? [SecCertificate], !certificates.isEmpty else {
            throw KeychainError(code: "ENOENT", message: "there's no certificate called \"\(name)\" in the keychain",
                                status: nil)
        }
        return certificates
    }
}
