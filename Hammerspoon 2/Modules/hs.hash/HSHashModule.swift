//
//  HashModule.swift
//  Hammerspoon 2
//
//  Created by Chris Jones on 06/11/2025.
//

import Foundation
import JavaScriptCore
import CryptoKit

// MARK: - Declare our JavaScript API

/// Module for hashing and encoding operations
///
/// Every function that takes data accepts it as bytes, in any of these forms:
///  - a `Uint8Array` (or any other typed array) or an `ArrayBuffer`
///  - an array of numbers from 0 to 255
///  - a string, which is used as its UTF-8 encoding
///
/// Anything else throws an error, rather than quietly hashing some other bytes.
@objc protocol HSHashModuleAPI: JSExport {
    // Base64 encoding
    /// Encode bytes as base64
    /// - Parameter data: {Uint8Array | ArrayBuffer | number[] | string} The bytes to encode. A string is encoded as UTF-8
    /// - Returns: Base64 encoded string
    /// - Throws: true
    /// - Example:
    /// ```js
    /// console.log(hs.hashing.base64Encode("Hello"))
    /// console.log(hs.hashing.base64Encode(new Uint8Array([0x00, 0xff])))
    /// ```
    @objc func base64Encode(_ data: JSValue) -> String

    /// Decode a base64 string
    /// - Parameter data: The base64 string to decode
    /// - Returns: Decoded string, or nil if the input is invalid
    /// - Example:
    /// ```js
    /// console.log(hs.hashing.base64Decode("SGVsbG8="))
    /// ```
    @objc func base64Decode(_ data: String) -> String?

    // Base32 encoding
    /// Encode bytes as base32 (RFC 4648), with `=` padding
    /// - Parameter data: {Uint8Array | ArrayBuffer | number[] | string} The bytes to encode. A string is encoded as UTF-8
    /// - Returns: Base32 encoded string
    /// - Throws: true
    /// - Example:
    /// ```js
    /// console.log(hs.hashing.base32Encode("foobar"))                  // "MZXW6YTBOI======"
    /// console.log(hs.hashing.base32Encode([0x48, 0x65, 0x6c, 0x6c, 0x6f])) // "JBSWY3DP"
    /// ```
    @objc func base32Encode(_ data: JSValue) -> String

    /// Decode a base32 string (RFC 4648) into bytes
    ///
    /// Decoding is lenient in the ways people write base32 secrets: letters can be upper or lower case,
    /// and spaces, `-` and `=` padding are ignored. Any other character makes the text invalid.
    /// - Parameter text: The base32 text to decode
    /// - Returns: {Uint8Array | null} The decoded bytes, or null if the text isn't valid base32
    /// - Example:
    /// ```js
    /// const key = hs.hashing.base32Decode("JBSW Y3DP EHPK 3PXP")
    /// console.log(key.length + " bytes")
    /// ```
    @objc func base32Decode(_ text: String) -> JSValue?

    // Hash functions
    /// Generate the MD5 hash of some bytes
    /// - Parameter data: {Uint8Array | ArrayBuffer | number[] | string} The bytes to hash. A string is hashed as UTF-8
    /// - Returns: Hexadecimal MD5 hash
    /// - Throws: true
    /// - Example:
    /// ```js
    /// console.log(hs.hashing.md5("hello"))
    /// ```
    @objc func md5(_ data: JSValue) -> String

    /// Generate the SHA1 hash of some bytes
    /// - Parameter data: {Uint8Array | ArrayBuffer | number[] | string} The bytes to hash. A string is hashed as UTF-8
    /// - Returns: Hexadecimal SHA1 hash
    /// - Throws: true
    /// - Example:
    /// ```js
    /// console.log(hs.hashing.sha1("hello"))
    /// ```
    @objc func sha1(_ data: JSValue) -> String

    /// Generate the SHA256 hash of some bytes
    /// - Parameter data: {Uint8Array | ArrayBuffer | number[] | string} The bytes to hash. A string is hashed as UTF-8
    /// - Returns: Hexadecimal SHA256 hash
    /// - Throws: true
    /// - Example:
    /// ```js
    /// console.log(hs.hashing.sha256("hello"))
    /// console.log(hs.hashing.sha256(new Uint8Array([0x00, 0xff, 0x80])))
    /// ```
    @objc func sha256(_ data: JSValue) -> String

    /// Generate the SHA512 hash of some bytes
    /// - Parameter data: {Uint8Array | ArrayBuffer | number[] | string} The bytes to hash. A string is hashed as UTF-8
    /// - Returns: Hexadecimal SHA512 hash
    /// - Throws: true
    /// - Example:
    /// ```js
    /// console.log(hs.hashing.sha512("hello"))
    /// ```
    @objc func sha512(_ data: JSValue) -> String

    /// Generate the hash of some bytes, as bytes
    /// - Parameters:
    ///   - algorithm: {"MD5" | "SHA1" | "SHA256" | "SHA512"} The hash algorithm
    ///   - data: {Uint8Array | ArrayBuffer | number[] | string} The bytes to hash. A string is hashed as UTF-8
    /// - Returns: {Uint8Array} The hash
    /// - Throws: true
    /// - Example:
    /// ```js
    /// const hash = hs.hashing.digest("SHA256", "hello")
    /// console.log("First byte: " + hash[0])
    /// ```
    @objc func digest(_ algorithm: String, _ data: JSValue) -> JSValue?

    // HMAC functions
    /// Generate the HMAC-MD5 of some bytes with a key
    /// - Parameters:
    ///   - key: {Uint8Array | ArrayBuffer | number[] | string} The secret key. A string is used as UTF-8
    ///   - data: {Uint8Array | ArrayBuffer | number[] | string} The data to authenticate. A string is used as UTF-8
    /// - Returns: Hexadecimal HMAC-MD5
    /// - Throws: true
    /// - Example:
    /// ```js
    /// console.log(hs.hashing.hmacMD5("secret", "hello"))
    /// ```
    @objc func hmacMD5(_ key: JSValue, _ data: JSValue) -> String

    /// Generate the HMAC-SHA1 of some bytes with a key
    /// - Parameters:
    ///   - key: {Uint8Array | ArrayBuffer | number[] | string} The secret key. A string is used as UTF-8
    ///   - data: {Uint8Array | ArrayBuffer | number[] | string} The data to authenticate. A string is used as UTF-8
    /// - Returns: Hexadecimal HMAC-SHA1
    /// - Throws: true
    /// - Example:
    /// ```js
    /// console.log(hs.hashing.hmacSHA1("secret", "hello"))
    /// ```
    @objc func hmacSHA1(_ key: JSValue, _ data: JSValue) -> String

    /// Generate the HMAC-SHA256 of some bytes with a key
    /// - Parameters:
    ///   - key: {Uint8Array | ArrayBuffer | number[] | string} The secret key. A string is used as UTF-8
    ///   - data: {Uint8Array | ArrayBuffer | number[] | string} The data to authenticate. A string is used as UTF-8
    /// - Returns: Hexadecimal HMAC-SHA256
    /// - Throws: true
    /// - Example:
    /// ```js
    /// console.log(hs.hashing.hmacSHA256("secret", "hello"))
    /// ```
    @objc func hmacSHA256(_ key: JSValue, _ data: JSValue) -> String

    /// Generate the HMAC-SHA512 of some bytes with a key
    /// - Parameters:
    ///   - key: {Uint8Array | ArrayBuffer | number[] | string} The secret key. A string is used as UTF-8
    ///   - data: {Uint8Array | ArrayBuffer | number[] | string} The data to authenticate. A string is used as UTF-8
    /// - Returns: Hexadecimal HMAC-SHA512
    /// - Throws: true
    /// - Example:
    /// ```js
    /// console.log(hs.hashing.hmacSHA512("secret", "hello"))
    /// ```
    @objc func hmacSHA512(_ key: JSValue, _ data: JSValue) -> String

    /// Generate the HMAC (RFC 2104) of some bytes with a key, as bytes
    /// - Parameters:
    ///   - algorithm: {"MD5" | "SHA1" | "SHA256" | "SHA512"} The hash algorithm
    ///   - key: {Uint8Array | ArrayBuffer | number[] | string} The secret key. A string is used as UTF-8
    ///   - data: {Uint8Array | ArrayBuffer | number[] | string} The data to authenticate. A string is used as UTF-8
    /// - Returns: {Uint8Array} The HMAC
    /// - Throws: true
    /// - Example:
    /// ```js
    /// // An HOTP code (RFC 4226)
    /// const key = hs.hashing.base32Decode("GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ")
    /// const counter = new Uint8Array(8)
    /// new DataView(counter.buffer).setBigUint64(0, 1n)
    /// const mac = hs.hashing.hmac("SHA1", key, counter)
    /// const offset = mac[mac.length - 1] & 0x0f
    /// const binary = new DataView(mac.buffer, mac.byteOffset).getUint32(offset) & 0x7fffffff
    /// console.log(String(binary % 1000000).padStart(6, "0"))
    /// ```
    @objc func hmac(_ algorithm: String, _ key: JSValue, _ data: JSValue) -> JSValue?
}

// MARK: - Implementation

/// The hash algorithms hs.hashing supports
nonisolated enum HSHashAlgorithm: String, CaseIterable {
    case md5 = "MD5"
    case sha1 = "SHA1"
    case sha256 = "SHA256"
    case sha512 = "SHA512"

    /// The algorithm with this name, ignoring case and hyphens ("sha-256" is SHA256)
    init?(name: String) {
        self.init(rawValue: name.uppercased().replacingOccurrences(of: "-", with: ""))
    }

    func digest(_ data: Data) -> Data {
        switch self {
        case .md5: Data(Insecure.MD5.hash(data: data))
        case .sha1: Data(Insecure.SHA1.hash(data: data))
        case .sha256: Data(SHA256.hash(data: data))
        case .sha512: Data(SHA512.hash(data: data))
        }
    }

    /// The RFC 2104 HMAC, which CryptoKit implements fully, including hashing keys longer than
    /// the block size and zero-padding shorter ones
    func hmac(key: Data, data: Data) -> Data {
        let key = SymmetricKey(data: key)
        return switch self {
        case .md5: Data(HMAC<Insecure.MD5>.authenticationCode(for: data, using: key))
        case .sha1: Data(HMAC<Insecure.SHA1>.authenticationCode(for: data, using: key))
        case .sha256: Data(HMAC<SHA256>.authenticationCode(for: data, using: key))
        case .sha512: Data(HMAC<SHA512>.authenticationCode(for: data, using: key))
        }
    }
}

/// Base32 encoding and decoding (RFC 4648 §6)
nonisolated enum HSBase32 {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)

    static func encode(_ data: Data) -> String {
        var output = [UInt8]()
        output.reserveCapacity((data.count + 4) / 5 * 8)
        var buffer: UInt32 = 0
        var bits = 0
        for byte in data {
            buffer = (buffer << 8) | UInt32(byte)
            bits += 8
            while bits >= 5 {
                bits -= 5
                output.append(alphabet[Int((buffer >> UInt32(bits)) & 0x1f)])
            }
        }
        if bits > 0 {
            output.append(alphabet[Int((buffer << UInt32(5 - bits)) & 0x1f)])
        }
        while output.count % 8 != 0 {
            output.append(UInt8(ascii: "="))
        }
        return String(decoding: output, as: UTF8.self)
    }

    /// The bytes `text` encodes, or nil if it has any character other than the base32 alphabet
    /// (in either case), whitespace, `-` and `=`. Leftover bits that don't make a whole byte are
    /// discarded, as RFC 4648 decoders do.
    static func decode(_ text: String) -> Data? {
        var output = Data()
        var buffer: UInt32 = 0
        var bits = 0
        for scalar in text.unicodeScalars {
            let value: UInt32
            switch scalar {
            case "A"..."Z": value = scalar.value - 65
            case "a"..."z": value = scalar.value - 97
            case "2"..."7": value = scalar.value - 50 + 26
            case "-", "=": continue
            default:
                guard scalar.properties.isWhitespace else { return nil }
                continue
            }
            buffer = (buffer << 5) | value
            bits += 5
            if bits >= 8 {
                bits -= 8
                output.append(UInt8((buffer >> UInt32(bits)) & 0xff))
            }
        }
        return output
    }
}

@_documentation(visibility: private)
@MainActor
@objc class HSHashModule: NSObject, HSModuleAPI, HSHashModuleAPI {
    var moduleName = "hs.hashing"
    let engineID: UUID

    // MARK: - Module lifecycle
    required init(engineID: UUID) {
        self.engineID = engineID
        super.init()
        AKGarbage("Init of \(moduleName): \(engineID)")
    }

    func shutdown() {}

    isolated deinit {
        AKGarbage("Deinit of \(moduleName): \(engineID)")
    }

    @objc func toString() -> String {
        return "<\(moduleName): hashing & encoding utilities>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    // MARK: - Base64 encoding

    @objc func base64Encode(_ data: JSValue) -> String {
        guard let bytes = bytes(data, "base64Encode", "data") else { return "" }
        return bytes.base64EncodedString()
    }

    @objc func base64Decode(_ data: String) -> String? {
        guard let dataObject = Data(base64Encoded: data) else {
            return nil
        }
        return String(data: dataObject, encoding: .utf8)
    }

    // MARK: - Base32 encoding

    @objc func base32Encode(_ data: JSValue) -> String {
        guard let bytes = bytes(data, "base32Encode", "data") else { return "" }
        return HSBase32.encode(bytes)
    }

    @objc func base32Decode(_ text: String) -> JSValue? {
        guard let bytes = HSBase32.decode(text) else { return nil }
        return uint8Array(bytes, "base32Decode")
    }

    // MARK: - Hash functions

    @objc func md5(_ data: JSValue) -> String { hexDigest(.md5, data, "md5") }
    @objc func sha1(_ data: JSValue) -> String { hexDigest(.sha1, data, "sha1") }
    @objc func sha256(_ data: JSValue) -> String { hexDigest(.sha256, data, "sha256") }
    @objc func sha512(_ data: JSValue) -> String { hexDigest(.sha512, data, "sha512") }

    @objc func digest(_ algorithm: String, _ data: JSValue) -> JSValue? {
        guard let algorithm = self.algorithm(algorithm, "digest"),
              let bytes = bytes(data, "digest", "data") else { return nil }
        return uint8Array(algorithm.digest(bytes), "digest")
    }

    // MARK: - HMAC functions

    @objc func hmacMD5(_ key: JSValue, _ data: JSValue) -> String { hexHMAC(.md5, key, data, "hmacMD5") }
    @objc func hmacSHA1(_ key: JSValue, _ data: JSValue) -> String { hexHMAC(.sha1, key, data, "hmacSHA1") }
    @objc func hmacSHA256(_ key: JSValue, _ data: JSValue) -> String { hexHMAC(.sha256, key, data, "hmacSHA256") }
    @objc func hmacSHA512(_ key: JSValue, _ data: JSValue) -> String { hexHMAC(.sha512, key, data, "hmacSHA512") }

    @objc func hmac(_ algorithm: String, _ key: JSValue, _ data: JSValue) -> JSValue? {
        guard let algorithm = self.algorithm(algorithm, "hmac"),
              let keyBytes = bytes(key, "hmac", "key"),
              let dataBytes = bytes(data, "hmac", "data") else { return nil }
        return uint8Array(algorithm.hmac(key: keyBytes, data: dataBytes), "hmac")
    }

    // MARK: - Helpers

    private func hexDigest(_ algorithm: HSHashAlgorithm, _ data: JSValue, _ function: String) -> String {
        guard let bytes = bytes(data, function, "data") else { return "" }
        return Self.hex(algorithm.digest(bytes))
    }

    private func hexHMAC(_ algorithm: HSHashAlgorithm, _ key: JSValue, _ data: JSValue, _ function: String) -> String {
        guard let keyBytes = bytes(key, function, "key"),
              let dataBytes = bytes(data, function, "data") else { return "" }
        return Self.hex(algorithm.hmac(key: keyBytes, data: dataBytes))
    }

    private static func hex(_ data: Data) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var output = [UInt8]()
        output.reserveCapacity(data.count * 2)
        for byte in data {
            output.append(digits[Int(byte >> 4)])
            output.append(digits[Int(byte & 0x0f)])
        }
        return String(decoding: output, as: UTF8.self)
    }

    /// The bytes of `value`, or nil (having thrown a JS error) if it isn't bytes
    private func bytes(_ value: JSValue, _ function: String, _ parameter: String) -> Data? {
        if let data = value.byteData { return data }
        throwError("hs.hashing.\(function)(): \(parameter) must be a Uint8Array, an ArrayBuffer, an array of numbers from 0 to 255, or a string")
        return nil
    }

    /// The algorithm called `name`, or nil (having thrown a JS error) if there isn't one
    private func algorithm(_ name: String, _ function: String) -> HSHashAlgorithm? {
        if let algorithm = HSHashAlgorithm(name: name) { return algorithm }
        let names = HSHashAlgorithm.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")
        throwError("hs.hashing.\(function)(): unknown algorithm \"\(name)\", expected one of \(names)")
        return nil
    }

    private func uint8Array(_ data: Data, _ function: String) -> JSValue? {
        guard let context = JSContext.current() else { return nil }
        if let array = context.makeUint8Array(data) { return array }
        throwError("hs.hashing.\(function)(): could not allocate a Uint8Array")
        return nil
    }

    /// Throws `message` as a JS `Error` from the JS call that's running, and logs it
    private func throwError(_ message: String) {
        AKError(message)
        if let context = JSContext.current() {
            context.exception = JSValue(newErrorFromMessage: message, in: context)
        }
    }
}
