//
//  WindowStore.swift
//  Hammerspoon 2
//

import Foundation
import AppKit
import AXSwift

/// The process-wide, live picture of every window, shared by `hs.window`, `hs.application` and
/// `hs.windowfilter`, in all engines.
///
/// Once started (the first time anything wants windows), it keeps watching until Hammerspoon
/// quits: applications launching, quitting, activating, hiding and unhiding, the visible Space and
/// the screens changing, and, through an `AXAppWorker` per application, windows being created,
/// focused, moved, resized, minimized, retitled and destroyed. It keeps a `WindowState` for every
/// window, and reports each change to a window to its subscribers as the window's old and new
/// state and the events that amounts to.
///
/// Every Accessibility request it makes is made by an application's worker, on that worker's own
/// queue, so an application that's slow to answer, or never does, only delays what the store
/// knows about that application's windows. Nothing the store does on the main thread waits on an
/// application, with one bounded exception: when asked for windows, it checks its picture against
/// the WindowServer (which never waits on applications), and if the WindowServer has a window on
/// screen that the store hasn't heard of yet (one that has only just been created, e.g. by the
/// same piece of JavaScript), it gives the application's worker a moment to find it.
///
/// macOS doesn't promise to deliver every notification, so windows the WindowServer no longer
/// has are dropped whenever the store is asked for windows, and every so often each worker asks
/// its windows whether they still exist. It keeps each tracked window's `HSWindow` and
/// application's `HSApplication` (from `AXObjectCache`), so the same ones are handed out each time.
///
/// An application can turn Accessibility off for itself (e.g. Firefox in kiosk mode), refusing
/// every request with `kAXErrorAPIDisabled`. The store takes that refusal as final until the
/// application quits, and remembers it, so `inaccessibleApplications()` can say which
/// applications it can't see the windows of.
///
/// Background applications that own no windows are left alone until they do: many (e.g.
/// Electron helpers re-run as Node processes) never answer Accessibility requests.
@_documentation(visibility: private)
@MainActor
final class WindowStore {
    static let shared = WindowStore()

    /// One change to one window
    struct Change {
        let windowID: Int
        let old: WindowState?
        let new: WindowState?
        let events: [HSWindowFilterEvent]
        /// The window, still usable for its ID, title, etc. after it's destroyed
        let window: HSWindow
        /// A window that already existed, found late (e.g. its application couldn't be watched
        /// at first): subscribers should record it without emitting anything
        var isSilent = false
    }

    /// A window, with what a filter's `windows()` needs to sort it
    struct Entry {
        let state: WindowState
        let window: HSWindow
        let createdAt: Double
        let focusedAt: Double
    }

    typealias Handler = @MainActor (Change) -> Void
    typealias InaccessibleHandler = @MainActor (NSRunningApplication) -> Void

    /// Keeps a subscriber's handler registered until it's cancelled or released
    final class Subscription {
        fileprivate weak var store: WindowStore?
        /// Never reused, unlike an object's address, so a change queued for a cancelled
        /// subscription can't reach a later one
        fileprivate let id: Int

        fileprivate init(store: WindowStore, id: Int) {
            self.store = store
            self.id = id
        }

        isolated deinit {
            store?.unsubscribe(id)
        }

        func cancel() {
            store?.unsubscribe(id)
        }
    }

    /// How long a window must stop moving, resizing or changing its title before its new state
    /// is read. Internal so tests can shorten it.
    static var settleDelay: Duration = .milliseconds(200)

    /// Applications whose windows aren't worth asking for: helper processes that never have any
    static let ignoredBundleIDs: Set<String> = [
        "com.apple.WebKit.WebContent",
        "com.apple.WebKit.Networking",
        "com.apple.WebKit.GPU",
        "com.apple.universalcontrol",
        "com.apple.hiservices-xpcservice",
        "com.hnc.Discord.helper.Renderer",
    ]

    /// How long after starting a request for windows may wait for the first look at every
    /// application to finish
    static let initialScanWait: TimeInterval = 1

    /// How long a request for windows may wait for the workers to find windows the WindowServer
    /// has on screen that the store hasn't heard of yet
    static let newWindowWait: TimeInterval = 0.25

    /// How often to look for windows and applications that have gone without saying so
    private static let sweepInterval: Duration = .seconds(60)

    /// How often to check whether background applications left alone have opened a window
    private static let dormantPollInterval: Duration = .seconds(1)

    /// How many times to try again to read a window that can't be read right now
    private static let maxRefreshRetries = 3

    /// How long a window may be on no Space before it's taken to be gone. A window can be created
    /// (and reported) a moment before it's ordered onto one.
    private static let offSpaceGrace: Duration = .seconds(1)

    /// How often to check whether a new window that was on no Space has been put on one, and how
    /// long to keep checking. It usually takes less than 0.1s.
    private static let spaceCheckInterval: Duration = .milliseconds(50)
    private static let spaceCheckLimit: Duration = .seconds(3)

    /// The Spaces a window is on. Internal so tests can delay a new window being put on one.
    static var spacesOfWindow: (CGWindowID) -> [HSSkyLight.SpaceID] = { HSSkyLight.shared?.spaces(forWindow: $0) ?? [] }

    /// Tracked applications and windows keep their `HSApplication` and `HSWindow` alive, so the
    /// same object is handed to JavaScript each time (see `AXObjectCache`)
    private struct TrackedApp {
        let app: NSRunningApplication
        let application: HSApplication
    }

    private struct TrackedWindow {
        /// Can change while the window lives on: see `replaceElement(ofWindowWithID:with:)`
        var element: UIElement
        let window: HSWindow
        var state: WindowState
        let createdAt: Double
        var focusedAt: Double
        /// Whether its subrole has been read since it was last minimized or hidden
        var subroleFreshness: SubroleFreshness = .fresh
        /// When the store started tracking it
        var trackedAt: ContinuousClock.Instant = .now
    }

    /// Whether a window's subrole has been read since it was last minimized or hidden, which
    /// macOS reports as an AXDialog. See `reconcileSubrole(read:previous:isVisible:freshness:now:grace:)`.
    enum SubroleFreshness: Equatable {
        /// Read while visible
        case fresh
        /// Not read since it was minimized or hidden
        case stale
        /// Shown again at this moment, but still said it was a dialog when read since
        case shown(since: ContinuousClock.Instant)
    }

    /// Something for subscribers, waiting to be handed to them
    /// Something for subscribers, waiting to be handed to them: the subscriptions it's for are
    /// those there were when it happened, and it's only handed to those still there
    private enum Outgoing {
        case change(Change, subscriptions: [Int])
        case inaccessible(NSRunningApplication, subscriptions: [Int])
    }

    private var handlers: [Int: Handler] = [:]
    private var inaccessibleHandlers: [Int: InaccessibleHandler] = [:]
    private var nextSubscriptionID = 0
    private var workspaceObservers: [any NSObjectProtocol] = []
    private var screenObserver: (any NSObjectProtocol)?
    private var applicationsSubscription: RunningApplicationsMonitor.Subscription?

    private lazy var inbox = WindowStoreInbox {
        // Called on the main queue
        MainActor.assumeIsolated {
            WindowStore.shared.drain(deliver: true)
        }
    }

    /// Every application with a worker, watched or not yet
    private var workers: [pid_t: AXAppWorker] = [:]
    private var runningApps: [pid_t: NSRunningApplication] = [:]
    /// Applications being watched
    private var apps: [pid_t: TrackedApp] = [:]
    /// Background applications that owned no windows when last looked at
    private var dormant: [pid_t: NSRunningApplication] = [:]
    private var windows: [Int: TrackedWindow] = [:]
    private var activePID: pid_t?
    private var focusedWindowID: Int?
    /// Applications that have refused Accessibility requests, until they quit
    private var inaccessibleApps: [pid_t: NSRunningApplication] = [:]

    /// The WindowServer windows of each application that the store has asked its worker to look
    /// for, so it doesn't ask again until something suggests they may be found now
    private var lookedFor: [pid_t: Set<CGWindowID>] = [:]

    /// Barriers sent to workers that haven't come back yet
    private var pendingTokens: Set<Int> = []
    private var nextToken = 0
    /// The barriers after each worker's first look at its application
    private var initialTokens: Set<Int> = []
    private var startedAt: Date?

    private var outbox: [Outgoing] = []
    private var isDraining = false
    private var isFlushing = false
    private var isFlushScheduled = false

    /// Scans waiting to look again for windows of applications that were too busy to answer, and
    /// how many times each has been too busy in a row
    private var busyRescans: [pid_t: (task: Task<Void, Never>, attempts: Int, announce: Bool)] = [:]

    /// Pending work: per-window settle delays, the Space-change refresh, the sweep and the poll
    private var settleTasks: [Int: Task<Void, Never>] = [:]
    /// Windows that couldn't be read on their last refresh, and how many times that's happened
    private var refreshRetries: [Int: Int] = [:]
    private var refreshTask: Task<Void, Never>?
    private var sweepTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?

    private init() {}

    /// Whether it has started watching
    private(set) var isRunning = false

    /// Whether an application is being watched, for tests
    func isWatching(_ pid: pid_t) -> Bool {
        drain(deliver: false)
        return apps[pid] != nil
    }

    // MARK: - Subscribers

    /// Registers `handler` for every window change, starting to watch windows if nothing was
    func subscribe(_ handler: @escaping Handler) -> Subscription {
        let subscription = makeSubscription()
        handlers[subscription.id] = handler
        startIfNeeded()
        return subscription
    }

    /// Registers `handler` for every application found to have turned Accessibility off from now
    /// on (the ones already known are in `inaccessibleApplications()`), starting to watch windows
    /// if nothing was
    func subscribeToInaccessibleApplications(_ handler: @escaping InaccessibleHandler) -> Subscription {
        let subscription = makeSubscription()
        inaccessibleHandlers[subscription.id] = handler
        startIfNeeded()
        return subscription
    }

    private func makeSubscription() -> Subscription {
        nextSubscriptionID += 1
        return Subscription(store: self, id: nextSubscriptionID)
    }

    private func unsubscribe(_ id: Int) {
        handlers.removeValue(forKey: id)
        inaccessibleHandlers.removeValue(forKey: id)
    }

    private func deliver(_ change: Change) {
        guard !handlers.isEmpty else { return }
        outbox.append(.change(change, subscriptions: Array(handlers.keys)))
    }

    /// Hands subscribers what's waiting for them. Not while already doing so: a subscriber that
    /// asks for windows mustn't be handed changes in the middle of another's.
    private func flush() {
        isFlushScheduled = false
        guard !isFlushing else { return }
        isFlushing = true
        defer { isFlushing = false }
        while !outbox.isEmpty {
            switch outbox.removeFirst() {
            case let .change(change, subscriptions):
                // Looked up each time: an earlier handler may have cancelled a later subscription
                for id in subscriptions {
                    handlers[id]?(change)
                }
            case let .inaccessible(app, subscriptions):
                for id in subscriptions {
                    inaccessibleHandlers[id]?(app)
                }
            }
        }
    }

    private func scheduleFlush() {
        guard !outbox.isEmpty, !isFlushScheduled else { return }
        isFlushScheduled = true
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                WindowStore.shared.flush()
            }
        }
    }

    // MARK: - Inaccessible applications

    /// Whether an Accessibility error means the application has turned Accessibility off for
    /// itself, so asking again is pointless until it quits. Hammerspoon not being trusted gives
    /// the same error for every application, so it only counts while Hammerspoon is trusted.
    nonisolated static func isFinalRefusal(_ error: AXError, isTrusted: Bool) -> Bool {
        error == .apiDisabled && isTrusted
    }

    /// The running applications that have turned Accessibility off, so their windows can't be seen
    func inaccessibleApplications() -> [NSRunningApplication] {
        guard AXIsProcessTrusted() else { return [] }
        startIfNeeded()
        waitForInitialScans()
        return inaccessibleApps.values.filter { !$0.isTerminated }.sorted { $0.resolvedPID < $1.resolvedPID }
    }

    /// Remembers that an application has turned Accessibility off, telling subscribers if `announce`
    private func applicationRefused(_ app: NSRunningApplication, announce: Bool) {
        let pid = app.resolvedPID
        guard inaccessibleApps[pid] == nil else { return }
        inaccessibleApps[pid] = app
        AKDebug("WindowStore: \(app.localizedName ?? "PID \(pid)") has turned Accessibility off; not asking again until it quits")
        guard announce, !inaccessibleHandlers.isEmpty else { return }
        outbox.append(.inaccessible(app, subscriptions: Array(inaccessibleHandlers.keys)))
    }

    // MARK: - Asking for windows

    /// Every window of the given applications (all of them if nil), from front to back within
    /// each application, once the picture has been checked against the WindowServer
    func entries(ofPIDs pids: Set<pid_t>? = nil) -> [Entry] {
        guard let snapshot = prepareForQuery(pids) else { return [] }
        return windows.values
            .filter { apps[$0.state.pid] != nil && (pids?.contains($0.state.pid) ?? true) }
            .sorted { (snapshot.stackingOrder[CGWindowID($0.state.id)] ?? .max, $0.state.id)
                < (snapshot.stackingOrder[CGWindowID($1.state.id)] ?? .max, $1.state.id) }
            .map { Entry(state: $0.state, window: $0.window, createdAt: $0.createdAt, focusedAt: $0.focusedAt) }
    }

    /// Every window of these applications, application by application, front to back within each
    func entries(of applications: [NSRunningApplication]) -> [Entry] {
        let pids = applications.map(\.resolvedPID)
        let byPID = Dictionary(grouping: entries(ofPIDs: Set(pids)), by: \.state.pid)
        return pids.flatMap { byPID[$0] ?? [] }
    }

    /// Every window of these applications, application by application, front to back within each
    func windows(of applications: [NSRunningApplication]) -> [HSWindow] {
        entries(of: applications).map(\.window)
    }

    /// The window with this ID, looking for it if it isn't known yet
    func window(forID id: Int) -> HSWindow? {
        guard id > 0, let windowID = CGWindowID(exactly: id) else { return nil }
        if let pid = windows[id]?.state.pid ?? WindowServerSnapshot.ownerPID(of: windowID) {
            _ = prepareForQuery([pid])
        }
        if let window = trackedWindow(withID: id) {
            return window
        }
        // Not found yet: it may be minimized, hidden or on another Space, and never seen, or its
        // application may not be watched yet
        guard isRunning, let pid = WindowServerSnapshot.ownerPID(of: windowID) else { return nil }
        if workers[pid] == nil, let app = NSRunningApplication(processIdentifier: pid),
           let token = beginWatching(app, announce: false, snapshot: WindowServerSnapshot.current(), evenWithoutWindows: true) {
            wait(for: [token], until: Date().addingTimeInterval(Self.newWindowWait * 2))
            if let window = trackedWindow(withID: id) {
                return window
            }
        }
        guard let worker = workers[pid], apps[pid] != nil else { return nil }
        lookedFor[pid, default: []].insert(windowID)
        worker.rearm()
        worker.scan(announce: false, probing: WindowServerSnapshot.isOnAnySpace(windowID) ? [windowID] : [])
        wait(for: [barrier(worker)], until: Date().addingTimeInterval(Self.newWindowWait * 2))
        return trackedWindow(withID: id)
    }

    /// A window's state: the tracked one, or read now for a window that isn't tracked
    func state(of window: HSWindow) -> WindowState? {
        // No filter sees windows the store never would
        guard Self.isCandidate(window.app) else { return nil }
        startIfNeeded()
        drain(deliver: false)
        if let tracked = windows[window.id] {
            return tracked.state
        }
        let frontmost = NSWorkspace.shared.frontmostApplication
        let focusedID = frontmost.flatMap { Self.focusedWindowID(of: $0) }
        return Self.readState(of: window.element, app: window.app, id: window.id, currentSpaces: Self.currentSpaceIDs(),
                              focusedWindowID: focusedID, activePID: frontmost?.resolvedPID)
    }

    /// The tracked window with this ID, if any, as things stand
    func trackedWindow(withID id: Int) -> HSWindow? {
        guard let tracked = windows[id], apps[tracked.state.pid] != nil else { return nil }
        return tracked.window
    }

    /// Brings the picture up to date for a request: handles what the workers have found, waits
    /// for the first look at every application if it's still going (only just after starting),
    /// then checks the picture against the WindowServer
    /// - Returns: The WindowServer's windows, or nil if the store can't run
    private func prepareForQuery(_ pids: Set<pid_t>?) -> WindowServerSnapshot? {
        startIfNeeded()
        guard isRunning else { return nil }
        waitForInitialScans()
        let snapshot = WindowServerSnapshot.current()
        reconcile(with: snapshot, pids: pids)
        return snapshot
    }

    private func waitForInitialScans() {
        drain(deliver: false)
        guard !initialTokens.isEmpty, let startedAt else { return }
        wait(for: initialTokens, until: startedAt.addingTimeInterval(Self.initialScanWait))
        // Whatever's still going is left to finish in its own time
        initialTokens.removeAll()
    }

    /// Checks the picture against the WindowServer. Windows it no longer has, or has had on no
    /// Space for a while (closed, but kept by their application), are gone. Windows on screen that aren't known yet
    /// are new, so their applications' workers are given a moment to find them; windows off
    /// screen that aren't known are looked for in the background.
    private func reconcile(with snapshot: WindowServerSnapshot, pids: Set<pid_t>?) {
        func isWanted(_ pid: pid_t) -> Bool { pids?.contains(pid) ?? true }

        var gone: [pid_t: [(id: CGWindowID, reason: String)]] = [:]
        let now = ContinuousClock.now
        for (id, tracked) in windows where isWanted(tracked.state.pid) {
            let pid = tracked.state.pid
            let windowID = CGWindowID(id)
            if !snapshot.contains(windowID) {
                gone[pid, default: []].append((windowID, "the WindowServer no longer has it"))
            } else if !tracked.state.isAwaitingSpace // Still being waited for: see `awaitSpace(_:)`
                        && now - tracked.trackedAt > Self.offSpaceGrace
                        && !(snapshot.onScreenIDs[pid]?.contains(windowID) ?? false)
                        && !WindowServerSnapshot.isOnAnySpace(windowID) {
                gone[pid, default: []].append((windowID, "it isn't on any Space"))
            }
        }
        for (pid, goneWindows) in gone {
            for window in goneWindows {
                windowDisappeared(Int(window.id), because: window.reason)
            }
            workers[pid]?.forget(goneWindows.map(\.id))
        }

        var tokens = Set<Int>()
        for (pid, ids) in snapshot.onScreenIDs where isWanted(pid) {
            let unknown = unknownWindows(ids, of: pid)
            guard !unknown.isEmpty else { continue }
            lookedFor[pid, default: []].formUnion(unknown)
            if let worker = workers[pid] {
                if apps[pid] != nil {
                    worker.scan(announce: true, probing: [])
                }
                tokens.insert(barrier(worker))
            } else if let app = dormant[pid] ?? NSRunningApplication(processIdentifier: pid),
                      let token = beginWatching(app, announce: true, snapshot: snapshot) {
                tokens.insert(token)
            }
        }

        for (pid, ids) in snapshot.offScreenIDs where isWanted(pid) {
            guard let worker = workers[pid], apps[pid] != nil else {
                // A background application left alone for having no windows may have opened one
                // and minimized it (or put it on another Space) before the poll saw it on screen
                if let app = dormant[pid], !unknownWindows(ids, of: pid).filter(WindowServerSnapshot.isOnAnySpace).isEmpty,
                   let token = beginWatching(app, announce: true, snapshot: snapshot) {
                    tokens.insert(token)
                }
                continue
            }
            let unknown = unknownWindows(ids, of: pid)
            guard !unknown.isEmpty else { continue }
            lookedFor[pid, default: []].formUnion(unknown)
            let onSpace = unknown.filter(WindowServerSnapshot.isOnAnySpace)
            if !onSpace.isEmpty {
                worker.scan(announce: false, probing: onSpace)
            }
        }

        if !tokens.isEmpty {
            wait(for: tokens, until: Date().addingTimeInterval(Self.newWindowWait))
        }
    }

    /// The windows among `ids` that aren't tracked, and haven't been looked for
    private func unknownWindows(_ ids: Set<CGWindowID>, of pid: pid_t) -> Set<CGWindowID> {
        ids.filter { windows[Int($0)] == nil }.subtracting(lookedFor[pid] ?? [])
    }

    /// The off-screen windows on some Space that the WindowServer says an application owns, for
    /// its worker to probe for if it can't find them otherwise
    private func probeTargets(of pid: pid_t, in snapshot: WindowServerSnapshot) -> Set<CGWindowID> {
        (snapshot.offScreenIDs[pid] ?? []).filter { windows[Int($0)] == nil && WindowServerSnapshot.isOnAnySpace($0) }
    }

    // MARK: - Workers' events

    /// Sends a worker a barrier, returning its token
    private func barrier(_ worker: AXAppWorker) -> Int {
        nextToken += 1
        pendingTokens.insert(nextToken)
        worker.barrier(nextToken)
        return nextToken
    }

    /// Handles the events waiting until the barriers with these tokens have come back, or
    /// `deadline` has passed. Changes are handed to subscribers afterwards, not while waiting.
    private func wait(for tokens: Set<Int>, until deadline: Date) {
        while true {
            drain(deliver: false)
            guard !pendingTokens.isDisjoint(with: tokens), inbox.wait(until: deadline) else { break }
        }
        drain(deliver: false)
    }

    /// Handles every event the workers have sent
    /// - Parameter deliver: Whether to hand the changes to subscribers now, rather than once the
    ///   main thread is free
    func drain(deliver: Bool) {
        if !isDraining {
            isDraining = true
            defer { isDraining = false }
            while true {
                let events = inbox.takeAll()
                if events.isEmpty { break }
                for event in events {
                    handle(event)
                }
            }
        }
        if deliver {
            flush()
        } else {
            scheduleFlush()
        }
    }

    private func handle(_ event: WorkerEvent) {
        switch event {
        case .watched(let pid):
            guard workers[pid] != nil, let app = runningApps[pid] else { return }
            apps[pid] = TrackedApp(app: app, application: AXObjectCache.shared.application(for: app))
        case let .refused(pid, announce):
            guard let app = runningApps[pid] else { return }
            dropWorker(pid)
            applicationRefused(app, announce: announce)
        case .gaveUp(let pid):
            // Watching it is tried again if it's activated
            dropWorker(pid)
        case let .scanned(pid, found, focusedID, announce, isBusy):
            guard apps[pid] != nil else { return }
            if isBusy {
                // Nothing could be looked for, so look again once it may answer
                scheduleRescan(of: pid, announce: announce)
                return
            }
            busyRescans.removeValue(forKey: pid)?.task.cancel()
            if pid == activePID, let focusedID {
                setFocusedWindow(focusedID)
            }
            let zOrder = announce || found.isEmpty ? [:] : Self.onScreenZOrder()
            for window in found {
                windowAppeared(window, pid: pid, announce: announce, zOrder: zOrder)
            }
        case let .created(pid, window):
            // A new window may be one that couldn't be found before
            lookedFor[pid] = nil
            windowAppeared(window, pid: pid, announce: true)
        case let .focusChanged(pid, id, window):
            if let window {
                windowAppeared(window, pid: pid, announce: true)
            }
            if pid == activePID {
                setFocusedWindow(id)
            }
        case let .destroyed(pid, id):
            guard windows[id]?.state.pid == pid else { return }
            windowDisappeared(id, because: "its element was destroyed")
        case let .changed(pid, id):
            guard windows[id]?.state.pid == pid else { return }
            settle(id)
        case let .minimizedChanged(pid, id):
            guard windows[id]?.state.pid == pid else { return }
            refresh(id)
        case let .read(pid, id, read, isGone):
            guard windows[id]?.state.pid == pid else { return }
            readFinished(id, read: read, isGone: isGone)
        case .barrier(let token):
            pendingTokens.remove(token)
        }
    }

    // MARK: - Starting

    /// Starts watching, unless it already is, or Hammerspoon can't use Accessibility yet
    func startIfNeeded() {
        guard !isRunning, AXIsProcessTrusted() else { return }
        isRunning = true
        startedAt = Date()
        AKDebug("WindowStore: starting")

        let center = NSWorkspace.shared.notificationCenter
        func observe(_ name: Notification.Name, _ action: @escaping @MainActor (WindowStore, NSRunningApplication) -> Void) {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let pid = app.resolvedPID
                MainActor.assumeIsolated {
                    // An application that has quit may no longer be found by its PID; one that's
                    // tracked, or remembered as refusing, still has to be cleaned up
                    guard let self,
                          let app = NSRunningApplication(processIdentifier: pid) ?? self.runningApps[pid] ?? self.inaccessibleApps[pid]
                    else { return }
                    action(self, app)
                }
            })
        }
        // Launches and terminations come from RunningApplicationsMonitor, since NSWorkspace only
        // posts them for regular applications, not agents such as Siri (#567). An application
        // that stops being background-only may have windows from then on.
        applicationsSubscription = RunningApplicationsMonitor.shared.subscribe { [weak self] event in
            guard let self else { return }
            switch event.kind {
            case .didLaunch, .didChangeActivationPolicy:
                beginWatching(event.application, announce: true, snapshot: WindowServerSnapshot.current())
            case .didTerminate:
                applicationTerminated(event.application.resolvedPID)
            case .willLaunch:
                break
            }
        }
        observe(NSWorkspace.didActivateApplicationNotification) { $0.applicationActivated($1) }
        observe(NSWorkspace.didHideApplicationNotification) { $0.applicationHiddenChanged($1.resolvedPID, hidden: true) }
        observe(NSWorkspace.didUnhideApplicationNotification) { $0.applicationHiddenChanged($1.resolvedPID, hidden: false) }
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRefresh() }
        })
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRefresh() }
        }

        activePID = NSWorkspace.shared.frontmostApplication?.resolvedPID
        let snapshot = WindowServerSnapshot.current()
        for app in NSWorkspace.shared.runningApplications {
            if let token = beginWatching(app, announce: false, snapshot: snapshot) {
                initialTokens.insert(token)
            }
        }
        AKDebug("WindowStore: watching \(workers.count) applications, leaving \(dormant.count) background applications without windows alone")
        scheduleSweep()
        schedulePoll()
    }

    // MARK: - Applications

    /// Whether an application might have windows worth tracking
    static func isCandidate(_ app: NSRunningApplication) -> Bool {
        guard app.activationPolicy != .prohibited, !app.isTerminated else { return false }
        if let bundleID = app.bundleIdentifier, ignoredBundleIDs.contains(bundleID) { return false }
        return true
    }

    /// Makes an application's worker, which starts watching it and looks for its windows. A
    /// background application that owns no windows is left alone until it does (see `schedulePoll()`).
    /// - Parameters:
    ///   - announce: Whether its windows are reported as created, rather than tracked silently as
    ///     windows that already existed
    ///   - evenWithoutWindows: Whether to watch a background application that owns no windows
    ///     (e.g. because it has been activated, so is likely to have some soon)
    /// - Returns: The token of a barrier sent after the worker's first look, or nil if no worker was made
    @discardableResult
    private func beginWatching(_ app: NSRunningApplication, announce: Bool, snapshot: WindowServerSnapshot,
                               evenWithoutWindows: Bool = false) -> Int? {
        let pid = app.resolvedPID
        guard isRunning, pid > 0, workers[pid] == nil, inaccessibleApps[pid] == nil, Self.isCandidate(app) else { return nil }
        if !evenWithoutWindows, app.activationPolicy != .regular, pid != AXSelfRequestGuard.ownProcessID, !snapshot.ownsWindows(pid) {
            dormant[pid] = app
            return nil
        }
        dormant.removeValue(forKey: pid)
        let worker = AXAppWorker(pid: pid, inbox: inbox)
        workers[pid] = worker
        runningApps[pid] = app
        let probing = probeTargets(of: pid, in: snapshot)
        lookedFor[pid, default: []].formUnion(probing)
        worker.start(announce: announce, probing: probing)
        return barrier(worker)
    }

    /// Looks for an application's windows again after a scan it was too busy to answer, backing
    /// off from one second to 30 while it stays busy. Windows looked for meanwhile stay looked
    /// for, so asking for windows doesn't wait on it each time.
    /// - Parameter announce: Whether the busy scan was for new windows. Windows that already
    ///   existed stay unannounced if any scan being retried was for them: a window that's really
    ///   new announces itself with its own AXWindowCreated anyway.
    private func scheduleRescan(of pid: pid_t, announce: Bool) {
        let attempts = (busyRescans[pid]?.attempts ?? 0) + 1
        let announce = announce && (busyRescans[pid]?.announce ?? true)
        busyRescans[pid]?.task.cancel()
        let delay = min(30, 1 << min(attempts - 1, 5))
        let task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, let worker = self.workers[pid], self.apps[pid] != nil else { return }
            worker.scan(announce: announce, probing: self.probeTargets(of: pid, in: WindowServerSnapshot.current()))
        }
        busyRescans[pid] = (task, attempts, announce)
    }

    private func dropWorker(_ pid: pid_t) {
        busyRescans.removeValue(forKey: pid)?.task.cancel()
        workers.removeValue(forKey: pid)?.stop()
        runningApps.removeValue(forKey: pid)
        lookedFor.removeValue(forKey: pid)
    }

    private func applicationTerminated(_ pid: pid_t) {
        inaccessibleApps.removeValue(forKey: pid)
        dormant.removeValue(forKey: pid)
        for (id, tracked) in windows where tracked.state.pid == pid {
            windowDisappeared(id, because: "its application quit")
        }
        apps.removeValue(forKey: pid)
        dropWorker(pid)
        if activePID == pid {
            activePID = nil
        }
        scheduleFlush()
    }

    private func applicationActivated(_ app: NSRunningApplication) {
        let pid = app.resolvedPID
        let previous = activePID
        activePID = pid
        if workers[pid] == nil, inaccessibleApps[pid] == nil {
            // An active application has windows worth watching, even a background one
            beginWatching(app, announce: true, snapshot: WindowServerSnapshot.current(), evenWithoutWindows: true)
        }
        for (id, tracked) in windows where tracked.state.pid == pid || tracked.state.pid == previous {
            update(id) { $0.isAppActive = $0.pid == pid }
        }
        if inaccessibleApps[pid] != nil {
            // It would refuse to say which window is focused; none of its windows are tracked
            setFocusedWindow(nil)
        } else if let worker = workers[pid] {
            // The previous application's window lost focus now; the new one's is read
            if let focusedWindowID, windows[focusedWindowID]?.state.pid != pid {
                setFocusedWindow(nil)
            }
            lookedFor[pid] = nil
            worker.rearm()
            if apps[pid] != nil {
                worker.readFocused()
            }
        }
        scheduleFlush()
    }

    private func applicationHiddenChanged(_ pid: pid_t, hidden: Bool) {
        for (id, tracked) in windows where tracked.state.pid == pid {
            update(id) { $0.isAppHidden = hidden }
            // macOS reports every window of a hidden application as an AXDialog, so a window
            // read while it was hidden (e.g. after a title change) is read again once it's shown,
            // as one restored from the Dock is. It can take a moment to report its real subrole.
            if !hidden {
                settle(id)
            }
        }
        // An application unhidden by activating it has no focused window to read until it's shown
        if !hidden, pid == activePID, apps[pid] != nil {
            workers[pid]?.readFocused()
        }
        scheduleFlush()
    }

    // MARK: - Windows

    /// Starts tracking a window a worker has found, and reports it (or with `announce` false,
    /// tracks a window that already existed, without reporting it). A window already tracked
    /// under another element has had its element replaced.
    private func windowAppeared(_ found: FoundWindow, pid: pid_t, announce: Bool, zOrder: [Int: Int] = [:]) {
        guard let app = apps[pid] else { return }
        let id = found.id
        let element = found.element.element
        if let tracked = windows[id] {
            if tracked.state.pid == pid, tracked.element != element {
                replaceElement(ofWindowWithID: id, with: element)
            }
            return
        }
        let state = Self.makeState(found.read, app: app.app, id: id, currentSpaces: Self.currentSpaceIDs(),
                                   focusedWindowID: focusedWindowID, activePID: activePID, mayAwaitSpace: true)
        defer {
            if state.isAwaitingSpace {
                awaitSpace(id)
            }
        }
        let now = Date().timeIntervalSince1970
        guard announce else {
            // Windows that existed before the store saw them have no real creation or focus
            // times, so, as in Hammerspoon 1, they're given made-up ones older than any real one:
            // creation order follows window IDs, and focus order follows the windows' order on
            // screen, front to back
            let focusedAt = state.hasFocus ? now : now - 1 - Double(zOrder[id] ?? (100_000 + id))
            track(element, state: state, createdAt: now - 1_000_000 + Double(id) / 1000, focusedAt: focusedAt)
            if let tracked = windows[id] {
                deliver(Change(windowID: id, old: nil, new: state, events: [], window: tracked.window, isSilent: true))
            }
            return
        }
        track(element, state: state, createdAt: now, focusedAt: state.hasFocus ? now : 0)
        if let tracked = windows[id] {
            deliver(Change(windowID: id, old: nil, new: state, events: HSWindowFilterEvent.changes(from: nil, to: state), window: tracked.window))
        }
    }

    /// Watches for macOS putting a new window on a Space, and reports it once it has. A window is
    /// often announced a moment before that happens, and nothing says when it does, so without this
    /// it would be taken not to be on the current Space until something else about it changed (#659).
    private func awaitSpace(_ id: Int) {
        Task { [weak self] in
            let deadline = ContinuousClock.now + Self.spaceCheckLimit
            while true {
                try? await Task.sleep(for: Self.spaceCheckInterval)
                // It may have gone, or been read again since it was put on a Space
                guard let self, self.windows[id]?.state.isAwaitingSpace == true else { return }
                let placement = Self.placement(ofWindowWithID: id, currentSpaces: Self.currentSpaceIDs())
                guard placement.isOnAnySpace || ContinuousClock.now >= deadline else { continue }
                self.update(id) {
                    $0.isOnCurrentSpace = placement.isOnCurrentSpace
                    $0.isAwaitingSpace = false
                }
                self.scheduleFlush()
                return
            }
        }
    }

    /// Records a window, without reporting it
    private func track(_ element: UIElement, state: WindowState, createdAt: Double, focusedAt: Double) {
        guard let app = apps[state.pid] else { return }
        AKGarbage("WindowStore: tracking \(state.appName) window \(state.id)")
        windows[state.id] = TrackedWindow(element: element, window: AXObjectCache.shared.window(element: element, app: app.app, id: state.id),
                                          state: state, createdAt: createdAt, focusedAt: focusedAt,
                                          subroleFreshness: state.isVisible ? .fresh : .stale)
    }

    /// Moves a tracked window to a new element, keeping it tracked. Some applications replace a
    /// window's element while keeping the window and its ID (Zoom does when a meeting starts), and
    /// the new element's AXWindowCreated can arrive before the old one's AXUIElementDestroyed.
    /// That would otherwise be ignored as a window already tracked, leaving the old element's
    /// destruction to remove the window altogether (#563). The worker has already stopped
    /// listening to the old element, so its destruction goes unnoticed.
    private func replaceElement(ofWindowWithID id: Int, with element: UIElement) {
        guard var tracked = windows[id], let app = apps[tracked.state.pid] else { return }
        AKGarbage("WindowStore: \(tracked.state.appName) window \(id) has a new accessibility element")
        tracked.element = element
        windows[id] = tracked
        // Hands the window's HSWindow the new element too
        _ = AXObjectCache.shared.window(element: element, app: app.app, id: id)
        // The new element may differ from the old one (e.g. in its title)
        settle(id)
    }

    private func windowDisappeared(_ id: Int, because reason: String) {
        guard let tracked = windows.removeValue(forKey: id) else { return }
        AKGarbage("WindowStore: stopped tracking \(tracked.state.appName) window \(id), because \(reason)")
        settleTasks.removeValue(forKey: id)?.cancel()
        refreshRetries.removeValue(forKey: id)
        if focusedWindowID == id {
            focusedWindowID = nil
        }
        guard apps[tracked.state.pid] != nil else { return }
        deliver(Change(windowID: id, old: tracked.state, new: nil, events: HSWindowFilterEvent.changes(from: tracked.state, to: nil), window: tracked.window))
    }

    /// Changes part of a window's state, and reports it
    private func update(_ id: Int, _ change: (inout WindowState) -> Void) {
        guard var tracked = windows[id], apps[tracked.state.pid] != nil else { return }
        let old = tracked.state
        change(&tracked.state)
        guard tracked.state != old else { return }
        if !tracked.state.isVisible {
            tracked.subroleFreshness = .stale
        }
        if tracked.state.hasFocus && !old.hasFocus {
            tracked.focusedAt = Date().timeIntervalSince1970
        }
        windows[id] = tracked
        deliver(Change(windowID: id, old: old, new: tracked.state, events: HSWindowFilterEvent.changes(from: old, to: tracked.state), window: tracked.window))
    }

    /// Asks for a window to be read again, reporting any change once it has been
    private func refresh(_ id: Int) {
        settleTasks.removeValue(forKey: id)?.cancel()
        guard let tracked = windows[id], let worker = workers[tracked.state.pid] else { return }
        worker.read([id])
    }

    /// A window has been read again. A window whose element AX says is invalid has gone. One that
    /// just can't be read right now (e.g. its application is busy) keeps its last state, and is
    /// tried again a few times.
    private func readFinished(_ id: Int, read: WindowRead?, isGone: Bool) {
        guard let tracked = windows[id], let app = apps[tracked.state.pid] else { return }
        guard let read else {
            if isGone {
                windowDisappeared(id, because: "its element is no longer valid")
            } else if refreshRetries[id, default: 0] < Self.maxRefreshRetries {
                refreshRetries[id, default: 0] += 1
                settle(id)
            }
            return
        }
        refreshRetries.removeValue(forKey: id)
        var state = Self.makeState(read, app: app.app, id: id, currentSpaces: Self.currentSpaceIDs(),
                                   focusedWindowID: focusedWindowID, activePID: activePID,
                                   mayAwaitSpace: tracked.state.isAwaitingSpace)
        let subrole = Self.reconcileSubrole(read: state.subrole, previous: tracked.state.subrole, isVisible: state.isVisible,
                                            freshness: tracked.subroleFreshness, now: .now, grace: Self.settleDelay)
        state.subrole = subrole.subrole
        windows[id]?.subroleFreshness = subrole.freshness
        if subrole.readAgain {
            settle(id)
        }
        update(id) { $0 = state }
    }

    /// What a window's subrole is after reading it again.
    ///
    /// macOS reports a minimized or hidden window as an AXDialog, so a window keeps the subrole it
    /// was last seen with until it's shown again. Even then it can take a moment to report its
    /// real subrole, so a window that has been shown again for less than `grace`, and still says
    /// it's a dialog, keeps its subrole too, and is read again later, however many other reads
    /// (e.g. after screen changes) come in between.
    /// - Parameters:
    ///   - read: The subrole just read
    ///   - previous: The subrole the window had
    ///   - isVisible: Whether the window is visible now
    ///   - freshness: Whether its subrole has been read since it was last minimized or hidden
    ///   - now: The time now
    ///   - grace: How long a window shown again may say it's a dialog before it's believed
    /// - Returns: The window's subrole and freshness, and whether to read it again shortly
    nonisolated static func reconcileSubrole(read: String?, previous: String?, isVisible: Bool, freshness: SubroleFreshness,
                                             now: ContinuousClock.Instant, grace: Duration)
        -> (subrole: String?, freshness: SubroleFreshness, readAgain: Bool) {
        guard isVisible else { return (previous, .stale, false) }
        let shownSince: ContinuousClock.Instant
        switch freshness {
        case .fresh: return (read, .fresh, false)
        case .stale: shownSince = now
        case .shown(let since): shownSince = since
        }
        if read == UIElement.Role.Subrole.dialog.rawValue, previous != read, now - shownSince < grace {
            return (previous, .shown(since: shownSince), true)
        }
        return (read, .fresh, false)
    }

    /// Refreshes a window once it has stopped moving, resizing or changing its title for a moment
    private func settle(_ id: Int) {
        settleTasks[id]?.cancel()
        settleTasks[id] = Task { [weak self] in
            try? await Task.sleep(for: Self.settleDelay)
            guard !Task.isCancelled else { return }
            self?.refresh(id)
        }
    }

    private func setFocusedWindow(_ id: Int?) {
        guard id != focusedWindowID else { return }
        let previous = focusedWindowID
        focusedWindowID = id
        if let previous {
            update(previous) { $0.isFocused = false }
        }
        if let id {
            update(id) { $0.isFocused = true }
        }
    }

    /// Reads every window again shortly after the Space or the screens change, and looks for any
    /// windows the change revealed (e.g. on a Space visited for the first time)
    private func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            self.refreshTask = nil
            self.refreshAll()
        }
    }

    private func refreshAll() {
        let snapshot = WindowServerSnapshot.current()
        var ids: [pid_t: [Int]] = [:]
        for (id, tracked) in windows {
            ids[tracked.state.pid, default: []].append(id)
        }
        for (pid, worker) in workers where apps[pid] != nil {
            lookedFor[pid] = nil
            worker.rearm()
            worker.read(ids[pid] ?? [])
            let probing = probeTargets(of: pid, in: snapshot)
            lookedFor[pid, default: []].formUnion(probing)
            worker.scan(announce: true, probing: probing)
        }
    }

    // MARK: - Sweeping and polling

    private func scheduleSweep() {
        sweepTask?.cancel()
        sweepTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.sweepInterval)
                guard !Task.isCancelled, let self else { return }
                self.sweep()
            }
        }
    }

    /// Forgets the applications that have quit and the windows that have gone without a
    /// notification saying so, since macOS doesn't promise to deliver every one, and reports each
    /// as the notification would have. Each worker asks its windows whether they still exist.
    /// (The WindowServer can't say instead: applications often keep a closed window, just out of
    /// sight.)
    func sweep() {
        for (pid, tracked) in apps where tracked.app.isTerminated {
            AKDebug("WindowStore: \(tracked.app.localizedName ?? "PID \(pid)") quit without saying so")
            applicationTerminated(pid)
        }
        for worker in workers.values {
            worker.sweep()
        }
    }

    /// Sweeps, and waits up to `timeout` for every worker to finish, reporting what they found
    /// straight away. For tests.
    func sweepAndWait(timeout: TimeInterval = 2) {
        sweep()
        let tokens = Set(workers.values.map(barrier))
        wait(for: tokens, until: Date().addingTimeInterval(timeout))
        flush()
    }

    /// Checks every so often whether the background applications left alone have opened a window
    private func schedulePoll() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.dormantPollInterval)
                guard !Task.isCancelled, let self else { return }
                self.dormant = self.dormant.filter { !$0.value.isTerminated }
                let pids = Set(self.dormant.keys)
                guard !pids.isEmpty else { continue }
                let owners = await Self.processesWithWindowsOnScreen(among: pids)
                guard !owners.isEmpty else { continue }
                let snapshot = WindowServerSnapshot.current()
                for pid in owners {
                    if let app = self.dormant[pid] {
                        self.beginWatching(app, announce: true, snapshot: snapshot)
                    }
                }
            }
        }
    }

    @concurrent
    private nonisolated static func processesWithWindowsOnScreen(among pids: Set<pid_t>) async -> Set<pid_t> {
        WindowServerSnapshot.processesWithWindowsOnScreen(among: pids)
    }

    // MARK: - For tests

    /// Handles a notification as if the Accessibility API had delivered it, and reports what it
    /// changes straight away, so tests can choose the order notifications arrive in
    func receive(_ notification: String, element: UIElement, pid: pid_t) {
        workers[pid]?.receiveAndWait(notification, element: element)
        drain(deliver: true)
    }

    /// Stops listening for a window's notifications while still tracking it, as if they were
    /// being lost. For tests of `sweep()`.
    func stopListening(toWindowWithID id: Int) {
        guard let tracked = windows[id] else { return }
        workers[tracked.state.pid]?.stopListening(toWindowWithID: id)
    }

    /// Makes a tracked window's element `standIn` instead, no longer listening to the real one, as
    /// if its application had since replaced the real element with a new one. For tests of
    /// `replaceElement(ofWindowWithID:with:)`, with the real element playing the new one.
    func substituteElement(ofWindowWithID id: Int, with standIn: UIElement) {
        guard var tracked = windows[id] else { return }
        workers[tracked.state.pid]?.substituteElement(ofWindowWithID: id, with: standIn)
        tracked.element = standIn
        windows[id] = tracked
    }

    /// The element tracked for a window, for tests
    func element(ofWindowWithID id: Int) -> UIElement? {
        windows[id]?.element
    }

    // MARK: - Reading state

    /// The IDs of the Spaces currently shown, or nil if Spaces are unavailable
    static func currentSpaceIDs() -> Set<Int>? {
        guard HSSkyLight.shared != nil else { return nil }
        return Set(HSSpaces.shared.currentSpaces().values.map { Int($0) })
    }

    /// The windows on screen, by ID, numbered front to back
    private static func onScreenZOrder() -> [Int: Int] {
        var zOrder: [Int: Int] = [:]
        for (index, window) in WindowNeighbours.onScreenWindowIDs().enumerated() where zOrder[Int(window.id)] == nil {
            zOrder[Int(window.id)] = index
        }
        return zOrder
    }

    static func focusedWindowElement(of app: NSRunningApplication) -> UIElement? {
        guard let axApp = Application(resolving: app) else { return nil }
        return try? axApp.attribute(.focusedWindow)
    }

    static func focusedWindowID(of app: NSRunningApplication) -> Int? {
        guard let element = focusedWindowElement(of: app) else { return nil }
        let id = Int(element.windowID)
        return id > 0 ? id : nil
    }

    /// The focused window of the frontmost application
    static func focusedWindow() -> HSWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication, let element = focusedWindowElement(of: app) else { return nil }
        return AXObjectCache.shared.window(element: element, app: app)
    }

    /// Reads everything about a window, now, on the main thread. Nil if it can't be read at all,
    /// e.g. because it's gone.
    static func readState(of element: UIElement, app: NSRunningApplication, id: Int, currentSpaces: Set<Int>?,
                          focusedWindowID: Int?, activePID: pid_t?) -> WindowState? {
        guard let read = withAXTimeoutLimit(0.25, { WindowRead.read(element) }) else { return nil }
        return makeState(read, app: app, id: id, currentSpaces: currentSpaces, focusedWindowID: focusedWindowID, activePID: activePID)
    }

    /// Whether a window is on any Space, and on one of those currently shown. If Spaces are
    /// unavailable (`currentSpaces` is nil), every window is taken to be on both.
    private static func placement(ofWindowWithID id: Int, currentSpaces: Set<Int>?) -> (isOnAnySpace: Bool, isOnCurrentSpace: Bool) {
        guard let currentSpaces else { return (true, true) }
        let spaces = spacesOfWindow(CGWindowID(id))
        return (!spaces.isEmpty, spaces.contains { currentSpaces.contains(Int($0)) })
    }

    /// A window's state, from what its worker read and what's known here
    /// - Parameter mayAwaitSpace: Whether the window is new, so if it's on no Space, it's expected
    ///   to be put on one soon
    static func makeState(_ read: WindowRead, app: NSRunningApplication, id: Int, currentSpaces: Set<Int>?,
                          focusedWindowID: Int?, activePID: pid_t?, mayAwaitSpace: Bool = false) -> WindowState {
        let screen = HSWindow.screen(containing: read.frame)
        let placement = placement(ofWindowWithID: id, currentSpaces: currentSpaces)
        return WindowState(
            id: id,
            pid: app.resolvedPID,
            appName: app.localizedName ?? "",
            bundleID: app.bundleIdentifier,
            title: read.title,
            subrole: read.likelySubrole(isAppHidden: app.isHidden),
            frame: read.frame,
            screenUUID: screen.map { HSScreen(screen: $0).uuid },
            screenName: screen?.localizedName,
            isMinimized: read.isMinimized,
            isAppHidden: app.isHidden,
            isFullscreen: read.isFullscreen,
            hasTitlebar: read.hasTitlebar,
            isOnCurrentSpace: placement.isOnCurrentSpace,
            isFocused: id == focusedWindowID,
            isAppActive: app.resolvedPID == activePID,
            isAwaitingSpace: mayAwaitSpace && !placement.isOnAnySpace
        )
    }
}
