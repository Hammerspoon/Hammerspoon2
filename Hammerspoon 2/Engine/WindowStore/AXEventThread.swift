//
//  AXEventThread.swift
//  Hammerspoon 2
//

import Foundation
import Synchronization

/// A thread of its own, running a run loop, for the `AXObserver`s of `AXAppWorker`s.
///
/// An `AXObserver` delivers its notifications on whichever run loop its source is added to. On
/// this one, they never wait for the main thread, so a busy main thread (e.g. running a long piece
/// of JavaScript) doesn't hold up the window store's picture of the windows. Each notification is
/// handed straight on to its worker's queue, so this thread never waits on an application either.
@_documentation(visibility: private)
nonisolated enum AXEventThread {
    /// A run loop, which CFRunLoop lets any thread add sources to, remove them from, and wake
    private struct RunLoopReference: @unchecked Sendable {
        let runLoop: CFRunLoop
    }

    /// The thread's run loop. Sources can be added to and removed from it from any thread.
    static var runLoop: CFRunLoop { reference.runLoop }

    private static let reference: RunLoopReference = {
        let started = DispatchSemaphore(value: 0)
        let found = Mutex<RunLoopReference?>(nil)
        let thread = Thread {
            found.withLock { $0 = RunLoopReference(runLoop: CFRunLoopGetCurrent()) }
            // Keeps the run loop running while it has no other sources
            RunLoop.current.add(NSMachPort(), forMode: .default)
            started.signal()
            while true {
                RunLoop.current.run(mode: .default, before: .distantFuture)
            }
        }
        thread.name = "Hammerspoon window store accessibility events"
        thread.qualityOfService = .userInitiated
        thread.start()
        started.wait()
        // swiftlint:disable:next force_unwrapping
        return found.withLock { $0! }
    }()

    /// Runs `block` on the thread, after whatever it's doing now. A source removed from its run
    /// loop in a block can't call back after the block, since callbacks also run on the thread.
    static func perform(_ block: @escaping @Sendable () -> Void) {
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue, block)
        CFRunLoopWakeUp(runLoop)
    }
}
