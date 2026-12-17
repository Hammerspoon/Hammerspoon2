//
//  HALListener.swift
//  Hammerspoon 2
//

import Foundation
import CoreAudio
import CoreMediaIO

/// Property listeners for Core Audio and CoreMediaIO objects that run their handler on the main
/// actor without ever making the HAL wait for the main thread.
///
/// The HAL delivers a listener block onto the queue it was registered with using `dispatch_sync`,
/// and while a device is being torn down it waits for that delivery to finish. A listener
/// registered on `.main` therefore deadlocks if the main thread is itself waiting on the HAL at
/// that moment, for example AVFoundation removing its own listener from a departing device (#582).
///
/// So register listeners with `audio(_:_:handler:)` or `cmio(_:_:handler:)`, never with the HAL's
/// own functions: these only hand the handler to the main queue asynchronously, so the HAL is never
/// kept waiting. They also return a listener that `remove()` really removes, which Swift can't do
/// with the HAL's functions (#641, see `HALPropertyListener`).
///
/// A handler can run after its listener was removed, if the event was already on its way, even
/// after a new watcher has replaced it. So it should check that the watcher it was registered for
/// is still the current one (e.g. by comparing the `JSCallback` it captured), not merely that some
/// watcher is active.
nonisolated enum HALListener {
    /// The queue every Hammerspoon HAL property listener is registered on
    private static let queue = DispatchQueue(label: "net.tenshu.Hammerspoon-2.HALListener")

    /// Runs `handler` on the main actor each time a property of a Core Audio object changes, until
    /// the returned listener is removed. Returns nil if Core Audio refused to register it.
    static func audio(_ objectID: AudioObjectID, _ address: AudioObjectPropertyAddress,
                      handler: @escaping @MainActor @Sendable () -> Void) -> HALPropertyListener? {
        HALPropertyListener(forAudioObject: objectID, address: address, queue: queue) { runOnMain(handler) }
    }

    /// Runs `handler` on the main actor each time a property of a CoreMediaIO object changes, until
    /// the returned listener is removed. Returns nil if CoreMediaIO refused to register it.
    static func cmio(_ objectID: CMIOObjectID, _ address: CMIOObjectPropertyAddress,
                     handler: @escaping @MainActor @Sendable () -> Void) -> HALPropertyListener? {
        HALPropertyListener(forCMIOObject: objectID, address: address, queue: queue) { runOnMain(handler) }
    }

    private static func runOnMain(_ handler: @escaping @MainActor @Sendable () -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated { handler() } }
    }
}
