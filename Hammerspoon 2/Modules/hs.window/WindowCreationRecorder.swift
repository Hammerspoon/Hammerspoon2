//
//  WindowCreationRecorder.swift
//  Hammerspoon 2
//

import Foundation
import AppKit
import AXSwift

/// Records each window regular applications create, as it's created, so `WindowEnumerator` can
/// still find it after it has left the visible Space(s) (#594).
///
/// An application's `AXWindows` attribute only lists windows on the visible Space(s), and
/// `WindowEnumerator`'s remote-token probe can only find a window whose AX element the application
/// has already handed to some accessibility client. A window created just before the user switches
/// Space has usually been handed to nobody, so it would stay hidden until its Space was visited.
/// The application hands the new window's element over with `AXWindowCreated`, so this registers
/// for that on every regular application and passes the element to
/// `WindowEnumerator.recordCreatedWindow(_:pid:)`.
///
/// It starts the first time anything enumerates windows (see `WindowEnumerator.windowServerWindows()`),
/// as long as Hammerspoon has Accessibility permission, and then keeps going until Hammerspoon quits.
/// Agent and background-only applications aren't watched: they rarely have windows worth listing
/// on other Spaces, and many never answer Accessibility requests.
///
/// It's off while tests run: its registrations would outlast the ones tests make and expect to be
/// gone, in suites running at the same time. Tests that need it use `start(watchingOnly:)`.
@_documentation(visibility: private)
@MainActor
final class WindowCreationRecorder {
    static let shared = WindowCreationRecorder()

    private static let windowCreated = UIElement.AXNotification(rawValue: kAXWindowCreatedNotification as String)

    /// How many times registering with an application is tried before giving up on it. One that
    /// has only just launched often doesn't answer at first.
    private static let maxAttempts = 5

    /// Whether `startIfNeeded()` starts it: not while tests run
    static let isEnabled = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil

    private var axClient: AXObserverHub.Client?
    /// The only processes to watch, for tests; nil to watch every regular application
    private var onlyPIDs: Set<pid_t>?
    private var applicationsSubscription: RunningApplicationsMonitor.Subscription?
    /// Applications registered with
    private var watchedPIDs: Set<pid_t> = []
    /// Pending retries for applications that didn't answer yet
    private var retryTasks: [pid_t: Task<Void, Never>] = [:]

    private init() {}

    /// Whether it has started
    var isRunning: Bool { axClient != nil }

    /// Whether it's registered for new windows of process `pid`, for tests
    func isWatching(_ pid: pid_t) -> Bool {
        watchedPIDs.contains(pid)
    }

    /// Starts recording new windows, unless it already is or Hammerspoon can't use Accessibility yet
    func startIfNeeded() {
        guard Self.isEnabled else { return }
        start(onlyPIDs: nil)
    }

    /// Starts recording new windows of these processes only, for tests
    func start(watchingOnly pids: Set<pid_t>) {
        start(onlyPIDs: pids)
    }

    /// Stops recording new windows, for tests
    func stop() {
        retryTasks.values.forEach { $0.cancel() }
        retryTasks.removeAll()
        applicationsSubscription?.cancel()
        applicationsSubscription = nil
        axClient?.invalidate()
        axClient = nil
        watchedPIDs.removeAll()
        onlyPIDs = nil
    }

    private func start(onlyPIDs: Set<pid_t>?) {
        guard axClient == nil, AXIsProcessTrusted() else { return }
        AKDebug("WindowCreationRecorder: starting")
        self.onlyPIDs = onlyPIDs
        axClient = AXObserverHub.shared.makeClient { [weak self] element, notification, pid in
            guard notification == Self.windowCreated else { return }
            self?.windowCreated(element, pid: pid)
        }
        applicationsSubscription = RunningApplicationsMonitor.shared.subscribe { [weak self] event in
            guard let self else { return }
            switch event.kind {
            case .didLaunch, .didChangeActivationPolicy:
                watch(event.application, attempt: 0)
            case .didTerminate:
                forget(event.application.resolvedPID)
            case .willLaunch:
                break
            }
        }
        withAXTimeoutLimit(0.25) {
            for app in NSWorkspace.shared.runningApplications {
                watch(app, attempt: 0)
            }
        }
    }

    /// Whether an application's new windows are worth recording
    private func isCandidate(_ app: NSRunningApplication) -> Bool {
        let pid = app.resolvedPID
        return app.activationPolicy == .regular && !app.isTerminated && pid != AXSelfRequestGuard.ownProcessID
            && onlyPIDs.map { $0.contains(pid) } ?? true
    }

    private func watch(_ app: NSRunningApplication, attempt: Int) {
        let pid = app.resolvedPID
        guard let axClient, !watchedPIDs.contains(pid), isCandidate(app) else { return }
        retryTasks.removeValue(forKey: pid)?.cancel()

        do {
            try withAXTimeoutLimit(0.25) {
                try axClient.add(Self.windowCreated, element: UIElement(AXUIElementCreateApplication(pid)), pid: pid)
            }
            watchedPIDs.insert(pid)
        } catch {
            // An application that has turned Accessibility off won't change its mind
            guard (error as? AXError) != .apiDisabled, attempt + 1 < Self.maxAttempts, !app.isTerminated else {
                AKDebug("WindowCreationRecorder: not watching \(app.localizedName ?? "PID \(pid)"): \(error)")
                return
            }
            retryTasks[pid] = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(200 * (attempt + 1)))
                guard !Task.isCancelled, let self else { return }
                retryTasks.removeValue(forKey: pid)
                watch(app, attempt: attempt + 1)
            }
        }
    }

    private func forget(_ pid: pid_t) {
        retryTasks.removeValue(forKey: pid)?.cancel()
        watchedPIDs.remove(pid)
        axClient?.removeAll(pid: pid)
    }

    /// Handles `AXWindowCreated`. A window that has only just been created may not have a window
    /// ID yet, so this tries again a few times, backing off, as `WindowTracker` does. Internal
    /// rather than private so tests can simulate it, since real AX callbacks don't reach the test
    /// runner.
    func windowCreated(_ element: UIElement, pid: pid_t, attempt: Int = 0) {
        let recorded = withAXTimeoutLimit(0.25) {
            guard WindowRole.isWindow(element) else { return true }
            return WindowEnumerator.recordCreatedWindow(element, pid: pid)
        }
        guard !recorded, attempt + 1 < Self.maxAttempts else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200 * (attempt + 1)))
            guard let self, isRunning, watchedPIDs.contains(pid) else { return }
            windowCreated(element, pid: pid, attempt: attempt + 1)
        }
    }
}
