//
//  HALListener.swift
//  Hammerspoon 2
//

import Foundation
import CoreAudio
import CoreMediaIO

/// Property listener blocks for Core Audio and CoreMediaIO objects that run their handler on the
/// main actor without ever making the HAL wait for the main thread.
///
/// The HAL delivers a listener block onto the queue it was registered with using `dispatch_sync`,
/// and while a device is being torn down it waits for that delivery to finish. A listener
/// registered on `.main` therefore deadlocks if the main thread is itself waiting on the HAL at
/// that moment, for example AVFoundation removing its own listener from a departing device (#582).
///
/// So register listeners on `queue`, with a block from `audio(_:)` or `cmio(_:)`: the block only
/// hands the handler to the main queue asynchronously, so the HAL is never kept waiting. Remove a
/// listener with the same `queue`. A handler can run after its listener was removed, if the
/// event was already on its way, even after a new watcher has replaced it. So it should check
/// that the watcher it was registered for is still the current one (e.g. by comparing the
/// `JSCallback` it captured), not merely that some watcher is active.
nonisolated enum HALListener {
    /// The queue every Hammerspoon HAL property listener is registered on
    static let queue = DispatchQueue(label: "net.tenshu.Hammerspoon-2.HALListener")

    /// A Core Audio property listener block that runs `handler` on the main actor
    static func audio(_ handler: @escaping @MainActor @Sendable () -> Void) -> AudioObjectPropertyListenerBlock {
        { _, _ in DispatchQueue.main.async { MainActor.assumeIsolated { handler() } } }
    }

    /// A CoreMediaIO property listener block that runs `handler` on the main actor
    static func cmio(_ handler: @escaping @MainActor @Sendable () -> Void) -> CMIOObjectPropertyListenerBlock {
        { _, _ in DispatchQueue.main.async { MainActor.assumeIsolated { handler() } } }
    }
}
