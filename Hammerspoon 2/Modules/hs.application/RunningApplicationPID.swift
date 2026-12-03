//
//  RunningApplicationPID.swift
//  Hammerspoon 2
//

import AppKit
import AXSwift
import Darwin
import Synchronization

extension NSRunningApplication {
    /// The application's process ID, even when LaunchServices has lost it.
    ///
    /// An application whose bundle executable is a launcher that `exec`s another executable (GNU
    /// Emacs from emacsformacosx.com does this) keeps its PID, but on macOS 27 LaunchServices no
    /// longer records it: `processIdentifier` is -1, although `NSRunningApplication(processIdentifier:)`
    /// still finds the application by its real PID. In that case the PID is found by looking for
    /// the process running the application's executable that LaunchServices says is this application.
    ///
    /// Use this instead of `processIdentifier` wherever an application's PID is needed.
    nonisolated var resolvedPID: pid_t {
        let pid = processIdentifier
        guard pid == -1 else { return pid }
        return LostPIDResolver.pid(of: self)
    }
}

extension Application {
    /// The accessibility element of a running application, using its resolved PID (see
    /// `NSRunningApplication.resolvedPID`). Nil if it isn't running.
    nonisolated convenience init?(resolving app: NSRunningApplication) {
        let pid = app.resolvedPID
        guard !app.isTerminated, pid > 0 else { return nil }
        self.init(AXUIElementCreateApplication(pid))
    }
}

/// Finds the PIDs that LaunchServices has lost (see `NSRunningApplication.resolvedPID`)
nonisolated enum LostPIDResolver {
    /// PIDs already found, by executable path and launch date, so each application is only
    /// searched for once
    private nonisolated static let cache = Mutex<[Key: pid_t]>([:])

    private nonisolated struct Key: Hashable {
        let executablePath: String
        let launchDate: Date?
    }

    nonisolated static func pid(of app: NSRunningApplication) -> pid_t {
        // proc_pidpath reports the real path, with symlinks resolved
        guard let executablePath = app.executableURL?.resolvingSymlinksInPath().path else { return -1 }
        let key = Key(executablePath: executablePath, launchDate: app.launchDate)

        if let cached = cache.withLock({ $0[key] }) {
            // A terminated application's PID is still wanted, to clean up after it
            if app.isTerminated || isProcess(cached, of: app, executablePath: executablePath) {
                return cached
            }
            cache.withLock { _ = $0.removeValue(forKey: key) }
        }
        guard !app.isTerminated else { return -1 }

        guard let pid = allPIDs().first(where: { isProcess($0, of: app, executablePath: executablePath) }) else {
            return -1
        }
        cache.withLock { cache in
            // Forget launches whose process has gone. Their PID is only wanted to clean up after
            // them when they quit, which has happened by the time another launch needs looking up.
            cache = cache.filter { isRunning($0.value) }
            cache[key] = pid
        }
        return pid
    }

    /// Whether a process is the application: it runs the application's executable, and
    /// LaunchServices says the application owns it (which tells apart several copies of it)
    private nonisolated static func isProcess(_ pid: pid_t, of app: NSRunningApplication, executablePath: String) -> Bool {
        guard path(ofProcess: pid) == executablePath,
              let owner = NSRunningApplication(processIdentifier: pid) else {
            return false
        }
        return owner === app || owner.isEqual(app) || (owner.bundleURL == app.bundleURL && owner.launchDate == app.launchDate)
    }

    /// Whether a process exists (EPERM means it does, but belongs to someone else)
    private nonisolated static func isRunning(_ pid: pid_t) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }

    private nonisolated static func allPIDs() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        // Room for processes started in the meantime
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let filled = pids.withUnsafeMutableBytes { buffer in
            unsafe proc_listallpids(buffer.baseAddress, Int32(buffer.count))
        }
        guard filled > 0 else { return [] }
        return Array(pids.prefix(Int(filled)).filter { $0 > 0 })
    }

    private nonisolated static func path(ofProcess pid: pid_t) -> String? {
        // PROC_PIDPATHINFO_MAXSIZE
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = buffer.withUnsafeMutableBytes { bytes in
            unsafe proc_pidpath(pid, bytes.baseAddress, UInt32(bytes.count))
        }
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
