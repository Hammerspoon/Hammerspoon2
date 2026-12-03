//
//  AXObjectCacheTests.swift
//  Hammerspoon 2Tests
//

import Testing
import AppKit
import AXSwift
@testable import Hammerspoon_2

/// The cache only looks at a window's element for its ID, and to hand a window a newer element, so
/// these use this process's own application element, with made-up window IDs far beyond any real
/// window's
@MainActor
@Suite("AXObjectCache")
struct AXObjectCacheTests {
    private let element = UIElement(AXUIElementCreateApplication(getpid()))

    private func unusedWindowID() -> Int {
        Int.random(in: 2_000_000_000..<3_000_000_000)
    }

    @Test("the same window ID gives the same window, while something holds it")
    func testSameWindow() {
        let id = unusedWindowID()
        let first = AXObjectCache.shared.window(element: element, app: .current, id: id)
        let second = AXObjectCache.shared.window(element: element, app: .current, id: id)
        #expect(first === second)
        #expect(AXObjectCache.shared.window(element: element, app: .current, id: id + 1) !== first)
    }

    @Test("a window nothing else holds is released")
    func testWindowIsHeldWeakly() {
        let id = unusedWindowID()
        weak var window: HSWindow?
        autoreleasepool {
            let held = AXObjectCache.shared.window(element: element, app: .current, id: id)
            window = held
            #expect(AXObjectCache.shared.window(element: element, app: .current, id: id) === held)
        }
        #expect(window == nil)
    }

    @Test("a window found again under a different element switches to it")
    func testWindowAdoptsNewElement() {
        let id = unusedWindowID()
        let replacement = UIElement(AXUIElementCreateSystemWide())
        let window = AXObjectCache.shared.window(element: element, app: .current, id: id)
        #expect(AXObjectCache.shared.window(element: replacement, app: .current, id: id) === window)
        #expect(CFEqual(window.element.element, replacement.element))
    }

    /// Uses a real window of the test app, since the guard depends on an element reporting a window ID
    @Suite("with a real window", .serialized,
           .disabled(if: !AXIsProcessTrusted(), "Accessibility permission not granted"),
           .testApp)
    struct RealWindow {
        @Test("an element with no window ID doesn't replace one that has one")
        func testDeadElementDoesNotReplaceLiveOne() throws {
            let pid = try #require(TestAppControl.pid)
            let app = try #require(NSRunningApplication(processIdentifier: pid))
            let live = try #require(try Application(app)?.windows()?.first)
            let id = Int(WindowEnumerator.windowID(of: live))
            try #require(id > 0)
            let noID = UIElement(AXUIElementCreateApplication(pid))
            #expect(WindowEnumerator.windowID(of: noID) == 0)

            let window = AXObjectCache.shared.window(element: live, app: app, id: id)
            #expect(AXObjectCache.shared.window(element: noID, app: app, id: id) === window)
            #expect(CFEqual(window.element.element, live.element))
        }
    }

    @Test("windows whose IDs can't be read aren't shared")
    func testUnknownIDsAreNotShared() {
        let first = AXObjectCache.shared.window(element: element, app: .current, id: 0)
        let second = AXObjectCache.shared.window(element: element, app: .current, id: 0)
        #expect(first !== second)
    }

    @Test("the same running application gives the same application, while something holds it")
    func testSameApplication() {
        let first = AXObjectCache.shared.application(for: .current)
        let again = NSRunningApplication(processIdentifier: getpid())
        #expect(AXObjectCache.shared.application(for: .current) === first)
        if let again {
            #expect(AXObjectCache.shared.application(for: again) === first)
        }
    }

    @Test("only the same process counts as the same application")
    func testSameProcess() throws {
        let current = NSRunningApplication.current
        #expect(AXObjectCache.isSameProcess(current, current))
        let finder = try #require(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first)
        #expect(!AXObjectCache.isSameProcess(current, finder))
    }
}
