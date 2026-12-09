//
//  HSTaskReaper.swift
//  Hammerspoon 2
//

import Foundation
import Synchronization

/// Ensures processes that have been asked to terminate actually die.
///
/// When an `HSTask` is destroyed (module shutdown, config reload, or garbage collection), its
/// process is sent SIGTERM and handed to the reaper. If the process is still running once its
/// grace period expires, the reaper sends SIGKILL. A task that times out in
/// `hs.task.runAsync()` is reaped the same way, but as a whole process group, so the processes
/// it started are killed with it.
///
/// The reaper is process-wide rather than owned by `HSTaskModule`, because pending kills must
/// outlive both the `HSTask` (which may be deallocating) and the module (which is torn down and
/// recreated on every config reload).
///
/// In normal operation each pending process is watched by a detached task. Those tasks can't be
/// relied on while the app is terminating, so `drain(timeout:)` performs the same work
/// synchronously and is called from `applicationWillTerminate(_:)`.
@_documentation(visibility: private)
nonisolated final class HSTaskReaper: Sendable {
    static let shared = HSTaskReaper()

    /// How long a process is given to exit after SIGTERM before it is sent SIGKILL.
    static let defaultGracePeriod: Duration = .seconds(5)

    private static let pollInterval: Duration = .milliseconds(50)

    private struct Entry {
        let process: Process
        /// Whether to signal the process's whole process group, rather than only the process
        let processGroup: Bool
        var deadline: ContinuousClock.Instant
    }

    /// The result of checking a pending process with `settle(_:at:forceKillAfter:)`.
    private enum Outcome {
        /// Still running and within its grace period, so it remains pending.
        case pending
        /// Exited, or was already resolved elsewhere. No longer pending.
        case exited
        /// Sent SIGKILL. No longer pending. Carries the process's description for logging.
        case killed(String)
        /// Sending SIGKILL failed. No longer pending, since retrying won't help.
        case killFailed(String, error: String)
    }

    private let pending = Mutex<[ObjectIdentifier: Entry]>([:])

    /// The number of processes currently awaiting exit or SIGKILL.
    var pendingCount: Int {
        pending.withLock { $0.count }
    }

    /// Take responsibility for making sure a process exits.
    ///
    /// The caller should already have sent the process SIGTERM (or whatever signal it expects to
    /// end it). If the process is still running after `gracePeriod`, it is sent SIGKILL.
    ///
    /// Reaping a process that is already pending keeps the earlier of the two deadlines, and reaps
    /// its process group if either call asked for that.
    ///
    /// With `processGroup`, the process must lead its own process group, as a child started by
    /// `Process` does. The group is pending until every process in it has exited, even if the
    /// process itself already has, and is sent SIGKILL as a whole.
    /// - Parameters:
    ///   - process: The process to reap
    ///   - processGroup: Whether to reap the process's whole process group
    ///   - gracePeriod: How long to wait for the process to exit before sending SIGKILL
    func reap(_ process: Process, processGroup: Bool = false, gracePeriod: Duration = defaultGracePeriod) {
        guard Self.isAlive(process, processGroup: processGroup) else { return }

        let key = ObjectIdentifier(process)
        let deadline = ContinuousClock.now + gracePeriod

        let isNew = pending.withLock { pending in
            if let existing = pending[key] {
                pending[key] = Entry(process: process,
                                     processGroup: existing.processGroup || processGroup,
                                     deadline: min(existing.deadline, deadline))
                return false
            }
            pending[key] = Entry(process: process, processGroup: processGroup, deadline: deadline)
            return true
        }

        guard isNew else { return }

        Task.detached(name: "hs.task reaper (\(process.processIdentifier))") { [self] in
            while true {
                try? await Task.sleep(for: Self.pollInterval)
                switch settle(key, at: .now) {
                case .pending:
                    continue
                case .exited:
                    return
                case .killed(let process):
                    await AKWarning(Self.killedMessage(process))
                    return
                case .killFailed(let process, let error):
                    await AKError(Self.killFailedMessage(process, error))
                    return
                }
            }
        }
    }

    /// Block the calling thread until every pending process has exited or been sent SIGKILL.
    ///
    /// This is only intended for use while the app is terminating, when the detached watcher tasks
    /// started by `reap(_:gracePeriod:)` may never get to run. Each process is still given until its
    /// own deadline, but anything left running when `timeout` expires is sent SIGKILL regardless.
    /// - Parameter timeout: The maximum time to block for
    /// - Returns: The number of processes that were successfully sent SIGKILL
    @MainActor
    @discardableResult
    func drain(timeout: Duration = defaultGracePeriod) -> Int {
        let drainDeadline = ContinuousClock.now + timeout
        var killed = 0

        while true {
            let now = ContinuousClock.now
            let keys = pending.withLock { Array($0.keys) }
            if keys.isEmpty { break }

            for key in keys {
                switch settle(key, at: now, forceKillAfter: drainDeadline) {
                case .pending, .exited:
                    break
                case .killed(let process):
                    killed += 1
                    AKWarning(Self.killedMessage(process))
                case .killFailed(let process, let error):
                    AKError(Self.killFailedMessage(process, error))
                }
            }

            Thread.sleep(forTimeInterval: Self.pollInterval.timeInterval)
        }

        return killed
    }

    /// Check a pending process, and SIGKILL it if it has passed its deadline.
    private func settle(_ key: ObjectIdentifier,
                        at now: ContinuousClock.Instant,
                        forceKillAfter forcedDeadline: ContinuousClock.Instant? = nil) -> Outcome {
        pending.withLock { pending in
            guard let entry = pending[key] else { return .exited }

            // Foundation reaps the child itself, after which its PID may be reused. Checking
            // isRunning immediately before kill() keeps us from signalling a PID we no longer own,
            // except in the few microseconds between the check and kill(). Closing that gap
            // entirely would need an identity-preserving signal API (like Linux's pidfd), which
            // macOS doesn't offer publicly, or replacing Process so we reap the child ourselves.
            // PIDs are allocated sequentially, so reuse within that window would require the
            // PID space to wrap all the way around, which isn't a practical concern.
            //
            // A process group's ID can't be reused while any process is still in the group, so
            // checking that it still has members does the same for a group.
            guard Self.isAlive(entry.process, processGroup: entry.processGroup) else {
                pending[key] = nil
                return .exited
            }

            let deadline = forcedDeadline.map { min($0, entry.deadline) } ?? entry.deadline
            guard now >= deadline else { return .pending }

            pending[key] = nil
            let pid = entry.process.processIdentifier
            let process = Self.describe(entry.process, processGroup: entry.processGroup)
            if kill(entry.processGroup ? -pid : pid, SIGKILL) == 0 {
                return .killed(process)
            }
            return .killFailed(process, error: unsafe String(cString: strerror(errno)))
        }
    }

    /// Whether the process is running or, for a process group, whether any process is still in it
    private static func isAlive(_ process: Process, processGroup: Bool) -> Bool {
        guard processGroup else { return process.isRunning }
        // Signal 0 only checks the group exists. EPERM means it does, but holds a process we
        // can't signal.
        return kill(-process.processIdentifier, 0) == 0 || errno == EPERM
    }

    /// e.g. "Process 123 (/bin/sleep)", since a PID alone means little once the process is gone
    private static func describe(_ process: Process, processGroup: Bool = false) -> String {
        let pid = process.processIdentifier
        let noun = processGroup ? "Process group" : "Process"
        guard let path = process.executableURL?.path else { return "\(noun) \(pid)" }
        return "\(noun) \(pid) (\(path))"
    }

    private static func killedMessage(_ process: String) -> String {
        "hs.task: \(process) did not exit after SIGTERM, sent SIGKILL"
    }

    private static func killFailedMessage(_ process: String, _ error: String) -> String {
        "hs.task: \(process) did not exit after SIGTERM, and SIGKILL failed: \(error)"
    }
}

private extension Duration {
    nonisolated var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}
