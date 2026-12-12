//
//  AXAppWorker.swift
//  Hammerspoon 2
//

import Foundation
import AppKit
import AXSwift
import Synchronization

// Private API: creates an AXUIElement for a given element ID in another process. Used (as in
// alt-tab-macos) to reach windows that an app's AXWindows attribute doesn't report.
private nonisolated let _AXUIElementCreateWithRemoteToken = unsafe unsafeBitCast(dlsym(dlopen(nil, RTLD_LAZY), "_AXUIElementCreateWithRemoteToken"), to: (@convention(c) (CFData) -> Unmanaged<AXUIElement>?)?.self)

/// Holds a value that isn't `Sendable` on its way to the thread that owns it
private nonisolated struct Handoff<Value>: @unchecked Sendable {
    let value: Value
}

/// Receives an `AXAppWorker`'s notifications, on `AXEventThread`. A C callback, so it must not be
/// isolated to the main actor: it's never called on the main thread.
private nonisolated func axAppWorkerCallback(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString,
                                             _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon = unsafe refcon else { return }
    let worker = unsafe Unmanaged<AXAppWorker>.fromOpaque(refcon).takeUnretainedValue()
    worker.received(notification as String, element: SendableElement(UIElement(element)))
}

/// Makes every Accessibility request the `WindowStore` makes to one application, and listens to
/// the application's window notifications, telling the store what it finds through a
/// `WindowStoreInbox`.
///
/// Accessibility requests wait for the application to answer, which an application that's busy
/// or hung may not do for a long time. So each worker makes its requests on a serial queue of its
/// own, and its notifications are received on `AXEventThread`: a slow application only ever holds
/// up its own worker, never the main thread, nor any other application's worker. Being serial,
/// the queue also keeps an application's events in the order they happened in.
///
/// Hammerspoon's own process is the exception. Its Accessibility requests must be made on the
/// main thread (see `AXSelfRequestGuard`), where they're answered directly rather than waiting on
/// anything, and AX can't observe it, so its notifications come from an `OwnWindowNotifier`. Its
/// worker does everything on the main thread, there and then.
///
/// The worker remembers the window elements it has found, by window ID, so the windows that leave
/// the visible Space(s) (which `AXWindows` then leaves out) stay known, and listens to each one's
/// notifications. A window that can't be found any other way is looked for by probing the
/// application's element IDs, which only finds windows whose elements the application has already
/// handed to some accessibility client. One the probe can't find isn't looked for again until
/// something suggests it may be found now: the application creating a window, being activated, or
/// the visible Space changing (see `rearm()`).
///
/// Everything mutable is only touched on the worker's queue (the main thread for Hammerspoon's own
/// process), which is what makes it safe to share.
@_documentation(visibility: private)
nonisolated final class AXAppWorker: @unchecked Sendable {
    let pid: pid_t
    let isOwnProcess: Bool
    private let inbox: WindowStoreInbox
    private let queue: DispatchQueue

    /// The queue every worker's queue runs on
    private static let workersQueue = DispatchQueue(label: "Hammerspoon window store workers", qos: .userInitiated,
                                                    attributes: .concurrent)

    /// How many times watching the application is tried before giving up on it. One that has only
    /// just launched often doesn't answer at first.
    static let maxWatchAttempts = 5

    /// How long one request to the application's element may wait for an answer. Its windows'
    /// elements, which `HSWindow` shares, keep the timeout the user chose.
    private static let applicationTimeout: Float = 2

    /// The highest AX element ID probed when looking for missing windows
    private static let maxProbedElementID: UInt64 = 2000

    /// How long one probe may take
    private static let probeTimeBudget: TimeInterval = 1

    private static let windowNotifications = [
        kAXUIElementDestroyedNotification, kAXWindowMovedNotification, kAXWindowResizedNotification,
        kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification, kAXTitleChangedNotification,
    ].map { $0 as String }

    private static let applicationNotifications = [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification].map { $0 as String }

    // MARK: Confined to the queue (the main thread for Hammerspoon's own process)

    /// The worker's own element for the application, with its own timeout
    private let appElement: UIElement
    private var observer: AXObserver?
    /// Stands in for the observer for Hammerspoon's own process. Main thread only.
    private var ownNotifier: OwnWindowNotifier?
    /// The windows found, by ID
    private var windows: [CGWindowID: UIElement] = [:]
    private var windowIDs: [UIElement: CGWindowID] = [:]
    /// Windows the probe has failed to find since `rearm()`
    private var unresolved: Set<CGWindowID> = []
    private var isStopped = false

    init(pid: pid_t, inbox: WindowStoreInbox) {
        self.pid = pid
        self.inbox = inbox
        isOwnProcess = pid == AXSelfRequestGuard.ownProcessID
        queue = DispatchQueue(label: "Hammerspoon window store worker for PID \(pid)", target: Self.workersQueue)
        appElement = UIElement(AXUIElementCreateApplication(pid))
        if !isOwnProcess {
            AXUIElementSetMessagingTimeout(appElement.element, Self.applicationTimeout)
        }
    }

    // MARK: - Requests from the store

    /// Starts listening to the application's window notifications, then looks for its windows.
    /// - Parameters:
    ///   - announce: Whether the windows found are new, rather than ones that already existed
    ///   - probing: Off-screen windows on a Space that the application may own (see `scan`)
    func start(announce: Bool, probing: Set<CGWindowID>) {
        perform { $0.watch(attempt: 0, announce: announce, probing: probing) }
    }

    /// Looks for the application's windows: those `AXWindows` lists, its main and focused windows,
    /// and, by probing, any of the windows in `probing` that are still missing.
    /// - Parameters:
    ///   - announce: Whether windows found are new, rather than ones that already existed
    ///   - probing: Off-screen windows on a Space that the WindowServer says the application owns
    func scan(announce: Bool, probing: Set<CGWindowID>) {
        perform { $0.scanNow(announce: announce, probing: probing) }
    }

    /// Lets the probe look again for the windows it couldn't find before
    func rearm() {
        perform { $0.unresolved.removeAll() }
    }

    /// Forgets windows the store has found gone, without telling it
    func forget(_ ids: [CGWindowID]) {
        perform { worker in
            for id in ids {
                if let element = worker.windows[id] {
                    worker.unlisten(element)
                }
                worker.forget(id)
            }
        }
    }

    /// Reads windows again
    func read(_ ids: [Int]) {
        perform { worker in
            for id in ids {
                worker.readNow(CGWindowID(id))
            }
        }
    }

    /// Reads which window is focused
    func readFocused() {
        perform { worker in
            let focused: UIElement? = try? worker.appElement.attribute(.focusedWindow)
            worker.focusChanged(to: focused)
        }
    }

    /// Looks for windows that have gone without a notification saying so. Each is asked whether
    /// it still exists, one cheap request; an application that doesn't answer isn't asked about
    /// the rest.
    func sweep() {
        perform { worker in
            for (id, element) in worker.windows {
                do throws(AXError) {
                    _ = try element.role()
                } catch .invalidUIElement {
                    AKGarbage("AXAppWorker: window \(id) of PID \(worker.pid) went without saying so")
                    worker.forget(id)
                    worker.inbox.post(.destroyed(pid: worker.pid, id: Int(id)))
                } catch .cannotComplete {
                    return
                } catch {
                    // Anything else says nothing about whether it's gone
                }
            }
        }
    }

    /// Posts `.barrier(token)` once everything asked of the worker before has been done
    func barrier(_ token: Int) {
        perform { $0.inbox.post(.barrier(token: token)) }
    }

    /// Stops listening and forgets everything. The worker does nothing more.
    func stop() {
        perform { worker in
            worker.isStopped = true
            if worker.isOwnProcess {
                MainActor.assumeIsolated {
                    worker.ownNotifier?.stop()
                    worker.ownNotifier = nil
                }
            }
            worker.removeObserver()
            worker.windows = [:]
            worker.windowIDs = [:]
            worker.unresolved = []
        }
    }

    // MARK: - For tests

    /// Handles a notification as if the Accessibility API had delivered it, and waits until it
    /// has been handled
    func receiveAndWait(_ notification: String, element: UIElement) {
        let element = SendableElement(element)
        performAndWait { $0.handle(notification, element: element.element) }
    }

    /// Stops listening to a window's notifications, while still knowing it, as if they were being lost
    func stopListening(toWindowWithID id: Int) {
        performAndWait { worker in
            if let element = worker.windows[CGWindowID(id)] {
                worker.unlisten(element)
            }
        }
    }

    /// Takes `standIn` to be a window's element instead, without listening to it
    func substituteElement(ofWindowWithID id: Int, with standIn: UIElement) {
        let standIn = SendableElement(standIn)
        performAndWait { worker in
            let id = CGWindowID(id)
            guard let real = worker.windows[id] else { return }
            worker.unlisten(real)
            worker.windowIDs.removeValue(forKey: real)
            worker.windows[id] = standIn.element
            worker.windowIDs[standIn.element] = id
        }
    }

    /// Waits until everything asked of the worker so far has been done
    func waitUntilIdle() {
        performAndWait { _ in }
    }

    // MARK: - Running work

    private func perform(_ work: @escaping @Sendable (AXAppWorker) -> Void) {
        if isOwnProcess {
            if Thread.isMainThread {
                work(self)
            } else {
                DispatchQueue.main.async { work(self) }
            }
        } else {
            queue.async { work(self) }
        }
    }

    private func perform(after delay: TimeInterval, _ work: @escaping @Sendable (AXAppWorker) -> Void) {
        let target = isOwnProcess ? DispatchQueue.main : queue
        target.asyncAfter(deadline: .now() + delay) { work(self) }
    }

    private func performAndWait(_ work: (AXAppWorker) -> Void) {
        if isOwnProcess {
            precondition(Thread.isMainThread, "Hammerspoon's own worker runs on the main thread")
            work(self)
        } else {
            queue.sync { work(self) }
        }
    }

    // MARK: - Watching

    private func watch(attempt: Int, announce: Bool, probing: Set<CGWindowID>) {
        guard !isStopped else { return }
        if isOwnProcess {
            MainActor.assumeIsolated {
                guard ownNotifier == nil else { return }
                ownNotifier = OwnWindowNotifier { [weak self] element, notification in
                    self?.handle(notification.rawValue, element: element)
                }
            }
        } else {
            do throws(AXError) {
                try addObserver()
            } catch {
                removeObserver()
                if WindowStore.isFinalRefusal(error, isTrusted: AXIsProcessTrusted()) {
                    inbox.post(.refused(pid: pid, announce: announce))
                    return
                }
                guard attempt + 1 < Self.maxWatchAttempts else {
                    AKDebug("AXAppWorker: giving up on watching PID \(pid): \(error)")
                    inbox.post(.gaveUp(pid: pid))
                    return
                }
                perform(after: 0.2 * Double(attempt + 1)) { $0.watch(attempt: attempt + 1, announce: announce, probing: probing) }
                return
            }
        }
        inbox.post(.watched(pid: pid))
        scanNow(announce: announce, probing: probing)
    }

    /// Makes the application's observer, registers for its window notifications, and starts
    /// receiving them on `AXEventThread`
    private func addObserver() throws(AXError) {
        var created: AXObserver?
        let error = unsafe AXObserverCreate(pid, axAppWorkerCallback, &created)
        guard error == .success, let created else { throw error == .success ? .failure : error }
        observer = created
        for notification in Self.applicationNotifications {
            try register(notification, on: appElement)
        }
        // Retained for the callbacks, until `removeObserver()` takes the source away
        let source = Handoff(value: AXObserverGetRunLoopSource(created))
        _ = unsafe Unmanaged.passRetained(self)
        AXEventThread.perform {
            CFRunLoopAddSource(AXEventThread.runLoop, source.value, .defaultMode)
        }
    }

    private func removeObserver() {
        guard let observer else { return }
        self.observer = nil
        let handoff = Handoff(value: observer)
        // After the block that added the source, if one did: blocks run in the order they're sent
        AXEventThread.perform {
            let source = AXObserverGetRunLoopSource(handoff.value)
            guard CFRunLoopContainsSource(AXEventThread.runLoop, source, .defaultMode) else { return }
            CFRunLoopRemoveSource(AXEventThread.runLoop, source, .defaultMode)
            // Balances the retain made when the source was added
            unsafe Unmanaged.passUnretained(self).release()
        }
    }

    private func register(_ notification: String, on element: UIElement) throws(AXError) {
        guard let observer else { throw .failure }
        let refcon = unsafe Unmanaged.passUnretained(self).toOpaque()
        let error = unsafe AXObserverAddNotification(observer, element.element, notification as CFString, refcon)
        guard error == .success || error == .notificationAlreadyRegistered else { throw error }
    }

    /// Listens to a window's notifications
    private func listen(_ element: UIElement, id: CGWindowID) {
        guard !isOwnProcess else { return }
        for notification in Self.windowNotifications {
            do throws(AXError) {
                try register(notification, on: element)
            } catch {
                AKGarbage("AXAppWorker: window \(id) of PID \(pid) doesn't support \(notification): \(error)")
            }
        }
    }

    private func unlisten(_ element: UIElement) {
        guard !isOwnProcess, let observer else { return }
        for notification in Self.windowNotifications {
            _ = AXObserverRemoveNotification(observer, element.element, notification as CFString)
        }
    }

    // MARK: - Notifications

    /// Called on `AXEventThread` with each notification
    func received(_ notification: String, element: SendableElement) {
        queue.async { [self] in
            handle(notification, element: element.element)
        }
    }

    private func handle(_ notification: String, element: UIElement) {
        guard !isStopped else { return }
        switch notification {
        case kAXWindowCreatedNotification:
            windowCreated(element, attempt: 0)
        case kAXFocusedWindowChangedNotification:
            focusChanged(to: element)
        default:
            // Every notification of these types arrives, whichever element it was registered on,
            // so only known windows count
            guard let id = windowIDs[element] else { return }
            switch notification {
            case kAXUIElementDestroyedNotification:
                forget(id)
                inbox.post(.destroyed(pid: pid, id: Int(id)))
            case kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification:
                inbox.post(.minimizedChanged(pid: pid, id: Int(id)))
            default:
                inbox.post(.changed(pid: pid, id: Int(id)))
            }
        }
    }

    /// A window's ID isn't always available the moment it's created, so this tries again a few
    /// times, backing off, as Hammerspoon 1 did
    private func windowCreated(_ element: UIElement, attempt: Int) {
        guard !isStopped else { return }
        let id = element.windowID
        guard id != 0 else {
            guard attempt + 1 < Self.maxWatchAttempts else { return }
            let handoff = SendableElement(element)
            perform(after: 0.2 * Double(attempt + 1)) { $0.windowCreated(handoff.element, attempt: attempt + 1) }
            return
        }
        // A new window may be one the probe couldn't find before
        unresolved.removeAll()
        if let found = adopt(element, id: id) {
            inbox.post(.created(pid: pid, window: found))
        }
    }

    private func focusChanged(to element: UIElement?) {
        guard !isStopped else { return }
        let id = element?.windowID ?? 0
        guard let element, id != 0 else {
            inbox.post(.focusChanged(pid: pid, id: nil, window: nil))
            return
        }
        let found = adopt(element, id: id)
        inbox.post(.focusChanged(pid: pid, id: windows[id] != nil ? Int(id) : nil, window: found))
    }

    // MARK: - Windows

    /// Takes on a window element: one that's new, or a new element for a known window. Reads it,
    /// and listens to its notifications.
    /// - Returns: The window, unless it's the element already known for it, or isn't a window
    private func adopt(_ element: UIElement, id: CGWindowID) -> FoundWindow? {
        let existing = windows[id]
        if let existing, existing == element {
            return nil
        }
        guard let read = WindowRead.read(element) else { return nil }
        if let existing {
            unlisten(existing)
            windowIDs.removeValue(forKey: existing)
        }
        windows[id] = element
        windowIDs[element] = id
        unresolved.remove(id)
        listen(element, id: id)
        return FoundWindow(element: SendableElement(element), id: Int(id), read: read)
    }

    private func forget(_ id: CGWindowID) {
        guard let element = windows.removeValue(forKey: id) else { return }
        windowIDs.removeValue(forKey: element)
    }

    private func readNow(_ id: CGWindowID) {
        guard !isStopped, let element = windows[id] else { return }
        let read = WindowRead.read(element)
        let isGone = read == nil && Self.isGone(element)
        if isGone {
            forget(id)
        }
        inbox.post(.read(pid: pid, id: Int(id), read: read, isGone: isGone))
    }

    /// Whether AX says an element no longer exists, rather than just failing to answer
    static func isGone(_ element: UIElement) -> Bool {
        do {
            _ = try element.role()
            return false
        } catch {
            return error == .invalidUIElement
        }
    }

    private func scanNow(announce: Bool, probing: Set<CGWindowID>) {
        guard !isStopped else { return }
        let listed: [UIElement]
        do throws(AXError) {
            listed = try appElement.arrayAttribute(.windows) ?? []
        } catch .cannotComplete {
            // Too busy to answer. Asking it anything else would only wait out the timeout again;
            // the windows already known stay known meanwhile.
            inbox.post(.scanned(pid: pid, found: [], focusedID: nil, announce: announce, isBusy: true))
            return
        } catch {
            listed = []
        }

        var found: [FoundWindow] = []
        func consider(_ element: UIElement) {
            let id = element.windowID
            guard id != 0, let window = adopt(element, id: id) else { return }
            found.append(window)
        }
        listed.forEach(consider)
        // Reported whichever Space they're on
        let main: UIElement? = try? appElement.attribute(.mainWindow)
        let focused: UIElement? = try? appElement.attribute(.focusedWindow)
        main.map(consider)
        focused.map(consider)

        let missing = probing.subtracting(windows.keys).subtracting(unresolved)
        if !missing.isEmpty {
            let probed = probe(missing)
            probed.forEach(consider)
            unresolved.formUnion(missing.subtracting(probed.map(\.windowID)))
        }

        let focusedID = focused.map(\.windowID).flatMap { windows[$0] != nil ? Int($0) : nil }
        inbox.post(.scanned(pid: pid, found: found, focusedID: focusedID, announce: announce, isBusy: false))
    }

    /// Walks the application's AX element IDs looking for window elements with the given window
    /// IDs. Only finds windows whose elements the application has already handed to some
    /// accessibility client.
    ///
    /// An AX remote token is 20 bytes: the PID (4), zero (4), the magic "coco" (4) and the element ID (8).
    private func probe(_ ids: Set<CGWindowID>) -> [UIElement] {
        guard !isOwnProcess, let createWithRemoteToken = unsafe _AXUIElementCreateWithRemoteToken else { return [] }

        var token = Data(count: 20)
        let pid = pid
        unsafe token.withUnsafeMutableBytes { bytes in
            unsafe bytes.storeBytes(of: pid, toByteOffset: 0, as: pid_t.self)
            unsafe bytes.storeBytes(of: 0, toByteOffset: 4, as: Int32.self)
            unsafe bytes.storeBytes(of: 0x636f636f, toByteOffset: 8, as: Int32.self)
        }

        var found: [UIElement] = []
        var remaining = ids
        let deadline = Date().addingTimeInterval(Self.probeTimeBudget)
        for elementID in 0..<Self.maxProbedElementID {
            unsafe token.withUnsafeMutableBytes { bytes in
                unsafe bytes.storeBytes(of: elementID, toByteOffset: 12, as: UInt64.self)
            }
            if let axElement = unsafe createWithRemoteToken(token as CFData)?.takeRetainedValue() {
                let element = UIElement(axElement)
                let id = element.windowID
                if id != 0, remaining.contains(id), WindowRole.isWindow(element) {
                    remaining.remove(id)
                    found.append(element)
                    if remaining.isEmpty { break }
                }
            }
            if Date() > deadline {
                AKDebug("AXAppWorker: gave up looking for \(remaining.count) window(s) of PID \(pid) after \(elementID) elements")
                break
            }
        }
        return found
    }
}
