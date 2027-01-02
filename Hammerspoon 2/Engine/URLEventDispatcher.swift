//
//  URLEventDispatcher.swift
//  Hammerspoon 2
//

import Foundation

/// Bridges URL opens received by the SwiftUI app layer into `hs.urlevent`.
///
/// The app delegate calls `dispatch(_:senderPID:)` from `application(_:open:)`. The
/// `hs.urlevent` module sets a handler via `setHandler(_:)` when it initialises
/// and clears it when it shuts down. URLs that arrive before the module loads are
/// logged at the debug level and discarded.
final class URLEventDispatcher {
    static let shared = URLEventDispatcher()
    private init() {}

    @MainActor private var handler: ((URL, pid_t) -> Void)?

    @MainActor
    func setHandler(_ handler: ((URL, pid_t) -> Void)?) {
        self.handler = handler
    }

    /// - Parameters:
    ///   - url: The URL that was opened
    ///   - senderPID: The PID of the process that sent the URL, or -1 if it isn't known
    @MainActor
    func dispatch(_ url: URL, senderPID: pid_t) {
        guard let handler else {
            AKDebug("URLEventDispatcher: URL received before hs.urlevent was loaded — discarding: \(url.absoluteString)")
            return
        }
        handler(url, senderPID)
    }
}
