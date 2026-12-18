//
//  HSIPCEvaluationTests.swift
//  Hammerspoon 2Tests
//

import AppKit
import Foundation
import JavaScriptCore
import Testing
@testable import Hammerspoon_2

/// A 40x20 image, red on the left and blue on the right
@MainActor private func twoToneImage() -> NSImage {
    NSImage(size: NSSize(width: 40, height: 20), flipped: false) { rect in
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: rect.width / 2, height: rect.height).fill()
        NSColor.blue.setFill()
        NSRect(x: rect.width / 2, y: 0, width: rect.width / 2, height: rect.height).fill()
        return true
    }
}

@Suite("hs.ipc tests")
struct HSIPCTests {

    @Suite("hs.ipc evaluation for hs2")
    @MainActor
    struct HSIPCEvaluationTests {
        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.context.setObject(HSImage(image: twoToneImage()), forKeyedSubscript: "twoTone" as NSString)
            return harness
        }

        @Test("Strings are returned as they are, and other values as JSON, with no image")
        func plainResults() {
            let harness = makeHarness()
            let string = HSIPCBrokerConnection.evalJS("'hello'", in: harness.context)
            #expect(string.result == "hello")
            #expect(string.isError == false)
            #expect(string.imagePNG == nil)

            let array = HSIPCBrokerConnection.evalJS("[1, 2]", in: harness.context)
            #expect(array.result == "[\n  1,\n  2\n]")
            #expect(array.imagePNG == nil)

            #expect(HSIPCBrokerConnection.evalJS("undefined", in: harness.context).result == "undefined")
        }

        @Test("A thrown error is reported as an error")
        func thrownError() {
            let evaluation = HSIPCBrokerConnection.evalJS("throw new TypeError('nope')", in: makeHarness().context)
            #expect(evaluation.isError)
            #expect(evaluation.result == "TypeError: nope")
            #expect(evaluation.imagePNG == nil)
        }

        @Test("An image result is described, with a thumbnail of it")
        func imageResult() throws {
            let evaluation = HSIPCBrokerConnection.evalJS("twoTone", in: makeHarness().context)
            #expect(evaluation.isError == false)
            #expect(evaluation.result == "<HSImage: 40x20>")
            let png = try #require(evaluation.imagePNG)
            let bitmap = try #require(NSBitmapImageRep(data: png))
            // It fits, so it's drawn at 2 pixels per point
            #expect(bitmap.pixelsWide == 80)
            #expect(bitmap.pixelsHigh == 40)
        }

        @Test("The code isn't left in the context")
        func codeIsCleanedUp() {
            let harness = makeHarness()
            _ = HSIPCBrokerConnection.evalJS("1 + 1", in: harness.context)
            #expect(harness.evalTypeOf("__hs_ipc_eval") == "undefined")
        }
    }

    @Suite("hs.ipc evaluation replies")
    struct HSIPCEvaluationReplyTests {
        @Test("A reply from a host that predates thumbnails decodes with none")
        func decodesOldReply() throws {
            let json = Data(#"{"result":"2","isError":false,"wasEvaluated":true}"#.utf8)
            let reply = try JSONDecoder().decode(HSIPCEvaluationReply.self, from: json)
            #expect(reply.result == "2")
            #expect(reply.imagePNG == nil)
        }

        @Test("A thumbnail survives encoding and decoding")
        func roundTripsThumbnail() throws {
            let png = Data([0x89, 0x50, 0x4E, 0x47])
            let reply = HSIPCEvaluationReply(result: "<HSImage: 1x1>", isError: false, imagePNG: png)
            let decoded = try JSONDecoder().decode(HSIPCEvaluationReply.self, from: JSONEncoder().encode(reply))
            #expect(decoded.imagePNG == png)
        }
    }
}
