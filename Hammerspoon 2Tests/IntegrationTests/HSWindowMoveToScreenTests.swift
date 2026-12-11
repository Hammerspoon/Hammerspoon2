//
//  HSWindowMoveToScreenTests.swift
//  Hammerspoon 2Tests
//

import Testing
import AppKit
import AXSwift
@testable import Hammerspoon_2

/// Tests for `HSWindow.moveToScreen()` (#608)
@Suite("hs.window moveToScreen()")
struct HSWindowMoveToScreenTests {
    /// A 1000x800 screen at the origin, and a 2000x1000 one to its right
    private static let small = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private static let large = CGRect(x: 1000, y: 0, width: 2000, height: 1000)

    @Test("the window keeps its place on the screen, and is scaled with it")
    func testResizeScalesWithScreen() {
        // The left half of the small screen becomes the left half of the large one
        let frame = HSWindow.frame(CGRect(x: 0, y: 0, width: 500, height: 800), movedFrom: Self.small, to: Self.large,
                                   resize: true, ensureInBounds: false)
        #expect(frame == CGRect(x: 1000, y: 0, width: 1000, height: 1000))
    }

    @Test("without resizing, the window keeps its size and its centre keeps its place")
    func testNoResizeKeepsSize() {
        // Centred on the small screen, so centred on the large one
        let frame = HSWindow.frame(CGRect(x: 300, y: 300, width: 400, height: 200), movedFrom: Self.small, to: Self.large,
                                   resize: false, ensureInBounds: false)
        #expect(frame == CGRect(x: 1800, y: 400, width: 400, height: 200))
    }

    @Test("ensureInBounds shrinks and moves the window inside the screen")
    func testEnsureInBounds() {
        // Too big for the small screen, and hanging off its bottom-right corner
        let frame = HSWindow.frame(CGRect(x: 2500, y: 900, width: 1200, height: 300), movedFrom: Self.large, to: Self.small,
                                   resize: false, ensureInBounds: true)
        #expect(frame == CGRect(x: 0, y: 500, width: 1000, height: 300))
    }

    @Test("moving to the same screen leaves the window where it is")
    func testSameScreenIsUnchanged() {
        let original = CGRect(x: 1234, y: 56, width: 789, height: 321)
        for resize in [true, false] {
            #expect(HSWindow.frame(original, movedFrom: Self.large, to: Self.large, resize: resize, ensureInBounds: false) == original)
        }
    }

    /// Moves a real window of the test app. Its window can't be resized, so this doesn't resize it.
    @Suite("hs.window moveToScreen() on a real window", .serialized,
           .disabled(if: !AXIsProcessTrusted(), "Accessibility permission not granted"),
           .testApp)
    struct RealWindowTests {
        init() async {
            await JSTestHarness.drainMainActorQueue()
        }

        @Test("moveToScreen() with ensureInBounds brings a window hanging off its screen back on to it")
        func testBringsWindowOnScreen() throws {
            TestAppControl.showCurrentTest()
            let pid = try #require(TestAppControl.pid)
            let app = try #require(NSRunningApplication(processIdentifier: pid))
            let win = try #require(HSApplication(runningApplication: app).allWindows.first)
            try #require(win.id > 0)

            let harness = JSTestHarness()
            harness.loadModule(HSWindowModule.self, as: "window")
            harness.context.setObject(win, forKeyedSubscript: "testWin" as NSString)

            let screenFrame = try #require(win.screen?.frame.rect)
            let size = try #require(win.size?.size)
            // Hang it off the left of its screen, but still mostly on it
            let offEdge = CGRect(x: screenFrame.minX - size.width / 4, y: screenFrame.minY + 50,
                                 width: size.width, height: size.height)
            try #require(win.moveAndResize(offEdge.toBridge(), 0))

            let moved = harness.evalBool("testWin.moveToScreen(testWin.screen, { resize: false, ensureInBounds: true, duration: 0 })")
            #expect(moved == true)
            #expect(!harness.hasException)

            let actual: CGRect? = try? win.element.attribute(.frame)
            let frame = try #require(actual)
            #expect(frame.minX == screenFrame.minX)
            #expect(frame.minY == offEdge.minY)
            #expect(frame.size == size)
        }
    }
}
