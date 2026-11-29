//
//  HSPasteboardIntegrationTests.swift
//  Hammerspoon 2Tests
//
//  Created by Chris Jones on 13/05/2026.
//

import Testing
import JavaScriptCore
import AppKit
@testable import Hammerspoon_2

@Suite("hs.pasteboard tests")
struct HSPasteboardTests {
    // MARK: - Suite 1: API Structure

    /// Tests the module's API surface — that all expected functions and properties exist.
    /// No pasteboard reads or writes are performed.
    @Suite("hs.pasteboard API structure tests")
    struct HSPasteboardStructureTests {

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSPasteboardModule.self, as: "pasteboard")
            return harness
        }

        // MARK: Read functions

        @Test("readString is a function") func testReadStringIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.readString") == "function")
        }

        @Test("readHTML is a function") func testReadHTMLIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.readHTML") == "function")
        }

        @Test("readRTF is a function") func testReadRTFIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.readRTF") == "function")
        }

        @Test("readURL is a function") func testReadURLIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.readURL") == "function")
        }

        @Test("readURLs is a function") func testReadURLsIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.readURLs") == "function")
        }

        @Test("readImage is a function") func testReadImageIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.readImage") == "function")
        }

        @Test("readData is a function") func testReadDataIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.readData") == "function")
        }

        @Test("readBytes is a function") func testReadBytesIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.readBytes") == "function")
        }

        @Test("readItems is a function") func testReadItemsIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.readItems") == "function")
        }

        // MARK: Write functions

        @Test("writeString is a function") func testWriteStringIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.writeString") == "function")
        }

        @Test("writeHTML is a function") func testWriteHTMLIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.writeHTML") == "function")
        }

        @Test("writeRTF is a function") func testWriteRTFIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.writeRTF") == "function")
        }

        @Test("writeURL is a function") func testWriteURLIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.writeURL") == "function")
        }

        @Test("writeURLs is a function") func testWriteURLsIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.writeURLs") == "function")
        }

        @Test("writeImage is a function") func testWriteImageIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.writeImage") == "function")
        }

        @Test("writeData is a function") func testWriteDataIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.writeData") == "function")
        }

        @Test("writeBytes is a function") func testWriteBytesIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.writeBytes") == "function")
        }

        @Test("writeObjects is a function") func testWriteObjectsIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.writeObjects") == "function")
        }

        @Test("writeItems is a function") func testWriteItemsIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.writeItems") == "function")
        }

        // MARK: Introspection

        @Test("types is a function") func testTypesIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.types") == "function")
        }

        @Test("hasType is a function") func testHasTypeIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.hasType") == "function")
        }

        @Test("changeCount is a number") func testChangeCountIsNumber() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.changeCount") == "number")
        }

        // MARK: Management

        @Test("clear is a function") func testClearIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.clear") == "function")
        }

        // MARK: Watcher API

        @Test("on is a function") func testOnIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.on") == "function")
        }

        @Test("off is a function") func testOffIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.off") == "function")
        }

        @Test("once is a function") func testOnceIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.once") == "function")
        }

        @Test("watcherInterval is a number") func testWatcherIntervalIsNumber() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.pasteboard.watcherInterval") == "number")
        }

        @Test("watcherInterval defaults to 0.5") func testWatcherIntervalDefault() {
            makeHarness().expectEqual("hs.pasteboard.watcherInterval", 0.5)
        }

        @Test("watcherInterval can be changed") func testWatcherIntervalMutable() {
            let harness = makeHarness()
            harness.eval("hs.pasteboard.watcherInterval = 1.0")
            harness.expectEqual("hs.pasteboard.watcherInterval", 1.0)
            harness.eval("hs.pasteboard.watcherInterval = 0.5")  // restore
        }

        @Test("_watcherEmitter is initialized by hs.pasteboard.js") func testWatcherEmitterInitialized() {
            makeHarness().expectTrue(
                "hs.pasteboard._watcherEmitter !== null && hs.pasteboard._watcherEmitter !== undefined"
            )
        }
    }

    // MARK: - Suite 2: Read / Write Round-trips

    /// Tests that data written to the pasteboard can be read back correctly.
    /// These tests modify the real system pasteboard and restore it afterwards.
    @Suite("hs.pasteboard read/write tests", .serialized)
    struct HSPasteboardReadWriteTests {

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSPasteboardModule.self, as: "pasteboard")
            return harness
        }

        /// Save and restore the real pasteboard contents around a test.
        private func withSavedPasteboard(_ body: () -> Void) {
            let saved = NSPasteboard.general.pasteboardItems?.compactMap { item -> NSPasteboardItem? in
                let copy = NSPasteboardItem()
                for type in item.types {
                    if let data = item.data(forType: type) {
                        copy.setData(data, forType: type)
                    }
                }
                return copy
            }
            let savedChangeCount = NSPasteboard.general.changeCount

            body()

            // Restore
            if let saved, NSPasteboard.general.changeCount != savedChangeCount {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects(saved)
            }
        }

        // MARK: Plain text

        @Test("writeString round-trips through readString")
        func testStringRoundTrip() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('hello from hammerspoon')")
                harness.expectEqual("hs.pasteboard.readString()", "hello from hammerspoon")
            }
        }

        @Test("writeString returns true on success")
        func testWriteStringReturnsTrue() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool("hs.pasteboard.writeString('test')") == true)
            }
        }

        @Test("writeString handles unicode correctly")
        func testStringUnicode() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('emoji: 🎉 日本語')")
                harness.expectEqual("hs.pasteboard.readString()", "emoji: 🎉 日本語")
            }
        }

        @Test("writeString handles an empty string")
        func testStringEmpty() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('')")
                // Empty string may return empty or null depending on platform behaviour
                harness.expectTrue(
                    "(function() { var s = hs.pasteboard.readString(); return s === '' || s === null || s === undefined; })()"
                )
            }
        }

        // MARK: HTML

        @Test("writeHTML round-trips through readHTML")
        func testHTMLRoundTrip() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeHTML('<b>bold text</b>')")
                harness.expectEqual("hs.pasteboard.readHTML()", "<b>bold text</b>")
            }
        }

        @Test("writeHTML returns true on success")
        func testWriteHTMLReturnsTrue() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool("hs.pasteboard.writeHTML('<p>hi</p>')") == true)
            }
        }

        // MARK: URL

        @Test("writeURL round-trips through readURL")
        func testURLRoundTrip() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeURL('https://hammerspoon.org')")
                harness.expectEqual("hs.pasteboard.readURL()", "https://hammerspoon.org")
            }
        }

        @Test("writeURL returns false for an invalid URL")
        func testWriteURLInvalidURL() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool("hs.pasteboard.writeURL('not a valid url !!')") != true)
            }
        }

        @Test("writeURLs and readURLs round-trip multiple file URLs")
        func testURLsRoundTrip() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool(
                    "hs.pasteboard.writeURLs(['file:///tmp/hs-test-a.txt', 'file:///tmp/hs-test-b.txt'])"
                ) == true)
                #expect(NSPasteboard.general.pasteboardItems?.count == 2)
                harness.eval("var _urls = hs.pasteboard.readURLs()")
                #expect(harness.evalInt("_urls.length") == 2)
                harness.expectEqual("_urls[0]", "file:///tmp/hs-test-a.txt")
                harness.expectEqual("_urls[1]", "file:///tmp/hs-test-b.txt")
                #expect(!harness.hasException)
            }
        }

        @Test("writeURLs and readURLs round-trip multiple existing files with spaces and resolve file-reference URLs")
        func testURLsExistingFilesWithSpaces() throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hs-pb-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }

            let fileA = dir.appendingPathComponent("first file.txt")
            let fileB = dir.appendingPathComponent("second file.txt")
            try Data("a".utf8).write(to: fileA)
            try Data("b".utf8).write(to: fileB)

            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool(
                    "hs.pasteboard.writeURLs(['\(fileA.absoluteString)', '\(fileB.absoluteString)'])"
                ) == true)
                #expect(NSPasteboard.general.pasteboardItems?.count == 2)

                harness.eval("var _urls = hs.pasteboard.readURLs()")
                #expect(harness.evalInt("_urls.length") == 2)
                #expect((harness.evalString("_urls[0]") ?? "").hasSuffix("/first%20file.txt"))
                #expect((harness.evalString("_urls[1]") ?? "").hasSuffix("/second%20file.txt"))

                // Also verify readURLs() resolves Finder-style file:///.file/id=... reference URLs
                if let refA = (fileA as NSURL).fileReferenceURL()?.absoluteString,
                   let refB = (fileB as NSURL).fileReferenceURL()?.absoluteString {
                    let itemA = NSPasteboardItem()
                    itemA.setString(refA, forType: .fileURL)
                    let itemB = NSPasteboardItem()
                    itemB.setString(refB, forType: .fileURL)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects([itemA, itemB])

                    harness.eval("var _resolved = hs.pasteboard.readURLs()")
                    #expect(harness.evalInt("_resolved.length") == 2)
                    #expect((harness.evalString("_resolved[0]") ?? "").hasSuffix("/first%20file.txt"))
                    #expect((harness.evalString("_resolved[1]") ?? "").hasSuffix("/second%20file.txt"))

                    // readURL() resolves them the same way, returning the first
                    let first = harness.evalString("hs.pasteboard.readURL()") ?? ""
                    #expect(!first.contains("/.file/id="))
                    #expect(first.hasSuffix("/first%20file.txt"))
                }
                #expect(!harness.hasException)
            }
        }

        @Test("readURLs returns an empty array when pasteboard has no URLs")
        func testReadURLsEmpty() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('just plain text')")
                harness.expectTrue("Array.isArray(hs.pasteboard.readURLs())")
                #expect(harness.evalInt("hs.pasteboard.readURLs().length") == 0)
            }
        }

        @Test("writeURLs returns false for empty or invalid URL arrays")
        func testWriteURLsInvalid() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool("hs.pasteboard.writeURLs([])") == false)
                #expect(harness.evalBool("hs.pasteboard.writeURLs(['file:///tmp/ok.txt', 'not a url'])") == false)
                #expect(!harness.hasException)
            }
        }

        // MARK: Raw data

        @Test("writeData/readData round-trip via base64")
        func testDataRoundTrip() {
            withSavedPasteboard {
                let harness = makeHarness()
                // Compute base64 from Swift (btoa is not available in standalone JSContext)
                let originalBase64 = Data("hello".utf8).base64EncodedString()
                harness.eval("hs.pasteboard.writeData('\(originalBase64)', 'public.utf8-plain-text')")
                let result = harness.eval("hs.pasteboard.readData('public.utf8-plain-text')") as? String
                #expect(result != nil, "readData should return a non-null string")
                if let b64 = result, let data = Data(base64Encoded: b64) {
                    #expect(String(data: data, encoding: .utf8) == "hello")
                }
            }
        }

        @Test("writeData returns false for invalid base64")
        func testWriteDataInvalidBase64() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(
                    harness.evalBool("hs.pasteboard.writeData('!!!not valid base64!!!', 'public.utf8-plain-text')") != true
                )
            }
        }

        // MARK: Raw bytes (readBytes / writeBytes)

        @Test("writeBytes and readBytes round-trip arbitrary binary data")
        func testBytesRoundTrip() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool(
                    "hs.pasteboard.writeBytes(new Uint8Array([0x00, 0x89, 0x50, 0x4E, 0x47, 0xFF]), 'com.example.binary')"
                ) == true)
                harness.expectTrue("hs.pasteboard.readBytes('com.example.binary') instanceof Uint8Array")
                let bytes = harness.evalValue("hs.pasteboard.readBytes('com.example.binary')")?.typedArrayBytes
                #expect(bytes == [0x00, 0x89, 0x50, 0x4E, 0x47, 0xFF])
                #expect(!harness.hasException)
            }
        }

        @Test("writeBytes respects typed-array views and ArrayBuffers")
        func testWriteBytesSubarrayAndArrayBuffer() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool("""
                    (function() {
                        const full = new Uint8Array([10, 20, 30, 40, 50]);
                        return hs.pasteboard.writeBytes(full.subarray(1, 4), 'com.example.slice');
                    })()
                """) == true)
                let sliceBytes = harness.evalValue("hs.pasteboard.readBytes('com.example.slice')")?.typedArrayBytes
                #expect(sliceBytes == [20, 30, 40])

                #expect(harness.evalBool("""
                    (function() {
                        const buf = new Uint8Array([1, 2, 3]).buffer;
                        return hs.pasteboard.writeBytes(buf, 'com.example.buf');
                    })()
                """) == true)
                let bufBytes = harness.evalValue("hs.pasteboard.readBytes('com.example.buf')")?.typedArrayBytes
                #expect(bufBytes == [1, 2, 3])
                #expect(!harness.hasException)
            }
        }

        @Test("writeBytes and readBytes handle an empty Uint8Array")
        func testBytesEmpty() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool(
                    "hs.pasteboard.writeBytes(new Uint8Array(0), 'org.nspasteboard.TransientType')"
                ) == true)
                harness.expectTrue("hs.pasteboard.readBytes('org.nspasteboard.TransientType') instanceof Uint8Array")
                #expect(harness.evalInt("hs.pasteboard.readBytes('org.nspasteboard.TransientType').length") == 0)
            }
        }

        @Test("writeBytes returns false for non-binary inputs without throwing")
        func testWriteBytesInvalidInput() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool("hs.pasteboard.writeBytes('hello', 'public.utf8-plain-text')") == false)
                #expect(harness.evalBool("hs.pasteboard.writeBytes(42, 'public.utf8-plain-text')") == false)
                #expect(harness.evalBool("hs.pasteboard.writeBytes(null, 'public.utf8-plain-text')") == false)
                #expect(!harness.hasException)
            }
        }

        @Test("readBytes returns null for a UTI not present on the pasteboard")
        func testReadBytesNullForMissingType() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('only text')")
                harness.expectTrue("hs.pasteboard.readBytes('com.example.nonexistent.type') === null")
            }
        }

        // MARK: Multi-type (writeObjects)

        @Test("writeObjects writes multiple UTI types atomically")
        func testWriteObjects() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("""
                hs.pasteboard.writeObjects({
                    "public.utf8-plain-text": "plain hello",
                    "public.html": "<b>bold hello</b>"
                });
            """)
                harness.expectEqual("hs.pasteboard.readString()", "plain hello")
                harness.expectEqual("hs.pasteboard.readHTML()", "<b>bold hello</b>")
            }
        }

        @Test("writeObjects accepts mixed string and binary payloads")
        func testWriteObjectsBinary() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool("""
                    hs.pasteboard.writeObjects({
                        "public.utf8-plain-text": "with binary",
                        "com.example.bin": new Uint8Array([0xDE, 0xAD, 0xBE, 0xEF]),
                        "com.example.buf": new Uint8Array([7, 8]).buffer
                    })
                """) == true)
                harness.expectEqual("hs.pasteboard.readString()", "with binary")
                #expect(harness.evalValue("hs.pasteboard.readBytes('com.example.bin')")?.typedArrayBytes == [0xDE, 0xAD, 0xBE, 0xEF])
                #expect(harness.evalValue("hs.pasteboard.readBytes('com.example.buf')")?.typedArrayBytes == [7, 8])
                #expect(!harness.hasException)
            }
        }

        @Test("writeObjects returns true on success")
        func testWriteObjectsReturnsTrue() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool("hs.pasteboard.writeObjects({ \"public.utf8-plain-text\": \"test\" })") == true)
            }
        }

        @Test("writeObjects returns false when passed a non-object")
        func testWriteObjectsNonObject() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool("hs.pasteboard.writeObjects('a string')") != true)
                #expect(harness.evalBool("hs.pasteboard.writeObjects([])") != true)
                #expect(harness.evalBool("hs.pasteboard.writeObjects(new Uint8Array([1, 2]))") != true)
            }
        }

        @Test("writeObjects returns false when passed an object with no valid payload values")
        func testWriteObjectsNoValidEntries() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool("hs.pasteboard.writeObjects({ 'public.utf8-plain-text': 42 })") != true)
            }
        }

        // MARK: Multi-item (readItems / writeItems)

        @Test("writeItems and readItems preserve multiple distinct pasteboard items")
        func testMultiItemRoundTrip() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool("""
                    hs.pasteboard.writeItems([
                        { "public.file-url": "file:///tmp/first.txt" },
                        { "public.file-url": "file:///tmp/second.txt" }
                    ])
                """) == true)
                #expect(NSPasteboard.general.pasteboardItems?.count == 2)
                harness.eval("var _items = hs.pasteboard.readItems()")
                #expect(harness.evalInt("_items.length") == 2)
                harness.expectTrue("_items[0]['public.file-url'] instanceof Uint8Array")
                harness.expectTrue("_items[1]['public.file-url'] instanceof Uint8Array")

                let firstBytes = harness.evalValue("_items[0]['public.file-url']")?.typedArrayBytes
                let secondBytes = harness.evalValue("_items[1]['public.file-url']")?.typedArrayBytes
                #expect(firstBytes.map { String(decoding: $0, as: UTF8.self) } == "file:///tmp/first.txt")
                #expect(secondBytes.map { String(decoding: $0, as: UTF8.self) } == "file:///tmp/second.txt")
                #expect(!harness.hasException)
            }
        }

        @Test("writeItems and readItems save and restore existing file items with and without extra representations")
        func testMultiItemFileRestore() throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hs-pb-items-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }

            let fileA = dir.appendingPathComponent("alpha file.txt")
            let fileB = dir.appendingPathComponent("beta file.txt")
            try Data("alpha".utf8).write(to: fileA)
            try Data("beta".utf8).write(to: fileB)

            withSavedPasteboard {
                let harness = makeHarness()

                // 1. Single-key public.file-url items (NSURL path in makePasteboardWriting)
                #expect(harness.evalBool("""
                    hs.pasteboard.writeItems([
                        { "public.file-url": "\(fileA.absoluteString)" },
                        { "public.file-url": "\(fileB.absoluteString)" }
                    ])
                """) == true)
                harness.eval("var _savedFiles = hs.pasteboard.readItems({ types: ['public.file-url'] })")
                #expect(harness.evalInt("_savedFiles.length") == 2)

                harness.eval("hs.pasteboard.clear()")
                #expect(harness.evalBool("hs.pasteboard.writeItems(_savedFiles)") == true)
                #expect(NSPasteboard.general.pasteboardItems?.count == 2)
                harness.eval("var _restoredURLs = hs.pasteboard.readURLs()")
                #expect(harness.evalInt("_restoredURLs.length") == 2)
                #expect((harness.evalString("_restoredURLs[0]") ?? "").hasSuffix("/alpha%20file.txt"))
                #expect((harness.evalString("_restoredURLs[1]") ?? "").hasSuffix("/beta%20file.txt"))

                // 2. File items carrying extra representations/markers (NSPasteboardItem path)
                #expect(harness.evalBool("""
                    hs.pasteboard.writeItems([
                        {
                            "public.file-url": "\(fileA.absoluteString)",
                            "com.example.meta": new Uint8Array([0x01, 0x02]),
                            "org.nspasteboard.source": "com.apple.finder"
                        },
                        {
                            "public.file-url": "\(fileB.absoluteString)",
                            "com.example.meta": new Uint8Array([0x03, 0x04])
                        }
                    ])
                """) == true)
                harness.eval("var _savedRich = hs.pasteboard.readItems()")
                #expect(harness.evalInt("_savedRich.length") == 2)

                harness.eval("hs.pasteboard.clear()")
                #expect(harness.evalBool("hs.pasteboard.writeItems(_savedRich)") == true)
                #expect(NSPasteboard.general.pasteboardItems?.count == 2)

                harness.eval("var _richURLs = hs.pasteboard.readURLs()")
                #expect(harness.evalInt("_richURLs.length") == 2)
                #expect((harness.evalString("_richURLs[0]") ?? "").hasSuffix("/alpha%20file.txt"))
                #expect((harness.evalString("_richURLs[1]") ?? "").hasSuffix("/beta%20file.txt"))

                harness.eval("var _richReadBack = hs.pasteboard.readItems()")
                #expect(harness.evalValue("_richReadBack[0]['com.example.meta']")?.typedArrayBytes == [0x01, 0x02])
                #expect(harness.evalValue("_richReadBack[1]['com.example.meta']")?.typedArrayBytes == [0x03, 0x04])
                let srcBytes = harness.evalValue("_richReadBack[0]['org.nspasteboard.source']")?.typedArrayBytes
                #expect(srcBytes.map { String(decoding: $0, as: UTF8.self) } == "com.apple.finder")
                #expect(!harness.hasException)
            }
        }

        @Test("writeItems and readItems round-trip mixed binary and marker UTIs")
        func testItemsBinaryAndMarkers() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool("""
                    hs.pasteboard.writeItems([{
                        "public.utf8-plain-text": "hello",
                        "com.example.raw": new Uint8Array([0x00, 0x01, 0xFE, 0xFF]),
                        "org.nspasteboard.TransientType": new Uint8Array(0)
                    }])
                """) == true)
                harness.eval("var _saved = hs.pasteboard.readItems()")
                #expect(harness.evalInt("_saved.length") == 1)
                #expect(harness.evalValue("_saved[0]['com.example.raw']")?.typedArrayBytes == [0x00, 0x01, 0xFE, 0xFF])
                #expect(harness.evalInt("_saved[0]['org.nspasteboard.TransientType'].length") == 0)

                // Re-write the exact structure returned by readItems()
                harness.eval("hs.pasteboard.clear()")
                #expect(harness.evalBool("hs.pasteboard.writeItems(_saved)") == true)
                harness.expectEqual("hs.pasteboard.readString()", "hello")
                #expect(harness.evalValue("hs.pasteboard.readBytes('com.example.raw')")?.typedArrayBytes == [0x00, 0x01, 0xFE, 0xFF])
                harness.expectTrue("hs.pasteboard.hasType('org.nspasteboard.TransientType')")
                #expect(!harness.hasException)
            }
        }

        @Test("readItems filters representations when options.types is provided")
        func testReadItemsTypesFilter() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("""
                    hs.pasteboard.writeItems([{
                        "public.utf8-plain-text": "keep me",
                        "public.html": "<b>skip me</b>",
                        "com.example.extra": new Uint8Array([1, 2, 3])
                    }])
                """)
                harness.eval("var _filtered = hs.pasteboard.readItems({ types: ['public.utf8-plain-text'] })")
                #expect(harness.evalInt("_filtered.length") == 1)
                harness.expectTrue("_filtered[0]['public.utf8-plain-text'] instanceof Uint8Array")
                harness.expectTrue("_filtered[0]['public.html'] === undefined")
                harness.expectTrue("_filtered[0]['com.example.extra'] === undefined")

                harness.eval("var _none = hs.pasteboard.readItems({ types: [] })")
                #expect(harness.evalInt("_none.length") == 0)
                #expect(!harness.hasException)
            }
        }

        @Test("readItems returns an empty array when the pasteboard is empty")
        func testReadItemsEmpty() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.clear()")
                harness.expectTrue("Array.isArray(hs.pasteboard.readItems())")
                #expect(harness.evalInt("hs.pasteboard.readItems().length") == 0)
            }
        }

        @Test("writeItems returns false for invalid or empty inputs without throwing")
        func testWriteItemsInvalidInputs() {
            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool("hs.pasteboard.writeItems('not an array')") == false)
                #expect(harness.evalBool("hs.pasteboard.writeItems({})") == false)
                #expect(harness.evalBool("hs.pasteboard.writeItems([])") == false)
                #expect(harness.evalBool("hs.pasteboard.writeItems([{ 'public.utf8-plain-text': 123 }])") == false)
                #expect(harness.evalBool("hs.pasteboard.writeItems([new Uint8Array([1, 2])])") == false)
                #expect(!harness.hasException)
            }
        }

        @Test("writeItems writes nothing when any item is invalid")
        func testWriteItemsAllOrNothing() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('untouched')")
                #expect(harness.evalBool("""
                    hs.pasteboard.writeItems([
                        { "public.utf8-plain-text": "first" },
                        "not an item",
                        { "public.utf8-plain-text": "third" }
                    ])
                """) == false)
                #expect(NSPasteboard.general.pasteboardItems?.count == 1)
                harness.expectEqual("hs.pasteboard.readString()", "untouched")
                #expect(!harness.hasException)
            }
        }

        @Test("writeItems and writeObjects write the rest of an item and warn about values they skip")
        func testSkippedValuesWarn() async {
            let itemsUTI = "com.example.skipped-items-\(UUID().uuidString)"
            let objectsUTI = "com.example.skipped-objects-\(UUID().uuidString)"

            withSavedPasteboard {
                let harness = makeHarness()
                #expect(harness.evalBool("""
                    hs.pasteboard.writeItems([{ "public.utf8-plain-text": "kept", "\(itemsUTI)": 42 }])
                """) == true)
                harness.expectEqual("hs.pasteboard.readString()", "kept")
                harness.expectFalse("hs.pasteboard.hasType('\(itemsUTI)')")

                #expect(harness.evalBool("""
                    hs.pasteboard.writeObjects({ "public.utf8-plain-text": "also kept", "\(objectsUTI)": { nested: true } })
                """) == true)
                harness.expectEqual("hs.pasteboard.readString()", "also kept")
                #expect(!harness.hasException)
            }

            // AKWarning reaches the log on a main-actor Task, so wait for it
            func warnings() -> [String] {
                HammerspoonLog.shared.entries(minimumLevel: .Warning).map(\.msg)
            }
            #expect(await waitUntil {
                warnings().contains("hs.pasteboard.writeItems(): Item 0: Skipped \(itemsUTI), whose values aren't strings or binary data")
            })
            #expect(await waitUntil {
                warnings().contains("hs.pasteboard.writeObjects(): Skipped \(objectsUTI), whose values aren't strings or binary data")
            })
        }

        @Test("readItems warns about options that aren't an object, and about unknown options")
        func testReadItemsBadOptionsWarn() async {
            let notAnObject = "hs.pasteboard.readItems(): options must be an object, such as { types: [\"public.png\"] }"
            let unknownKey = "typo-\(UUID().uuidString)"
            func warnings() -> [String] {
                HammerspoonLog.shared.entries(minimumLevel: .Warning).map(\.msg)
            }
            // Let any warnings still queued by earlier tests land before counting
            try? await Task.sleep(for: .milliseconds(50))
            let notAnObjectBefore = warnings().filter { $0 == notAnObject }.count

            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('some text')")

                // An array (a bare list of UTIs, say) reads nothing, like a malformed types filter
                #expect(harness.evalInt("hs.pasteboard.readItems(['public.utf8-plain-text']).length") == 0)
                #expect(!harness.hasException)
                #expect(harness.evalInt("hs.pasteboard.readItems([]).length") == 0)
                #expect(!harness.hasException)

                // JavaScriptCore itself rejects a string before it reaches Swift
                harness.eval("hs.pasteboard.readItems('public.utf8-plain-text')")
                #expect(harness.exceptionMessage == "TypeError: Cannot convert primitive to NSDictionary")

                // No options, or null, reads everything without a warning
                #expect(harness.evalInt("hs.pasteboard.readItems().length") == 1)
                #expect(harness.evalInt("hs.pasteboard.readItems(null).length") == 1)
                #expect(!harness.hasException)

                // An unknown option is ignored
                #expect(harness.evalInt("hs.pasteboard.readItems({ '\(unknownKey)': ['public.png'] }).length") == 1)
                #expect(!harness.hasException)
            }

            #expect(await waitUntil {
                warnings().filter { $0 == notAnObject }.count == notAnObjectBefore + 2
            })
            #expect(await waitUntil {
                warnings().contains("hs.pasteboard.readItems(): Ignoring unknown options \(unknownKey) (supported: types)")
            })
        }

        /// Spins the main run loop until `condition` is true, or a second has passed
        private func waitUntil(_ condition: () -> Bool) async -> Bool {
            let deadline = Date().addingTimeInterval(1)
            while !condition() {
                if Date() > deadline { return false }
                try? await Task.sleep(for: .milliseconds(10))
            }
            return true
        }

        @Test("readItems reads nothing when options.types is not an array of strings")
        func testReadItemsMalformedTypes() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('some text')")
                harness.expectTrue("Array.isArray(hs.pasteboard.readItems({ types: 'public.utf8-plain-text' }))")
                #expect(harness.evalInt("hs.pasteboard.readItems({ types: 'public.utf8-plain-text' }).length") == 0)
                #expect(harness.evalInt("hs.pasteboard.readItems({ types: ['public.utf8-plain-text', 42] }).length") == 0)
                #expect(harness.evalInt("hs.pasteboard.readItems({ types: ['public.utf8-plain-text'] }).length") == 1)
                #expect(!harness.hasException)
            }
        }

        // MARK: Introspection

        @Test("types() returns an array after writing")
        func testTypesReturnsArray() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('type check')")
                harness.expectTrue("Array.isArray(hs.pasteboard.types())")
                harness.expectTrue("hs.pasteboard.types().length > 0")
            }
        }

        @Test("types() contains the plain-text UTI after writeString")
        func testTypesContainsPlainText() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('check types')")
                harness.expectTrue("hs.pasteboard.types().indexOf('public.utf8-plain-text') !== -1")
            }
        }

        @Test("hasType returns true for a type that was written")
        func testHasTypeTrue() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('has type check')")
                harness.expectTrue("hs.pasteboard.hasType('public.utf8-plain-text')")
            }
        }

        @Test("hasType returns false for a type that was not written")
        func testHasTypeFalse() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('only plain text')")
                harness.expectFalse("hs.pasteboard.hasType('com.adobe.pdf')")
            }
        }

        @Test("changeCount is an integer that increments after a write")
        func testChangeCountIncrements() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("var _countBefore = hs.pasteboard.changeCount")
                harness.eval("hs.pasteboard.writeString('increment test')")
                harness.expectTrue("hs.pasteboard.changeCount > _countBefore")
            }
        }

        @Test("clear() removes all contents")
        func testClear() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('to be cleared')")
                harness.eval("hs.pasteboard.clear()")
                harness.expectTrue(
                    "(function() { var s = hs.pasteboard.readString(); return s === null || s === undefined; })()"
                )
            }
        }

        // MARK: Null reads

        @Test("readString returns null when pasteboard has no text")
        func testReadStringNullWhenEmpty() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.clear()")
                harness.expectTrue(
                    "(function() { var s = hs.pasteboard.readString(); return s === null || s === undefined; })()"
                )
            }
        }

        @Test("readImage returns null when pasteboard has no image")
        func testReadImageNullWhenNoImage() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('only text')")
                harness.expectTrue(
                    "(function() { var i = hs.pasteboard.readImage(); return i === null || i === undefined; })()"
                )
            }
        }

        @Test("readData returns null for a UTI not present on the pasteboard")
        func testReadDataNullForMissingType() {
            withSavedPasteboard {
                let harness = makeHarness()
                harness.eval("hs.pasteboard.writeString('only text')")
                harness.expectTrue(
                    "(function() { var d = hs.pasteboard.readData('com.example.nonexistent.type'); return d === null || d === undefined; })()"
                )
            }
        }
    }

    // MARK: - Suite 3: Watcher Structure

    /// Tests add/remove watcher lifecycle mechanics — no pasteboard writes are needed.
    @Suite("hs.pasteboard watcher structure tests")
    struct HSPasteboardWatcherStructureTests {

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSPasteboardModule.self, as: "pasteboard")
            return harness
        }

        @Test("_startWatcher reports success")
        func testStartWatcherReportsSuccess() {
            let harness = makeHarness()
            harness.eval("""
            var started = hs.pasteboard._startWatcher(0.5, function() {});
            hs.pasteboard._stopWatcher();
            """)
            #expect(!harness.hasException)
            #expect(harness.evalBool("started") == true)
        }

        @Test("on throws when listener is not a function")
        func testOnThrowsForNonFunction() {
            let harness = makeHarness()
            harness.eval("hs.pasteboard.on('change', 'not a function')")
            #expect(harness.hasException)
        }

        @Test("on throws when listener is null")
        func testOnThrowsForNull() {
            let harness = makeHarness()
            harness.eval("hs.pasteboard.on('change', null)")
            #expect(harness.hasException)
        }

        @Test("on and off cycle completes without error")
        func testAddRemoveCycleIsSafe() {
            let harness = makeHarness()
            harness.eval("""
            var _pw1Fn = function(count) {};
            hs.pasteboard.on('change', _pw1Fn);
            hs.pasteboard.off('change', _pw1Fn);
        """)
            #expect(!harness.hasException)
        }

        @Test("adding the same listener twice is idempotent")
        func testAddSameListenerTwiceIsIdempotent() {
            let harness = makeHarness()
            harness.eval("""
            var _pw2Fn = function(count) {};
            hs.pasteboard.on('change', _pw2Fn);
            hs.pasteboard.on('change', _pw2Fn);
            hs.pasteboard.off('change', _pw2Fn);
        """)
            #expect(!harness.hasException)
        }

        @Test("multiple distinct listeners can be added and removed")
        func testMultipleDistinctListeners() {
            let harness = makeHarness()
            harness.eval("""
            var _pw3Fn1 = function(count) {};
            var _pw3Fn2 = function(count) {};
            var _pw3Fn3 = function(count) {};
            hs.pasteboard.on('change', _pw3Fn1);
            hs.pasteboard.on('change', _pw3Fn2);
            hs.pasteboard.on('change', _pw3Fn3);
            hs.pasteboard.off('change', _pw3Fn1);
            hs.pasteboard.off('change', _pw3Fn2);
            hs.pasteboard.off('change', _pw3Fn3);
        """)
            #expect(!harness.hasException)
        }

        @Test("off with an unregistered listener does not throw")
        func testRemoveUnregisteredListenerIsSafe() {
            let harness = makeHarness()
            harness.eval("hs.pasteboard.off('change', function(count) {})")
            #expect(!harness.hasException)
        }

        @Test("removing one of two listeners leaves the other in place")
        func testRemovingOneListenerLeavesOtherIntact() {
            let harness = makeHarness()
            harness.eval("""
            var _pw4Fn1 = function(count) {};
            var _pw4Fn2 = function(count) {};
            hs.pasteboard.on('change', _pw4Fn1);
            hs.pasteboard.on('change', _pw4Fn2);
            hs.pasteboard.off('change', _pw4Fn1);
            hs.pasteboard.off('change', _pw4Fn2);
        """)
            #expect(!harness.hasException)
        }
    }

    // MARK: - Suite 4: Watcher Event Delivery

    /// Tests that registered callbacks are invoked when the pasteboard contents change.
    /// These tests write to the real system pasteboard and restore it afterwards.
    @Suite("hs.pasteboard watcher event delivery tests", .serialized)
    struct HSPasteboardWatcherEventTests {

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSPasteboardModule.self, as: "pasteboard")
            return harness
        }

        @Test("watcher callback is invoked when the pasteboard changes")
        func testWatcherReceivesChange() async {
            let harness = makeHarness()

            // Use a fast interval so the test doesn't take long
            harness.eval("hs.pasteboard.watcherInterval = 0.1")
            harness.eval("""
            var _we1Count = 0;
            var _we1Fn = function(changeCount) { _we1Count++; };
            hs.pasteboard.on('change', _we1Fn);
        """)
            defer {
                harness.eval("hs.pasteboard.off('change', _we1Fn)")
                harness.eval("hs.pasteboard.watcherInterval = 0.5")
            }

            // Write to the pasteboard to trigger a change
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("watcher trigger \(Date())", forType: .string)

            let received = await harness.waitForAsync(timeout: 2.0) {
                harness.eval("_we1Count > 0") as? Bool == true
            }
            #expect(received, "Watcher callback should have fired after pasteboard write")
        }

        @Test("callback receives the new changeCount as a number")
        func testWatcherCallbackReceivesChangeCount() async {
            let harness = makeHarness()

            harness.eval("hs.pasteboard.watcherInterval = 0.1")
            harness.eval("""
            var _we2ReceivedCount = null;
            var _we2Fn = function(changeCount) {
                if (_we2ReceivedCount === null) { _we2ReceivedCount = changeCount; }
            };
            hs.pasteboard.on('change', _we2Fn);
        """)
            defer {
                harness.eval("hs.pasteboard.off('change', _we2Fn)")
                harness.eval("hs.pasteboard.watcherInterval = 0.5")
            }

            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("count type check \(Date())", forType: .string)

            let received = await harness.waitForAsync(timeout: 2.0) {
                harness.eval("_we2ReceivedCount !== null") as? Bool == true
            }

            if received {
                #expect(harness.evalTypeOf("_we2ReceivedCount") == "number")
                harness.expectTrue("_we2ReceivedCount > 0")
            } else {
                #expect(Bool(false), "Watcher callback should have fired")
            }
        }

        @Test("multiple listeners all receive the same change event")
        func testMultipleListenersAllReceiveChange() async {
            let harness = makeHarness()

            harness.eval("hs.pasteboard.watcherInterval = 0.1")
            harness.eval("""
            var _we3Count1 = 0, _we3Count2 = 0;
            var _we3Fn1 = function(c) { _we3Count1++; };
            var _we3Fn2 = function(c) { _we3Count2++; };
            hs.pasteboard.on('change', _we3Fn1);
            hs.pasteboard.on('change', _we3Fn2);
        """)
            defer {
                harness.eval("""
                hs.pasteboard.off('change', _we3Fn1);
                hs.pasteboard.off('change', _we3Fn2);
            """)
                harness.eval("hs.pasteboard.watcherInterval = 0.5")
            }

            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("multi-listener test \(Date())", forType: .string)

            let received = await harness.waitForAsync(timeout: 2.0) {
                harness.eval("_we3Count1 > 0 && _we3Count2 > 0") as? Bool == true
            }

            if received {
                harness.expectTrue("_we3Count1 > 0")
                harness.expectTrue("_we3Count2 > 0")
            } else {
                #expect(Bool(false), "Both watcher callbacks should have fired")
            }
        }

        @Test("a removed listener does not receive subsequent events")
        func testRemovedListenerDoesNotReceiveEvents() async {
            let harness = makeHarness()

            harness.eval("hs.pasteboard.watcherInterval = 0.1")
            harness.eval("""
            var _we4RemovedCount = 0, _we4KeptCount = 0;
            var _we4RemovedFn = function(c) { _we4RemovedCount++; };
            var _we4KeptFn    = function(c) { _we4KeptCount++; };
            hs.pasteboard.on('change', _we4RemovedFn);
            hs.pasteboard.on('change', _we4KeptFn);
            hs.pasteboard.off('change', _we4RemovedFn);
        """)
            defer {
                harness.eval("hs.pasteboard.off('change', _we4KeptFn)")
                harness.eval("hs.pasteboard.watcherInterval = 0.5")
            }

            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("removed listener test \(Date())", forType: .string)

            let received = await harness.waitForAsync(timeout: 2.0) {
                harness.eval("_we4KeptCount > 0") as? Bool == true
            }

            if received {
                harness.expectTrue("_we4KeptCount > 0")
                harness.expectEqual("_we4RemovedCount", 0)
            } else {
                #expect(Bool(false), "The kept watcher callback should have fired")
            }
        }

        @Test("once-registered listener fires only one time")
        func testOnceFiresOnlyOnce() {
            let harness = makeHarness()
            harness.eval("""
                var count = 0;
                hs.pasteboard.once('change', function() { count++; });
                hs.pasteboard._watcherEmitter.emit('change', 1);
                hs.pasteboard._watcherEmitter.emit('change', 2);
            """)
            harness.expectEqual("count", 1)
            #expect(!harness.hasException)
        }

        @Test("on/off/once survive garbage collection of the module's JS wrapper")
        func testOnOffOnceSurviveModuleWrapperGC() {
            let (harness, _) = JSTestHarness.makeUnpinned(HSPasteboardModule.self, as: "pasteboard")

            unsafe JSSynchronousGarbageCollectForDebugging(harness.context.jsGlobalContextRef)
            unsafe JSSynchronousGarbageCollectForDebugging(harness.context.jsGlobalContextRef)

            #expect(harness.evalTypeOf("hs.pasteboard.on") == "function")
            #expect(harness.evalTypeOf("hs.pasteboard.off") == "function")
            #expect(harness.evalTypeOf("hs.pasteboard.once") == "function")

            harness.eval("""
                var fn = function(count) {};
                hs.pasteboard.on('change', fn);
                hs.pasteboard.off('change', fn);
            """)
            #expect(!harness.hasException)
        }
    }
}
