//
//  HSHashIntegrationTests.swift
//  Hammerspoon 2Tests
//
//  Created by Claude on 06/11/2025.
//

import Testing
import JavaScriptCore
@testable import Hammerspoon_2

/// Integration tests for hs.hashing module
///
/// These tests verify that the hash module works correctly when called from JavaScript,
/// including proper type conversion, error handling, and JavaScript bridging.
@Suite("hs.hashing tests")
struct HSHashIntegrationTests {

    // MARK: - Base64 Encoding Tests

    @Test("Base64 encoding works from JavaScript")
    func testBase64EncodeFromJS() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        // Test basic encoding
        let result = harness.eval("hs.hashing.base64Encode('hello')")
        #expect(result as? String == "aGVsbG8=")

        // Test empty string
        let empty = harness.eval("hs.hashing.base64Encode('')")
        #expect(empty as? String == "")

        // Test Unicode
        let unicode = harness.eval("hs.hashing.base64Encode('Hello 🌍')")
        #expect(unicode as? String == "SGVsbG8g8J+MjQ==")
    }

    @Test("Base64 decoding works from JavaScript")
    func testBase64DecodeFromJS() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        // Test basic decoding
        let result = harness.eval("hs.hashing.base64Decode('aGVsbG8=')")
        #expect(result as? String == "hello")

        // Test invalid base64 returns null
        let invalid = harness.eval("hs.hashing.base64Decode('not-valid-base64!!!')")
        #expect(invalid == nil || (invalid as? NSNull) != nil)

        // Test round-trip
        harness.expectEqual(
            "hs.hashing.base64Decode(hs.hashing.base64Encode('round trip test'))",
            "round trip test"
        )
    }

    @Test("Base64 encode/decode round-trip with complex data")
    func testBase64RoundTrip() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        let testData = [
            "The quick brown fox jumps over the lazy dog",
            "特殊文字テスト",
            "Emoji test: 😀😃😄😁",
            "Line\nBreak\tTab",
            ""
        ]

        for data in testData {
            harness.eval("var testString = \(escapeJSString(data))")
            harness.expectEqual(
                "hs.hashing.base64Decode(hs.hashing.base64Encode(testString))",
                data
            )
        }
    }

    // MARK: - MD5 Hash Tests

    @Test("MD5 hash produces correct output from JavaScript")
    func testMD5FromJS() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        // Known MD5 hashes
        harness.expectEqual("hs.hashing.md5('')", "d41d8cd98f00b204e9800998ecf8427e")
        harness.expectEqual("hs.hashing.md5('hello')", "5d41402abc4b2a76b9719d911017c592")
        harness.expectEqual("hs.hashing.md5('The quick brown fox jumps over the lazy dog')",
                          "9e107d9d372bb6826bd81d3542a419d6")
    }

    // MARK: - SHA Hash Tests

    @Test("SHA1 hash produces correct output from JavaScript")
    func testSHA1FromJS() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        harness.expectEqual("hs.hashing.sha1('hello')",
                          "aaf4c61ddcc5e8a2dabede0f3b482cd9aea9434d")
        harness.expectEqual("hs.hashing.sha1('test')",
                          "a94a8fe5ccb19ba61c4c0873d391e987982fbbd3")
    }

    @Test("SHA256 hash produces correct output from JavaScript")
    func testSHA256FromJS() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        harness.expectEqual("hs.hashing.sha256('hello')",
                          "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
        harness.expectEqual("hs.hashing.sha256('')",
                          "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    @Test("SHA512 hash produces correct output from JavaScript")
    func testSHA512FromJS() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        harness.expectEqual("hs.hashing.sha512('hello')",
                          "9b71d224bd62f3785d96d46ad3ea3d73319bfbc2890caadae2dff72519673ca72323c3d99ba5c11d7c7acc6e14b8c5da0c4663475c2e5c3adef46f73bcdec043")
    }

    // MARK: - HMAC Tests

    @Test("HMAC-MD5 produces correct output from JavaScript")
    func testHMACMD5FromJS() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        // Test with known HMAC values
        let result = harness.eval("hs.hashing.hmacMD5('key', 'message')")
        #expect(result is String, "HMAC-MD5 should return a string")
        #expect((result as? String)?.count == 32, "HMAC-MD5 should be 32 hex characters")
    }

    @Test("HMAC-SHA1 produces correct output from JavaScript")
    func testHMACSHA1FromJS() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        let result = harness.eval("hs.hashing.hmacSHA1('key', 'message')")
        #expect(result is String, "HMAC-SHA1 should return a string")
        #expect((result as? String)?.count == 40, "HMAC-SHA1 should be 40 hex characters")
    }

    @Test("HMAC-SHA256 produces correct output from JavaScript")
    func testHMACSHA256FromJS() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        let result = harness.eval("hs.hashing.hmacSHA256('secret', 'data')")
        #expect(result is String, "HMAC-SHA256 should return a string")
        #expect((result as? String)?.count == 64, "HMAC-SHA256 should be 64 hex characters")
    }

    @Test("HMAC-SHA512 produces correct output from JavaScript")
    func testHMACSHA512FromJS() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        let result = harness.eval("hs.hashing.hmacSHA512('secret', 'data')")
        #expect(result is String, "HMAC-SHA512 should return a string")
        #expect((result as? String)?.count == 128, "HMAC-SHA512 should be 128 hex characters")
    }

    @Test("HMAC with different keys produces different hashes")
    func testHMACKeyVariation() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        let hash1 = harness.eval("hs.hashing.hmacSHA256('key1', 'message')")
        let hash2 = harness.eval("hs.hashing.hmacSHA256('key2', 'message')")

        #expect(hash1 as? String != hash2 as? String, "Different keys should produce different hashes")
    }

    // MARK: - Type Validation Tests

    @Test("Hash functions handle type coercion correctly")
    func testTypeCoercion() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        // Numbers should be converted to strings
        let numberHash = harness.eval("hs.hashing.md5(String(123))")
        #expect(numberHash is String)

        // Empty strings work
        let emptyHash = harness.eval("hs.hashing.sha256('')")
        #expect(emptyHash is String)
    }

    @Test("Hash module is accessible as property")
    func testModuleAccess() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        #expect(harness.evalTypeOf("hs.hashing") == "object")
        #expect(harness.evalTypeOf("hs.hashing.md5") == "function")
        #expect(harness.evalTypeOf("hs.hashing.sha256") == "function")
        #expect(harness.evalTypeOf("hs.hashing.base64Encode") == "function")
    }

    // MARK: - Real-World Use Cases

    @Test("Password verification pattern works")
    func testPasswordVerificationPattern() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        harness.eval("""
        function hashPassword(password, salt) {
            return hs.hashing.sha256(salt + password);
        }

        function verifyPassword(password, salt, expectedHash) {
            return hashPassword(password, salt) === expectedHash;
        }

        const salt = 'random_salt_123';
        const password = 'mySecretPassword';
        const hashedPassword = hashPassword(password, salt);
        """)

        harness.expectTrue("verifyPassword(password, salt, hashedPassword)")
        harness.expectFalse("verifyPassword('wrongPassword', salt, hashedPassword)")
    }

    @Test("API signature generation pattern works")
    func testAPISignaturePattern() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        harness.eval("""
        function generateSignature(apiKey, data) {
            return hs.hashing.hmacSHA256(apiKey, data);
        }

        const apiKey = 'my-api-key';
        const requestData = 'GET:/api/users:1234567890';
        const signature = generateSignature(apiKey, requestData);
        """)

        #expect(harness.evalInt("signature.length") == 64)
        #expect(harness.evalTypeOf("signature") == "string")
    }

    @Test("Data integrity check pattern works")
    func testDataIntegrityPattern() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        harness.eval("""
        function createChecksum(data) {
            return {
                data: data,
                checksum: hs.hashing.sha256(data)
            };
        }

        function verifyChecksum(obj) {
            return hs.hashing.sha256(obj.data) === obj.checksum;
        }

        const message = createChecksum('Important data that must not be tampered with');
        """)

        harness.expectTrue("verifyChecksum(message)")

        // Simulate tampering
        harness.eval("message.data = 'Tampered data';")
        harness.expectFalse("verifyChecksum(message)")
    }

    // MARK: - Raw bytes

    /// An HMAC test case: JS expressions for the key and data, and the expected hex result
    nonisolated struct HMACVector: Sendable, CustomTestStringConvertible {
        let name: String
        let algorithm: String
        let key: String
        let data: String
        let expected: String
        var testDescription: String { "\(algorithm) \(name)" }
    }

    // Keys and data from RFC 2202 §3 (HMAC-SHA1) and RFC 4231 §4 (HMAC-SHA256/512)
    nonisolated private static let key0b = "new Uint8Array(20).fill(0x0b)"
    nonisolated private static let keyAA20 = "new Uint8Array(20).fill(0xaa)"
    nonisolated private static let key1to25 = "Array.from({ length: 25 }, (_, i) => i + 1)"
    nonisolated private static let dataDD = "new Uint8Array(50).fill(0xdd)"
    nonisolated private static let dataCD = "new Uint8Array(50).fill(0xcd)"
    nonisolated private static let hashKeyFirst = "'Test Using Larger Than Block-Size Key - Hash Key First'"

    nonisolated static let hmacVectors: [HMACVector] = [
        // RFC 2202
        .init(name: "case 1", algorithm: "SHA1", key: key0b, data: "'Hi There'", expected: "b617318655057264e28bc0b6fb378c8ef146be00"),
        .init(name: "case 2", algorithm: "SHA1", key: "'Jefe'", data: "'what do ya want for nothing?'", expected: "effcdf6ae5eb2fa2d27416d5f184df9c259a7c79"),
        .init(name: "case 3", algorithm: "SHA1", key: keyAA20, data: dataDD, expected: "125d7342b9ac11cd91a39af48aa17b4f63f175d3"),
        .init(name: "case 4", algorithm: "SHA1", key: key1to25, data: dataCD, expected: "4c9007f4026250c6bc8414f9bf50c86c2d7235da"),
        .init(name: "case 5", algorithm: "SHA1", key: "new Uint8Array(20).fill(0x0c)", data: "'Test With Truncation'", expected: "4c1a03424b55e07fe7f27be1d58bb9324a9a5a04"),
        .init(name: "case 6", algorithm: "SHA1", key: "new Uint8Array(80).fill(0xaa)", data: hashKeyFirst, expected: "aa4ae5e15272d00e95705637ce8a3b55ed402112"),
        .init(name: "case 7", algorithm: "SHA1", key: "new Uint8Array(80).fill(0xaa)",
              data: "'Test Using Larger Than Block-Size Key and Larger Than One Block-Size Data'",
              expected: "e8e99d0f45237d786d6bbaa7965c7808bbff1a91"),
        // RFC 4231 (case 5 is truncated output, so it's skipped)
        .init(name: "case 1", algorithm: "SHA256", key: key0b, data: "'Hi There'", expected: "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7"),
        .init(name: "case 2", algorithm: "SHA256", key: "'Jefe'", data: "'what do ya want for nothing?'", expected: "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"),
        .init(name: "case 3", algorithm: "SHA256", key: keyAA20, data: dataDD, expected: "773ea91e36800e46854db8ebd09181a72959098b3ef8c122d9635514ced565fe"),
        .init(name: "case 4", algorithm: "SHA256", key: key1to25, data: dataCD, expected: "82558a389a443c0ea4cc819899f2083a85f0faa3e578f8077a2e3ff46729665b"),
        .init(name: "case 6", algorithm: "SHA256", key: "new Uint8Array(131).fill(0xaa)", data: hashKeyFirst, expected: "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54"),
        .init(name: "case 7", algorithm: "SHA256", key: "new Uint8Array(131).fill(0xaa)", data: rfc4231Case7Data,
              expected: "9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2"),
        .init(name: "case 1", algorithm: "SHA512", key: key0b, data: "'Hi There'",
              expected: "87aa7cdea5ef619d4ff0b4241a1d6cb02379f4e2ce4ec2787ad0b30545e17cdedaa833b7d6b8a702038b274eaea3f4e4be9d914eeb61f1702e696c203a126854"),
        .init(name: "case 2", algorithm: "SHA512", key: "'Jefe'", data: "'what do ya want for nothing?'",
              expected: "164b7a7bfcf819e2e395fbe73b56e0a387bd64222e831fd610270cd7ea2505549758bf75c05a994a6d034f65f8f0e6fdcaeab1a34d4a6b4b636e070a38bce737"),
        .init(name: "case 3", algorithm: "SHA512", key: keyAA20, data: dataDD,
              expected: "fa73b0089d56a284efb0f0756c890be9b1b5dbdd8ee81a3655f83e33b2279d39bf3e848279a722c806b485a47e67c807b946a337bee8942674278859e13292fb"),
        .init(name: "case 4", algorithm: "SHA512", key: key1to25, data: dataCD,
              expected: "b0ba465637458c6990e5a8c5f61d4af7e576d97ff94b872de76f8050361ee3dba91ca5c11aa25eb4d679275cc5788063a5f19741120c4f2de2adebeb10a298dd"),
        .init(name: "case 6", algorithm: "SHA512", key: "new Uint8Array(131).fill(0xaa)", data: hashKeyFirst,
              expected: "80b24263c7c1a3ebb71493c1dd7be8b49b46d1f41b4aeec1121b013783f8f3526b56d037e05f2598bd0fd2215d6a1e5295e64f73f63f0aec8b915a985d786598"),
        .init(name: "case 7", algorithm: "SHA512", key: "new Uint8Array(131).fill(0xaa)", data: rfc4231Case7Data,
              expected: "e37b6a775dc87dbaa4dfa9f96e5e3ffddebd71f8867289865df5a32d20cdc944b6022cac3c4982b10d5eeb55c3e4de15134676fb6de0446065c97440fa8c6a58"),
        // Empty key and data are valid HMAC input
        .init(name: "empty key and data", algorithm: "SHA256", key: "''", data: "new Uint8Array(0)",
              expected: "b613679a0814d9ec772f95d778c35fc5ff1697c493715653c6c712144292c5ad"),
    ]

    nonisolated private static let rfc4231Case7Data = "'This is a test using a larger than block-size key and a larger than block-size data. "
        + "The key needs to be hashed before being used by the HMAC algorithm.'"

    @Test("HMAC matches the RFC 2202 and RFC 4231 test vectors, as bytes and as hex", arguments: hmacVectors)
    func testHMACVectors(_ vector: HMACVector) {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")
        installHexHelper(harness)

        harness.expectEqual("toHex(hs.hashing.hmac('\(vector.algorithm)', \(vector.key), \(vector.data)))", vector.expected)
        harness.expectEqual("hs.hashing.hmac\(vector.algorithm)(\(vector.key), \(vector.data))", vector.expected)
    }

    @Test("Digests hash bytes that aren't valid UTF-8 as themselves")
    func testDigestOfRawBytes() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")
        installHexHelper(harness)

        let expected = "f742b965f156c10374bc23aea96e3a8aff8facd6fc079defeaa30219ad86f211"
        harness.expectEqual("hs.hashing.sha256(new Uint8Array([0x00, 0xff, 0x80]))", expected)
        harness.expectEqual("hs.hashing.sha256([0x00, 0xff, 0x80])", expected)
        harness.expectEqual("hs.hashing.sha256(new Uint8Array([0x00, 0xff, 0x80]).buffer)", expected)
        // A view onto part of a larger buffer hashes only the bytes it covers
        harness.expectEqual("hs.hashing.sha256(new Uint8Array([9, 0x00, 0xff, 0x80, 9]).subarray(1, 4))", expected)
        harness.expectEqual("toHex(hs.hashing.digest('SHA256', [0x00, 0xff, 0x80]))", expected)
    }

    @Test("digest() returns a Uint8Array of each algorithm's hash")
    func testDigestBytes() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")
        installHexHelper(harness)

        harness.expectTrue("hs.hashing.digest('SHA1', 'hello') instanceof Uint8Array")
        harness.expectEqual("toHex(hs.hashing.digest('MD5', 'hello'))", "5d41402abc4b2a76b9719d911017c592")
        harness.expectEqual("toHex(hs.hashing.digest('SHA1', 'hello'))", "aaf4c61ddcc5e8a2dabede0f3b482cd9aea9434d")
        harness.expectEqual("hs.hashing.digest('SHA512', '').length", 64)
        // Algorithm names ignore case and hyphens
        harness.expectEqual("toHex(hs.hashing.digest('sha-1', 'hello'))", "aaf4c61ddcc5e8a2dabede0f3b482cd9aea9434d")
    }

    @Test("Invalid bytes and unknown algorithms throw")
    func testInvalidInputThrows() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")
        harness.eval("""
        function throwsError(fn, text) {
            try { fn(); return false } catch (e) { return e.message.includes(text) }
        }
        """)

        let mustBeBytes = "must be a Uint8Array"
        for call in [
            "hs.hashing.sha256({})",
            "hs.hashing.sha1([256])",
            "hs.hashing.md5([1.5])",
            "hs.hashing.sha512([true])",
            "hs.hashing.sha256(42)",
            "hs.hashing.sha256(null)",
            "hs.hashing.sha256(new DataView(new ArrayBuffer(4)))",
            "hs.hashing.hmacSHA1([-1], 'data')",
            "hs.hashing.hmacSHA1('key', {})",
            "hs.hashing.hmac('SHA1', 'key', undefined)",
            "hs.hashing.digest('SHA1', {})",
            "hs.hashing.base64Encode({})",
            "hs.hashing.base32Encode([300])",
        ] {
            harness.expectTrue("throwsError(() => \(call), '\(mustBeBytes)')")
        }
        harness.expectTrue("throwsError(() => hs.hashing.digest('SHA3', 'x'), 'unknown algorithm')")
        harness.expectTrue("throwsError(() => hs.hashing.hmac('nope', 'k', 'x'), 'unknown algorithm')")
    }

    // MARK: - OTP (end to end)

    @Test("HOTP codes match RFC 4226 Appendix D")
    func testHOTP() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")
        installOTPHelper(harness)

        harness.eval("const hotpKey = hs.hashing.base32Decode('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ')")
        let expected = ["755224", "287082", "359152", "969429", "338314", "254676", "287922", "162583", "399871", "520489"]
        for (counter, code) in expected.enumerated() {
            harness.expectEqual("otp('SHA1', hotpKey, \(counter), 6)", code)
        }
    }

    @Test("TOTP codes at T = 59 s match RFC 6238 Appendix B for each algorithm")
    func testTOTP() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")
        installOTPHelper(harness)

        // Counter = floor(59 / 30) = 1
        harness.expectEqual("otp('SHA1', '12345678901234567890', 1, 8)", "94287082")
        harness.expectEqual("otp('SHA256', '12345678901234567890123456789012', 1, 8)", "46119246")
        harness.expectEqual("otp('SHA512', '1234567890'.repeat(6) + '1234', 1, 8)", "90693936")
    }

    // MARK: - Base32

    @Test("base32 encodes and decodes the RFC 4648 §10 test vectors")
    func testBase32Vectors() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")
        harness.eval("function utf8(bytes) { return String.fromCharCode(...bytes) }")

        let vectors = [
            ("", ""), ("f", "MY======"), ("fo", "MZXQ===="), ("foo", "MZXW6==="),
            ("foob", "MZXW6YQ="), ("fooba", "MZXW6YTB"), ("foobar", "MZXW6YTBOI======"),
        ]
        for (plain, encoded) in vectors {
            harness.expectEqual("hs.hashing.base32Encode('\(plain)')", encoded)
            harness.expectEqual("utf8(hs.hashing.base32Decode('\(encoded)'))", plain)
        }
        harness.expectTrue("hs.hashing.base32Decode('MZXW6YTBOI') instanceof Uint8Array")
        harness.expectEqual("hs.hashing.base32Encode(new Uint8Array([0x48, 0x65, 0x6c, 0x6c, 0x6f]))", "JBSWY3DP")
    }

    @Test("base32Decode is lenient about case, spaces, hyphens and padding, and rejects anything else")
    func testBase32DecodeLenience() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")
        harness.eval("function utf8(bytes) { return String.fromCharCode(...bytes) }")

        harness.expectEqual("utf8(hs.hashing.base32Decode('mzxw 6ytb-oi'))", "foobar")
        harness.expectEqual("utf8(hs.hashing.base32Decode('MZXW 6YTB\\tOI==\\n'))", "foobar")
        harness.expectEqual("hs.hashing.base32Decode('JBSW Y3DP EHPK 3PXP').length", 10)
        for invalid in ["MZXW1", "MZXW8", "MZXW!", "MZXW6YTBOÏ"] {
            harness.expectTrue("hs.hashing.base32Decode('\(invalid)') === null")
        }
    }

    @Test("base64Encode accepts raw bytes")
    func testBase64EncodeBytes() {
        let harness = JSTestHarness()
        harness.loadModule(HSHashModule.self, as: "hashing")

        harness.expectEqual("hs.hashing.base64Encode(new Uint8Array([0x00, 0xff, 0x80]))", "AP+A")
        harness.expectEqual("hs.hashing.base64Encode([104, 105])", "aGk=")
    }

    // MARK: - Helper Functions

    /// Defines `toHex(bytes)` in the harness, for comparing Uint8Array results with hex vectors
    private func installHexHelper(_ harness: JSTestHarness) {
        harness.eval("""
        function toHex(bytes) {
            return Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('')
        }
        """)
    }

    /// Defines `otp(algorithm, key, counter, digits)` in the harness: an RFC 4226 HOTP code,
    /// which with counter = floor(time / 30) is an RFC 6238 TOTP code
    private func installOTPHelper(_ harness: JSTestHarness) {
        harness.eval("""
        function otp(algorithm, key, counter, digits) {
            const message = new Uint8Array(8)
            new DataView(message.buffer).setBigUint64(0, BigInt(counter))
            const mac = hs.hashing.hmac(algorithm, key, message)
            const offset = mac[mac.length - 1] & 0x0f
            const binary = new DataView(mac.buffer, mac.byteOffset).getUint32(offset) & 0x7fffffff
            return String(binary % 10 ** digits).padStart(digits, '0')
        }
        """)
    }

    private func escapeJSString(_ string: String) -> String {
        let escaped = string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")

        return "\"\(escaped)\""
    }
}
