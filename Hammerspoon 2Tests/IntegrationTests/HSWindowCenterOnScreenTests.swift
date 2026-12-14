//
//  HSWindowCenterOnScreenTests.swift
//  Hammerspoon 2Tests
//

import Testing
import AppKit
import AXSwift
@testable import Hammerspoon_2

/// Tests for `HSWindow.centerOnScreen()` (#625)
@Suite("hs.window centerOnScreen()")
struct HSWindowCenterOnScreenTests {
    /// The usable area of a laptop screen placed below a primary display, from #625
    private static let secondary = CGRect(x: 427, y: 1473, width: 1728, height: 1084)

    @Test("the window is centered in its screen's usable area, including that screen's origin")
    func testCentersOnScreenOrigin() {
        let frame = HSWindow.frame(CGRect(x: 430, y: 1473, width: 1722, height: 1052), centeredIn: Self.secondary,
                                   ensureInBounds: false)
        #expect(frame == CGRect(x: 430, y: 1489, width: 1722, height: 1052))
    }

    @Test("a window bigger than the screen keeps its size unless ensureInBounds is set")
    func testEnsureInBounds() {
        let big = CGRect(x: 0, y: 0, width: 2000, height: 1000)
        #expect(HSWindow.frame(big, centeredIn: Self.secondary, ensureInBounds: false)
                == CGRect(x: 291, y: 1515, width: 2000, height: 1000))
        #expect(HSWindow.frame(big, centeredIn: Self.secondary, ensureInBounds: true)
                == CGRect(x: 427, y: 1515, width: 1728, height: 1000))
    }

    /// Moves a real window of the test app
    @Suite("hs.window centerOnScreen() on a real window", .serialized,
           .disabled(if: !AXIsProcessTrusted(), "Accessibility permission not granted"),
           .testApp)
    struct RealWindowTests {
        init() async {
            await JSTestHarness.drainMainActorQueue()
        }

        @Test("centerOnScreen() centers the window in the usable area of its own screen")
        func testCentersOnOwnScreen() throws {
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
            // Start in the top-left corner of the screen
            try #require(win.moveAndResize(CGRect(origin: screenFrame.origin, size: size).toBridge(), 0))

            let moved = harness.evalBool("testWin.centerOnScreen(null, { duration: 0 })")
            #expect(moved == true)
            #expect(!harness.hasException)

            let actual: CGRect? = try? win.element.attribute(.frame)
            let frame = try #require(actual)
            #expect(frame.size == size)
            #expect(abs(frame.midX - screenFrame.midX) <= 1)
            #expect(abs(frame.midY - screenFrame.midY) <= 1)
        }
    }
}
