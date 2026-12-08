//
//  virtual-displays.swift
//  Adds virtual displays to the Mac it runs on, for as long as it keeps running, so tests and
//  manual checks can exercise multiple displays on machines that have only one (hs2vm guests, CI
//  runners). macOS treats them as real displays: NSScreen, CGDisplay, SkyLight's managed displays
//  and Mission Control all see them.
//
//  Usage:
//    virtual-displays [count] [--ready-file <path>]
//      count defaults to 2; 0 adds none and just waits. Once the displays are online and arranged,
//      their IDs and bounds are printed and, if given, <path> is created (it's removed at startup),
//      so scripts can wait for it.
//
//  The displays are, in order: 1280x800 to the right of the main display, 1920x1080 to its left
//  (so global coordinates go negative), then 1280x800 displays further right. Each has a stable
//  vendor/product/serial, so macOS gives it the same UUID every time.
//
//  Build (CGVirtualDisplay is private API, declared in the header next to this file):
//    swiftc -O -import-objc-header CGVirtualDisplay.h virtual-displays.swift -o virtual-displays
//

import CoreGraphics
import Foundation

struct Layout {
    let width: UInt32
    let height: UInt32
    let side: Side
    enum Side { case right, left }
}

func layout(for index: Int) -> Layout {
    switch index {
    case 0: Layout(width: 1280, height: 800, side: .right)
    case 1: Layout(width: 1920, height: 1080, side: .left)
    default: Layout(width: 1280, height: 800, side: .right)
    }
}

func makeDisplay(index: Int, layout: Layout) -> CGVirtualDisplay? {
    let descriptor = CGVirtualDisplayDescriptor()
    descriptor.queue = DispatchQueue.main
    descriptor.name = "Virtual Display \(index + 1)"
    descriptor.maxPixelsWide = layout.width
    descriptor.maxPixelsHigh = layout.height
    // About 100 DPI, so macOS doesn't consider it a Retina panel.
    descriptor.sizeInMillimeters = CGSize(width: Double(layout.width) * 0.254, height: Double(layout.height) * 0.254)
    descriptor.vendorID = 0x4853       // "HS"
    descriptor.productID = 0x3200 + UInt32(index)
    descriptor.serialNum = 0x0002_0000 + UInt32(index)
    descriptor.terminationHandler = { _, _ in
        FileHandle.standardError.write(Data("virtual-displays: display \(index + 1) was terminated\n".utf8))
        exit(1)
    }

    guard let display = CGVirtualDisplay(descriptor: descriptor) else { return nil }
    let settings = CGVirtualDisplaySettings()
    settings.hiDPI = 0
    settings.modes = [CGVirtualDisplayMode(width: layout.width, height: layout.height, refreshRate: 60)]
    guard display.apply(settings) else { return nil }
    return display
}

/// Places the displays next to the main display: right ones in a row to its right, left ones in a
/// row to its left, all top-aligned with it. Returns whether they all ended up there.
func arrange(_ displays: [(CGVirtualDisplay, Layout)]) -> Bool {
    let main = CGDisplayBounds(CGMainDisplayID())
    var right = main.maxX
    var left = main.minX
    var origins: [(CGDirectDisplayID, CGPoint)] = []
    var config: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&config) == .success else { return false }
    for (display, layout) in displays {
        let x: CGFloat
        switch layout.side {
        case .right: x = right; right += CGFloat(layout.width)
        case .left: left -= CGFloat(layout.width); x = left
        }
        guard CGConfigureDisplayOrigin(config, display.displayID, Int32(x), Int32(main.minY)) == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        origins.append((display.displayID, CGPoint(x: x, y: main.minY)))
    }
    guard CGCompleteDisplayConfiguration(config, .permanently) == .success else { return false }
    return origins.allSatisfy { CGDisplayBounds($0.0).origin == $0.1 }
}

func usage() -> Never {
    FileHandle.standardError.write(Data("usage: virtual-displays [count] [--ready-file <path>]\n".utf8))
    exit(2)
}

var count = 2
var readyFile: String?
var arguments = CommandLine.arguments.dropFirst()
while let argument = arguments.popFirst() {
    if argument == "--ready-file" {
        guard let path = arguments.popFirst() else { usage() }
        readyFile = path
    } else if let number = Int(argument), number >= 0 {
        count = number
    } else {
        usage()
    }
}
if let readyFile { try? FileManager.default.removeItem(atPath: readyFile) }

var displays: [(CGVirtualDisplay, Layout)] = []
for index in 0..<count {
    let layout = layout(for: index)
    guard let display = makeDisplay(index: index, layout: layout) else {
        FileHandle.standardError.write(Data("virtual-displays: couldn't create display \(index + 1)\n".utf8))
        exit(1)
    }
    displays.append((display, layout))
}

// Give WindowServer a moment to bring the new displays online before moving them, and try again
// for a while if they aren't ready to be moved yet.
func arrangeAndReport(attempt: Int = 1) {
    guard arrange(displays) else {
        guard attempt < 10 else {
            FileHandle.standardError.write(Data("virtual-displays: couldn't arrange the displays\n".utf8))
            exit(1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { arrangeAndReport(attempt: attempt + 1) }
        return
    }
    for (display, _) in displays {
        let bounds = CGDisplayBounds(display.displayID)
        print("display \(display.displayID): \(Int(bounds.width))x\(Int(bounds.height)) at (\(Int(bounds.minX)), \(Int(bounds.minY)))")
    }
    fflush(stdout)
    if let readyFile { FileManager.default.createFile(atPath: readyFile, contents: nil) }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 1) { arrangeAndReport() }

// The displays exist only while this process does.
withExtendedLifetime(displays) {
    dispatchMain()
}
