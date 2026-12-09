//
//  WindowEnumerator.swift
//  Hammerspoon 2
//
//  Created by Claude Code
//

import Foundation
import AppKit
import AXSwift

// Private API: creates an AXUIElement for a given element ID in another process. Used (as in
// alt-tab-macos) to reach windows that an app's AXWindows attribute doesn't report.
private let _AXUIElementCreateWithRemoteToken = unsafe unsafeBitCast(dlsym(dlopen(nil, RTLD_LAZY), "_AXUIElementCreateWithRemoteToken"), to: (@convention(c) (CFData) -> Unmanaged<AXUIElement>?)?.self)

// Private SkyLight API: the Spaces a set of windows is on. Used to ignore windows that exist in the
// WindowServer but aren't on any Space (ordered-out helper windows, closed-but-retained windows).
private let CGSMainConnectionID = unsafe unsafeBitCast(dlsym(dlopen(nil, RTLD_LAZY), "CGSMainConnectionID"), to: (@convention(c) () -> Int32)?.self)
private let CGSCopySpacesForWindows = unsafe unsafeBitCast(dlsym(dlopen(nil, RTLD_LAZY), "CGSCopySpacesForWindows"), to: (@convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?)?.self)
private let kCGSAllSpacesMask: Int32 = 0x7

// Private SkyLight API: the connection that owns a window, and the process behind a connection.
// Unlike `CGWindowListCopyWindowInfo([.optionIncludingWindow], id)`, these answer for minimized
// windows and windows of hidden applications.
private let CGSGetWindowOwner = unsafe unsafeBitCast(dlsym(dlopen(nil, RTLD_LAZY), "CGSGetWindowOwner"), to: (@convention(c) (Int32, CGWindowID, UnsafeMutablePointer<Int32>) -> Int32)?.self)
private let CGSConnectionGetPID = unsafe unsafeBitCast(dlsym(dlopen(nil, RTLD_LAZY), "CGSConnectionGetPID"), to: (@convention(c) (Int32, UnsafeMutablePointer<pid_t>) -> Int32)?.self)

/// Finds an application's windows across all Spaces.
///
/// An app's `AXWindows` attribute only lists windows on the currently visible Space(s), so a
/// window in native fullscreen (which lives on its own Space), or on another Space, is missing
/// from it. To fill the gap this:
///
/// 1. Starts with `AXWindows`.
/// 2. Adds `AXMainWindow` and `AXFocusedWindow`, which the app reports regardless of Space.
/// 3. Asks the WindowServer (`CGWindowListCopyWindowInfo`, which isn't limited to the current
///    Space) for the app's off-screen, normal-layer windows. Any that are still missing are
///    looked up among the window elements found by earlier calls, and if any that are on a Space
///    are still missing after that, the app's AX element IDs are probed for them with
///    `_AXUIElementCreateWithRemoteToken`.
///
/// The probe in step 3 only runs when the WindowServer reports a window that nothing else
/// found. It can only find windows whose AX element the app has already handed to some
/// accessibility client, e.g. because they were looked at while their Space was visible, and
/// only up to `maxProbedElementID`. To cover windows that are created and then left behind on
/// another Space before anything looks at them, `WindowCreationRecorder` records each window
/// regular applications create, as it's created, among the windows found before (#594). Window
/// IDs a complete probe couldn't find are remembered, so they don't trigger it again, until they
/// turn up some other way or `unresolvableRetryInterval` has passed (another accessibility client
/// may have been handed their elements since).
///
/// Before any of that, an application that owns no windows at all in the WindowServer is skipped:
/// it can't have any Accessibility windows either. Many background helpers (e.g. Electron helpers
/// re-run as Node processes) are `.accessory` rather than `.prohibited`, and never answer
/// Accessibility requests, so asking them would only wait out the timeout.
///
/// An application that doesn't answer `AXWindows` in time (e.g. because its main thread is busy)
/// isn't asked anything else, since each request would only wait out the timeout again. Its windows
/// found by earlier calls are returned instead, as long as the WindowServer still has them on a
/// Space, so a regular application's windows don't vanish from the results while it's busy (#584).
/// Windows it opened since the last call that answered are missed until it answers again.
enum WindowEnumerator {
    /// What the WindowServer knows about every process's windows, fetched once and shared by the
    /// calls to `windowElements(for:windowServer:)` that enumerate many applications
    struct WindowServerWindows {
        /// The IDs of every window, of any layer, on screen or not, grouped by owning PID
        let windowIDs: [pid_t: Set<CGWindowID>]

        /// The IDs of off-screen, normal-layer windows, across all Spaces, grouped by owning PID.
        /// Windows on the visible Space(s) are left out: `AXWindows` reports those.
        let offScreenIDs: [pid_t: Set<CGWindowID>]

        /// Whether the process owns any window at all
        func ownsWindows(_ pid: pid_t) -> Bool {
            !(windowIDs[pid]?.isEmpty ?? true)
        }
    }

    /// The highest AX element ID probed when looking for missing windows
    private static let maxProbedElementID: UInt64 = 2000

    /// How long the probe may spend on a single application
    private static let probeTimeBudget: TimeInterval = 0.25

    /// How long a window the probe failed to find is left out of later probes
    static let unresolvableRetryInterval: TimeInterval = 5

    /// Window IDs the probe has failed to find, per PID, and when
    struct UnresolvableWindows {
        private var failedAt: [pid_t: [CGWindowID: Date]] = [:]

        /// Records that a complete probe failed to find these windows of process `pid` at `now`
        mutating func insert(_ ids: Set<CGWindowID>, pid: pid_t, at now: Date) {
            for id in ids {
                failedAt[pid, default: [:]][id] = now
            }
        }

        /// Forgets windows of process `pid` that have turned up
        mutating func remove(_ ids: Set<CGWindowID>, pid: pid_t) {
            guard failedAt[pid] != nil else { return }
            for id in ids {
                failedAt[pid]?.removeValue(forKey: id)
            }
            if failedAt[pid]?.isEmpty == true {
                failedAt[pid] = nil
            }
        }

        /// The windows of process `pid` not worth probing for again yet: those a probe failed to
        /// find less than `retryInterval` before `now`
        func ids(of pid: pid_t, at now: Date, retryInterval: TimeInterval) -> Set<CGWindowID> {
            Set((failedAt[pid] ?? [:]).filter { now.timeIntervalSince($0.value) < retryInterval }.keys)
        }

        /// Forgets every process `isAlive` says no to
        mutating func keepProcesses(where isAlive: (pid_t) -> Bool) {
            failedAt = failedAt.filter { isAlive($0.key) }
        }
    }

    /// Window IDs, per PID, that the probe has already failed to find
    private static var unresolvableWindows = UnresolvableWindows()

    /// The window elements found by the last call that got an answer, per PID, in the order they
    /// were found, so a window stays reachable after it leaves the visible Space(s), wherever the
    /// probe would (or wouldn't) find it, and while its application is too busy to answer
    private static var knownWindows: [pid_t: [(id: CGWindowID, element: UIElement)]] = [:]

    /// PIDs whose `AXWindows` request has failed and been logged, so a process that keeps failing
    /// is only logged once, until it answers again
    private static var failingPIDs: Set<pid_t> = []

    /// The most windows remembered for one process before those that have closed are dropped
    private static let knownWindowsPruneThreshold = 64

    /// What the WindowServer knows about every process's windows, across all Spaces
    static func windowServerWindows() -> WindowServerWindows {
        // From now on, record windows as they're created
        WindowCreationRecorder.shared.startIfNeeded()

        let info = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        var all: [pid_t: Set<CGWindowID>] = [:]
        var offScreen: [pid_t: Set<CGWindowID>] = [:]
        for window in info {
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  let id = window[kCGWindowNumber as String] as? CGWindowID else { continue }
            all[pid, default: []].insert(id)
            guard let layer = window[kCGWindowLayer as String] as? Int, layer == 0,
                  (window[kCGWindowIsOnscreen as String] as? Bool) != true,
                  let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width > 1, bounds.height > 1 else {
                continue
            }
            offScreen[pid, default: []].insert(id)
        }

        // Forget about processes that have gone away
        unresolvableWindows.keepProcesses { offScreen[$0] != nil }
        knownWindows = knownWindows.filter { NSRunningApplication(processIdentifier: $0.key) != nil }
        failingPIDs = failingPIDs.filter { NSRunningApplication(processIdentifier: $0) != nil }

        return WindowServerWindows(windowIDs: all, offScreenIDs: offScreen)
    }

    /// All of an application's windows, including those on other Spaces and in native fullscreen.
    /// - Parameters:
    ///   - app: The application
    ///   - windowServer: The result of `windowServerWindows()`, if the caller has already fetched it
    static func windowElements(for app: NSRunningApplication, windowServer: WindowServerWindows? = nil) -> [UIElement] {
        let pid = app.resolvedPID
        let windowServer = windowServer ?? windowServerWindows()
        // A process with no windows at all has no Accessibility windows either; skipping it spares
        // waiting on background helpers that never answer Accessibility requests
        guard windowServer.ownsWindows(pid), let axApp = Application(resolving: app) else {
            knownWindows[pid] = nil
            return []
        }

        var windows: [UIElement] = []
        var found: [CGWindowID: UIElement] = [:]
        var foundOrder: [CGWindowID] = []
        var foundIDs: Set<CGWindowID> { Set(found.keys) }

        func add(_ element: UIElement) {
            let id = windowID(of: element)
            if id != 0 {
                guard found[id] == nil else { return }
                found[id] = element
                foundOrder.append(id)
            } else if windows.contains(where: { CFEqual($0.element, element.element) }) {
                return
            }
            windows.append(element)
        }

        do {
            (try axApp.windows() ?? []).forEach(add)
            failingPIDs.remove(pid)
        } catch {
            if failingPIDs.insert(pid).inserted {
                AKDebug("Failed to get windows for \(app.localizedName ?? "unknown") (PID \(pid)): \(error.localizedDescription). Not logging this again until it answers.")
            }
            // The application didn't answer in time. Asking it anything else would only wait out
            // the timeout again, so fall back on what it said last time.
            if (error as? AXError) == .cannotComplete {
                return lastKnownWindows(of: pid, windowServer: windowServer)
            }
        }

        for attribute in [UIElement.Attribute.mainWindow, UIElement.Attribute.focusedWindow] {
            if let element: UIElement = try? axApp.attribute(attribute),
               WindowRole.isWindow(element) {
                add(element)
            }
        }

        let serverIDs = windowServer.offScreenIDs[pid] ?? []

        // Windows found before, which are still around but weren't reported this time. Elements of
        // windows that have since closed are invalid, and report no window ID; windows that have
        // been ordered out but kept alive are on no Space.
        for (id, element) in knownWindows[pid] ?? [] where serverIDs.contains(id) && found[id] == nil {
            if windowID(of: element) == id, isOnAnySpace(id) {
                add(element)
            }
        }

        // Windows that turned up after all (e.g. their Space was visited) no longer count as unresolvable
        unresolvableWindows.remove(foundIDs, pid: pid)
        let now = Date()
        let notWorthProbing = unresolvableWindows.ids(of: pid, at: now, retryInterval: unresolvableRetryInterval)
        let missing = serverIDs.subtracting(foundIDs).subtracting(notWorthProbing).filter(isOnAnySpace)
        if !missing.isEmpty {
            let (probed, completed) = probeWindows(pid: pid, ids: missing)
            probed.forEach(add)
            // Only remember windows a complete scan couldn't find, so a scan that ran out of
            // time (e.g. because the app was busy) gets another chance next time.
            if completed {
                let unresolved = missing.subtracting(probed.map { windowID(of: $0) })
                unresolvableWindows.insert(unresolved, pid: pid, at: now)
            }
        }

        // Remember what was found, and forget windows that have closed
        knownWindows[pid] = foundOrder.compactMap { id in found[id].map { (id: id, element: $0) } }

        return windows
    }

    /// The windows of an application that isn't answering, as found by the last call that got an
    /// answer, leaving out any the WindowServer no longer has, or no longer has on a Space (an
    /// application often keeps a closed window, ordered out). This asks the application nothing:
    /// the cached window IDs are used, rather than asking each element for its own.
    private static func lastKnownWindows(of pid: pid_t, windowServer: WindowServerWindows) -> [UIElement] {
        let serverIDs = windowServer.windowIDs[pid] ?? []
        return (knownWindows[pid] ?? [])
            .filter { serverIDs.contains($0.id) && isOnAnySpace($0.id) }
            .map(\.element)
    }

    /// Remembers a window an application has just created (see `WindowCreationRecorder`), so
    /// `windowElements(for:)` finds it even if it leaves the visible Space(s) before anything
    /// else looks at it.
    /// - Returns: false if the element doesn't have a window ID yet (a window that has only just
    ///   been created may not), so nothing was recorded
    @discardableResult
    static func recordCreatedWindow(_ element: UIElement, pid: pid_t) -> Bool {
        let id = windowID(of: element)
        guard id != 0 else { return false }
        var windows = knownWindows[pid] ?? []
        guard !windows.contains(where: { $0.id == id }) else { return true }
        windows.append((id: id, element: element))
        // An application that's never enumerated would otherwise keep every window it ever made.
        // Drop the ones the WindowServer no longer has, and those it has on no Space (an
        // application often keeps a closed window, ordered out).
        if windows.count > knownWindowsPruneThreshold {
            let serverIDs = Set((CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? [])
                .compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
            windows.removeAll { !serverIDs.contains($0.id) || !isOnAnySpace($0.id) }
        }
        knownWindows[pid] = windows
        unresolvableWindows.remove([id], pid: pid)
        return true
    }

    /// A window element found by an earlier call to `windowElements(for:)`, if it's still that
    /// window and still on a Space (closed windows report no ID; ordered-out ones are on no Space)
    static func knownWindow(id: CGWindowID) -> (pid: pid_t, element: UIElement)? {
        for (pid, windows) in knownWindows {
            if let element = windows.first(where: { $0.id == id })?.element, windowID(of: element) == id, isOnAnySpace(id) {
                return (pid, element)
            }
        }
        return nil
    }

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

    /// The window ID of an AX window element, or 0 if it can't be determined
    static func windowID(of element: UIElement) -> CGWindowID {
        var id: CGWindowID = 0
        if let _AXUIElementGetWindow = unsafe _AXUIElementGetWindow {
            _ = unsafe _AXUIElementGetWindow(element.element, &id)
        }
        return id
    }

    /// Whether the WindowServer has the window on any Space
    private static func isOnAnySpace(_ id: CGWindowID) -> Bool {
        guard let mainConnectionID = CGSMainConnectionID,
              let copySpacesForWindows = unsafe CGSCopySpacesForWindows else {
            return true
        }
        guard let spaces = unsafe copySpacesForWindows(mainConnectionID(), kCGSAllSpacesMask, [id] as CFArray)?.takeRetainedValue() else {
            return false
        }
        return CFArrayGetCount(spaces) > 0
    }

    /// Walks a process's AX element IDs looking for window elements with the given window IDs.
    ///
    /// An AX remote token is 20 bytes: the PID (4), zero (4), the magic "coco" (4) and the element ID (8).
    /// - Returns: The window elements found, and whether the scan finished (rather than running out of time)
    private static func probeWindows(pid: pid_t, ids: Set<CGWindowID>) -> (found: [UIElement], completed: Bool) {
        guard let createWithRemoteToken = unsafe _AXUIElementCreateWithRemoteToken else {
            return ([], false)
        }

        var token = Data(count: 20)
        unsafe token.withUnsafeMutableBytes { bytes in
            unsafe bytes.storeBytes(of: pid, toByteOffset: 0, as: pid_t.self)
            unsafe bytes.storeBytes(of: 0, toByteOffset: 4, as: Int32.self)
            unsafe bytes.storeBytes(of: 0x636f636f, toByteOffset: 8, as: Int32.self)
        }

        var found: [UIElement] = []
        var remaining = ids
        let deadline = Date().addingTimeInterval(probeTimeBudget)

        for elementID in 0..<maxProbedElementID {
            unsafe token.withUnsafeMutableBytes { bytes in
                unsafe bytes.storeBytes(of: elementID, toByteOffset: 12, as: UInt64.self)
            }
            if let axElement = unsafe createWithRemoteToken(token as CFData)?.takeRetainedValue() {
                let element = UIElement(axElement)
                let id = windowID(of: element)
                if id != 0, remaining.contains(id), WindowRole.isWindow(element) {
                    remaining.remove(id)
                    found.append(element)
                    if remaining.isEmpty { return (found, true) }
                }
            }
            if Date() > deadline {
                AKDebug("hs.window: gave up looking for \(remaining.count) window(s) of PID \(pid) after \(elementID) elements")
                return (found, false)
            }
        }

        return (found, true)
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
