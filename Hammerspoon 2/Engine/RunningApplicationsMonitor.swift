//
//  RunningApplicationsMonitor.swift
//  Hammerspoon 2
//

import AppKit

/// The process-wide source of application launches, terminations and activation policy changes,
/// for every application, whatever its activation policy.
///
/// NSWorkspace only posts `didLaunchApplicationNotification` and
/// `didTerminateApplicationNotification` for an application whose activation policy is regular at
/// the time: one that runs as an agent (`LSUIElement`, no Dock icon) or background-only process
/// never produces either, and one that only becomes regular after launching doesn't get a late
/// `didLaunch` (#567). The list of running applications, and each application's
/// `activationPolicy` and `isFinishedLaunching`, are KVO-compliant for every application, so this
/// watches those instead. AppKit changes all of them on the main thread.
///
/// Clients filter the events themselves: modules that keep state per process (Accessibility
/// observers, window tracking) want every termination, while `hs.application` only reports
/// applications that aren't background-only.
///
/// The applications already running when the first client subscribes are recorded silently. The
/// monitor stops watching once its last client is gone.
@_documentation(visibility: private)
@MainActor
final class RunningApplicationsMonitor {
    static let shared = RunningApplicationsMonitor()

    /// Something that happened to one application
    struct Event {
        // swiftlint:disable:next nesting
        enum Kind: Equatable {
            /// It has appeared, but hasn't finished launching
            case willLaunch
            /// It has finished launching (or appeared already finished)
            case didLaunch
            /// Its activation policy changed, from `previous` to `Event.activationPolicy`
            case didChangeActivationPolicy(previous: NSApplication.ActivationPolicy)
            /// It has quit
            case didTerminate
        }

        let kind: Kind
        let application: NSRunningApplication
        /// The application's activation policy: for `didTerminate`, the last one it had
        let activationPolicy: NSApplication.ActivationPolicy
    }

    typealias Handler = @MainActor (Event) -> Void

    /// One client's interest in events. It receives them until it's cancelled or released.
    final class Subscription {
        fileprivate let handler: Handler
        fileprivate weak var monitor: RunningApplicationsMonitor?

        fileprivate init(monitor: RunningApplicationsMonitor, handler: @escaping Handler) {
            self.monitor = monitor
            self.handler = handler
        }

        isolated deinit {
            monitor?.remove(ObjectIdentifier(self))
        }

        /// Stops delivering events to this subscription
        func cancel() {
            monitor?.remove(ObjectIdentifier(self))
            monitor = nil
        }
    }

    private struct WeakSubscription {
        weak var subscription: Subscription?
    }

    /// One running application, as last seen
    private final class TrackedApplication {
        let application: NSRunningApplication
        var activationPolicy: NSApplication.ActivationPolicy
        var policyObservation: NSKeyValueObservation?
        /// Only while it hasn't finished launching
        var launchObservation: NSKeyValueObservation?

        init(_ application: NSRunningApplication) {
            self.application = application
            activationPolicy = application.activationPolicy
        }

        func invalidate() {
            policyObservation?.invalidate()
            policyObservation = nil
            launchObservation?.invalidate()
            launchObservation = nil
        }
    }

    private var subscriptions: [ObjectIdentifier: WeakSubscription] = [:]
    private var listObservation: NSKeyValueObservation?
    /// Keyed by the application object: NSWorkspace hands out the same instance for a process for
    /// as long as it runs, and one found another way is still equal to it. (Not by PID, which
    /// LaunchServices sometimes loses; see `NSRunningApplication.resolvedPID`.)
    private var tracked: [NSRunningApplication: TrackedApplication] = [:]
    /// Events waiting to be handed to the clients, in order
    private var pendingEvents: [Event] = []
    private var isDelivering = false

    /// Whether the monitor is watching, i.e. has at least one client, for tests
    var isWatching: Bool { listObservation != nil }

    /// The number of applications being tracked, for tests
    var trackedCount: Int { tracked.count }

    /// Starts delivering events to `handler`, until the returned subscription is cancelled or
    /// released
    func subscribe(_ handler: @escaping Handler) -> Subscription {
        let subscription = Subscription(monitor: self, handler: handler)
        subscriptions[ObjectIdentifier(subscription)] = WeakSubscription(subscription: subscription)
        if listObservation == nil {
            start()
        }
        return subscription
    }

    private func remove(_ id: ObjectIdentifier) {
        subscriptions.removeValue(forKey: id)
        subscriptions = subscriptions.filter { $0.value.subscription != nil }
        if subscriptions.isEmpty {
            stop()
        }
    }

    // MARK: - Watching

    private func start() {
        listObservation = NSWorkspace.shared.observe(\.runningApplications, options: []) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.reconcile()
            }
        }
        for application in NSWorkspace.shared.runningApplications {
            track(application, announce: false)
        }
        AKDebug("RunningApplicationsMonitor: watching \(tracked.count) applications")
    }

    private func stop() {
        listObservation?.invalidate()
        listObservation = nil
        for entry in tracked.values {
            entry.invalidate()
        }
        tracked = [:]
        pendingEvents = []
        AKDebug("RunningApplicationsMonitor: stopped")
    }

    /// Brings the tracked applications in line with NSWorkspace's list, reporting the differences.
    ///
    /// Every change is recorded before any client hears of one: a client may run a nested run
    /// loop (e.g. a modal prompt), in which the list can change and this runs again, and that
    /// pass must compare the list with what's tracked now, not with a snapshot taken before.
    private func reconcile() {
        let current = NSWorkspace.shared.runningApplications
        let currentSet = Set(current)
        for application in current where tracked[application] == nil {
            track(application, announce: true)
        }
        for (application, entry) in tracked where !currentSet.contains(application) {
            entry.invalidate()
            tracked.removeValue(forKey: application)
            pendingEvents.append(Event(kind: .didTerminate, application: application, activationPolicy: entry.activationPolicy))
        }
        deliverPendingEvents()
    }

    private func track(_ application: NSRunningApplication, announce: Bool) {
        let entry = TrackedApplication(application)
        tracked[application] = entry

        entry.policyObservation = application.observe(\.activationPolicy, options: []) { [weak self] application, _ in
            MainActor.assumeIsolated {
                self?.activationPolicyChanged(application)
            }
        }

        if application.isFinishedLaunching {
            if announce {
                pendingEvents.append(Event(kind: .didLaunch, application: application, activationPolicy: entry.activationPolicy))
            }
            return
        }
        entry.launchObservation = application.observe(\.isFinishedLaunching, options: []) { [weak self] application, _ in
            MainActor.assumeIsolated {
                self?.finishedLaunchingChanged(application)
            }
        }
        if announce {
            pendingEvents.append(Event(kind: .willLaunch, application: application, activationPolicy: entry.activationPolicy))
        }
    }

    private func activationPolicyChanged(_ application: NSRunningApplication) {
        guard let entry = tracked[application] else { return }
        let previous = entry.activationPolicy
        let policy = application.activationPolicy
        guard policy != previous else { return }
        entry.activationPolicy = policy
        deliver(Event(kind: .didChangeActivationPolicy(previous: previous), application: application, activationPolicy: policy))
    }

    private func finishedLaunchingChanged(_ application: NSRunningApplication) {
        guard let entry = tracked[application], entry.launchObservation != nil, application.isFinishedLaunching else { return }
        entry.launchObservation?.invalidate()
        entry.launchObservation = nil
        deliver(Event(kind: .didLaunch, application: application, activationPolicy: entry.activationPolicy))
    }

    /// Hands an event to every client, after any still waiting. Internal rather than private so
    /// tests can deliver events for policy changes and launches they can't cause.
    func deliver(_ event: Event) {
        pendingEvents.append(event)
        deliverPendingEvents()
    }

    /// Hands the waiting events to every client, in order. Called again while it's running (from
    /// a client's handler, directly or through a nested run loop), it leaves the new events to
    /// the running call, so no client hears of a change before an earlier one.
    private func deliverPendingEvents() {
        guard !isDelivering else { return }
        isDelivering = true
        defer { isDelivering = false }
        while !pendingEvents.isEmpty {
            let event = pendingEvents.removeFirst()
            // Collected up front, since a handler may subscribe or cancel
            let targets = subscriptions.values.compactMap(\.subscription)
            for subscription in targets where subscriptions[ObjectIdentifier(subscription)] != nil {
                subscription.handler(event)
            }
        }
    }
}
