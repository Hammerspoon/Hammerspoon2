//
//  HSImageThumbnailTests.swift
//  Hammerspoon 2Tests
//

import AppKit
import Foundation
import Testing
@testable import Hammerspoon_2

@Suite("Image thumbnails")
@MainActor
struct HSImageThumbnailTests {
    /// A 40x20 image, red on the left and blue on the right
    private func twoToneImage() -> NSImage {
        NSImage(size: NSSize(width: 40, height: 20), flipped: false) { rect in
            NSColor.red.setFill()
            NSRect(x: 0, y: 0, width: rect.width / 2, height: rect.height).fill()
            NSColor.blue.setFill()
            NSRect(x: rect.width / 2, y: 0, width: rect.width / 2, height: rect.height).fill()
            return true
        }
    }

    @Test("Images that fit are drawn at 2 pixels per point")
    func fitsAtTwoPixelsPerPoint() throws {
        let image = HSImage(image: twoToneImage())
        let bitmap = try #require(image.thumbnailPNGData(maxPixelSize: 256).flatMap(NSBitmapImageRep.init(data:)))
        #expect(bitmap.pixelsWide == 80)
        #expect(bitmap.pixelsHigh == 40)
    }

    @Test("Large images are scaled down to fit, keeping their aspect ratio")
    func scalesDown() throws {
        let image = HSImage(image: twoToneImage())
        let bitmap = try #require(image.thumbnailPNGData(maxPixelSize: 10).flatMap(NSBitmapImageRep.init(data:)))
        #expect(bitmap.pixelsWide == 10)
        #expect(bitmap.pixelsHigh == 5)
        // The left half is still red, and the right blue
        let left = try #require(bitmap.colorAt(x: 1, y: 2)?.usingColorSpace(.sRGB))
        let right = try #require(bitmap.colorAt(x: 8, y: 2)?.usingColorSpace(.sRGB))
        #expect(left.redComponent > 0.9 && left.blueComponent < 0.1)
        #expect(right.blueComponent > 0.9 && right.redComponent < 0.1)
    }

    @Test("Empty images have no thumbnail")
    func emptyImage() {
        #expect(HSImage(image: NSImage(size: .zero)).thumbnailPNGData(maxPixelSize: 10) == nil)
    }

    @Test("The Console makes thumbnails of image results only")
    func consoleResultThumbnail() throws {
        let harness = JSTestHarness()
        harness.context.setObject(HSImage(image: twoToneImage()), forKeyedSubscript: "twoTone" as NSString)
        let image = try #require(harness.context.evaluateScript("twoTone"))
        let bitmap = try #require(ConsoleView.thumbnail(of: image).flatMap(NSBitmapImageRep.init(data:)))
        #expect(bitmap.pixelsWide == 80)
        #expect(ConsoleView.thumbnail(of: try #require(harness.context.evaluateScript("({width: 1})"))) == nil)
        #expect(ConsoleView.thumbnail(of: try #require(harness.context.evaluateScript("'hello'"))) == nil)
    }
}
