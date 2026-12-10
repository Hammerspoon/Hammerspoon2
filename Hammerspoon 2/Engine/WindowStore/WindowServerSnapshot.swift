//
//  WindowServerSnapshot.swift
//  Hammerspoon 2
//

import Foundation
import AppKit
import AXSwift

// Private SkyLight API: the Spaces a set of windows is on. Used to ignore windows that exist in the
// WindowServer but aren't on any Space (ordered-out helper windows, closed-but-retained windows).
private nonisolated let CGSMainConnectionID = unsafe unsafeBitCast(dlsym(dlopen(nil, RTLD_LAZY), "CGSMainConnectionID"), to: (@convention(c) () -> Int32)?.self)
private nonisolated let CGSCopySpacesForWindows = unsafe unsafeBitCast(dlsym(dlopen(nil, RTLD_LAZY), "CGSCopySpacesForWindows"), to: (@convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?)?.self)
private nonisolated let kCGSAllSpacesMask: Int32 = 0x7

// Private SkyLight API: the connection that owns a window, and the process behind a connection.
// Unlike `CGWindowListCopyWindowInfo([.optionIncludingWindow], id)`, these answer for minimized
// windows and windows of hidden applications.
private nonisolated let CGSGetWindowOwner = unsafe unsafeBitCast(dlsym(dlopen(nil, RTLD_LAZY), "CGSGetWindowOwner"), to: (@convention(c) (Int32, CGWindowID, UnsafeMutablePointer<Int32>) -> Int32)?.self)
private nonisolated let CGSConnectionGetPID = unsafe unsafeBitCast(dlsym(dlopen(nil, RTLD_LAZY), "CGSConnectionGetPID"), to: (@convention(c) (Int32, UnsafeMutablePointer<pid_t>) -> Int32)?.self)

/// What the WindowServer knows about every process's windows at one moment.
///
/// The WindowServer answers for every window on every Space, never waits on the applications that
/// own them, and is quick to ask, so `WindowStore` checks its picture of the windows against one
/// of these whenever it's asked for windows: windows the WindowServer no longer has are gone, and
/// windows it has that the store doesn't know of are worth looking for.
@_documentation(visibility: private)
nonisolated struct WindowServerSnapshot: Sendable {
    /// The IDs of every window, of any layer, on screen or not, grouped by owning PID
    let windowIDs: [pid_t: Set<CGWindowID>]

    /// The IDs of on-screen, normal-layer windows bigger than a point, grouped by owning PID
    let onScreenIDs: [pid_t: Set<CGWindowID>]

    /// The IDs of off-screen, normal-layer windows bigger than a point, across all Spaces, grouped
    /// by owning PID. Windows on the visible Space(s) are left out: `AXWindows` reports those.
    let offScreenIDs: [pid_t: Set<CGWindowID>]

    /// Each window's place in the WindowServer's list, which is front to back for windows on screen
    let stackingOrder: [CGWindowID: Int]

    init(windowIDs: [pid_t: Set<CGWindowID>], onScreenIDs: [pid_t: Set<CGWindowID>] = [:],
         offScreenIDs: [pid_t: Set<CGWindowID>], stackingOrder: [CGWindowID: Int] = [:]) {
        self.windowIDs = windowIDs
        self.onScreenIDs = onScreenIDs
        self.offScreenIDs = offScreenIDs
        self.stackingOrder = stackingOrder
    }

    /// Whether the process owns any window at all
    func ownsWindows(_ pid: pid_t) -> Bool {
        !(windowIDs[pid]?.isEmpty ?? true)
    }

    /// Whether the WindowServer has a window with this ID
    func contains(_ id: CGWindowID) -> Bool {
        stackingOrder[id] != nil
    }

    /// What the WindowServer knows now
    static func current() -> WindowServerSnapshot {
        let info = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        var all: [pid_t: Set<CGWindowID>] = [:]
        var onScreen: [pid_t: Set<CGWindowID>] = [:]
        var offScreen: [pid_t: Set<CGWindowID>] = [:]
        var order: [CGWindowID: Int] = [:]
        order.reserveCapacity(info.count)
        for (index, window) in info.enumerated() {
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  let id = window[kCGWindowNumber as String] as? CGWindowID else { continue }
            all[pid, default: []].insert(id)
            order[id] = index
            guard let layer = window[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width > 1, bounds.height > 1 else {
                continue
            }
            if (window[kCGWindowIsOnscreen as String] as? Bool) == true {
                onScreen[pid, default: []].insert(id)
            } else {
                offScreen[pid, default: []].insert(id)
            }
        }
        return WindowServerSnapshot(windowIDs: all, onScreenIDs: onScreen, offScreenIDs: offScreen, stackingOrder: order)
    }

    /// The processes among `pids` that own at least one on-screen, normal-layer window. Cheaper
    /// than a whole snapshot, for polling.
    static func processesWithWindowsOnScreen(among pids: Set<pid_t>) -> Set<pid_t> {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var owners = Set<pid_t>()
        for window in info {
            guard (window[kCGWindowLayer as String] as? Int) == 0,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid) else { continue }
            owners.insert(pid)
        }
        return owners
    }

    // MARK: - Single windows

    /// The PID of the process that owns a window, or nil if the WindowServer has no such window.
    ///
    /// `CGWindowListCopyWindowInfo([.optionIncludingWindow], id)` returns nothing for a minimized
    /// window or a window of a hidden application, so this asks SkyLight instead. If SkyLight's API
    /// is missing or doesn't answer (which also happens when there's no such window), it looks for
    /// the window among all of the WindowServer's windows.
    static func ownerPID(of id: CGWindowID) -> pid_t? {
        skyLightOwnerPID(of: id) ?? windowListOwnerPID(of: id)
    }

    /// The window's owner according to SkyLight, or nil if its API is missing or fails
    private static func skyLightOwnerPID(of id: CGWindowID) -> pid_t? {
        guard let mainConnectionID = CGSMainConnectionID,
              let getWindowOwner = unsafe CGSGetWindowOwner,
              let connectionGetPID = unsafe CGSConnectionGetPID else {
            return nil
        }
        var connection: Int32 = 0
        var pid: pid_t = 0
        guard unsafe getWindowOwner(mainConnectionID(), id, &connection) == 0,
              unsafe connectionGetPID(connection, &pid) == 0,
              pid > 0 else {
            return nil
        }
        return pid
    }

    /// The window's owner according to the list of all of the WindowServer's windows; slower than
    /// asking SkyLight, but public API
    static func windowListOwnerPID(of id: CGWindowID) -> pid_t? {
        let info = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        let window = info.first { ($0[kCGWindowNumber as String] as? CGWindowID) == id }
        return window?[kCGWindowOwnerPID as String] as? pid_t
    }

    /// Whether the WindowServer has the window on any Space. Minimized windows and the windows of
    /// hidden applications are on one; a window that has been ordered out (e.g. one an application
    /// keeps after it's closed) isn't.
    @MainActor
    static func isOnAnySpace(_ id: CGWindowID) -> Bool {
        guard let mainConnectionID = CGSMainConnectionID,
              let copySpacesForWindows = unsafe CGSCopySpacesForWindows else {
            return true
        }
        guard let spaces = unsafe copySpacesForWindows(mainConnectionID(), kCGSAllSpacesMask, [id] as CFArray)?.takeRetainedValue() else {
            return false
        }
        return CFArrayGetCount(spaces) > 0
    }
}

extension UIElement {
    /// The window ID of a window element, or 0 if it can't be determined (it isn't a window, or the
    /// window has gone, or it has only just been created). Asks nothing of the element's application.
    nonisolated var windowID: CGWindowID {
        var id: CGWindowID = 0
        if let getWindow = unsafe _AXUIElementGetWindow {
            _ = unsafe getWindow(element, &id)
        }
        return id
    }
}

/// The application that has keyboard focus, according to the system-wide accessibility element.
///
/// This differs from `NSWorkspace.frontmostApplication` when a process shows a non-activating panel
/// that takes key focus without becoming the active application: Spotlight, for example, which on
/// macOS 27 belongs to the Siri app. Falls back to the NSWorkspace frontmost app if AX can't answer.
func keyboardFocusedApplication() -> NSRunningApplication? {
    let systemWide = SystemWideElement(AXUIElementCreateSystemWide())
    if let focusedApp: UIElement = try? systemWide.attribute(.focusedApplication),
       let pid = try? focusedApp.pid(),
       let runningApp = NSRunningApplication(processIdentifier: pid) {
        return runningApp
    }
    return NSWorkspace.shared.frontmostApplication
}
