//
//  WindowStoreInbox.swift
//  Hammerspoon 2
//

import Foundation
import CoreGraphics
import AXSwift

/// An accessibility element on its way from an `AXAppWorker` to the main thread.
///
/// `UIElement` holds nothing but an immutable `AXUIElement`, which the Accessibility API lets any
/// thread use, so handing one between threads is safe.
@_documentation(visibility: private)
nonisolated struct SendableElement: @unchecked Sendable, Hashable {
    let element: UIElement

    init(_ element: UIElement) {
        self.element = element
    }
}

/// What an `AXAppWorker` read about a window: everything a `WindowState` needs that has to be
/// asked of the window's application. The rest (its screen, its Spaces, focus) is worked out on
/// the main thread.
@_documentation(visibility: private)
nonisolated struct WindowRead: Sendable, Equatable {
    var title: String
    var subrole: String?
    /// Whether its minimize button is enabled; only read for a window that says it's a dialog,
    /// which is what macOS reports a minimized or hidden window as
    var minimizeButtonEnabled: Bool
    /// Top-left origin
    var frame: CGRect
    var isMinimized: Bool
    var isFullscreen: Bool
    var hasTitlebar: Bool

    /// Reads a window. Nil if it isn't a window, or can't be read at all, e.g. because it's gone
    /// or its application is too busy to answer.
    static func read(_ element: UIElement) -> WindowRead? {
        guard WindowRole.isWindow(element) else { return nil }
        let subrole: String? = try? element.attribute(.subrole)
        var minimizeButtonEnabled = false
        if subrole == UIElement.Role.Subrole.dialog.rawValue,
           let minimizeButton: UIElement = try? element.attribute(.minimizeButton) {
            minimizeButtonEnabled = (try? minimizeButton.attribute(.enabled) as Bool?) == true
        }
        let zoomButton: UIElement? = try? element.attribute(.zoomButton)
        return WindowRead(
            title: (try? element.attribute(.title)) ?? "",
            subrole: subrole,
            minimizeButtonEnabled: minimizeButtonEnabled,
            frame: (try? element.attribute(.frame)) ?? .zero,
            isMinimized: (try? element.attribute(.minimized)) ?? false,
            isFullscreen: (try? element.attribute(.fullScreen)) ?? false,
            hasTitlebar: zoomButton != nil
        )
    }

    /// The window's subrole, allowing for macOS reporting a minimized window, or a window of a
    /// hidden application, as an AXDialog: such a window that can be minimized is taken to be a
    /// standard window (see `HSWindow.likelySubrole(of:isMinimized:isAppHidden:)`)
    func likelySubrole(isAppHidden: Bool) -> String? {
        guard subrole == UIElement.Role.Subrole.dialog.rawValue, isMinimized || isAppHidden, minimizeButtonEnabled else {
            return subrole
        }
        return UIElement.Role.Subrole.standardWindow.rawValue
    }
}

/// A window an `AXAppWorker` has found
@_documentation(visibility: private)
nonisolated struct FoundWindow: Sendable {
    let element: SendableElement
    let id: Int
    let read: WindowRead
}

/// What an `AXAppWorker` tells the `WindowStore`. Each worker's events arrive in the order they
/// happened in.
@_documentation(visibility: private)
nonisolated enum WorkerEvent: Sendable {
    /// The worker is listening to the application's window notifications
    case watched(pid: pid_t)
    /// The application has turned Accessibility off for itself. `announce` if it wasn't among
    /// the applications already running when the store started.
    case refused(pid: pid_t, announce: Bool)
    /// The application couldn't be watched, after several tries
    case gaveUp(pid: pid_t)
    /// Windows found by looking for them, and which window is focused. `isBusy` if the
    /// application didn't answer, so nothing could be found.
    case scanned(pid: pid_t, found: [FoundWindow], focusedID: Int?, announce: Bool, isBusy: Bool)
    /// A window has been created
    case created(pid: pid_t, window: FoundWindow)
    /// The application's focused window has changed, to a window that may be new
    case focusChanged(pid: pid_t, id: Int?, window: FoundWindow?)
    /// A window has gone
    case destroyed(pid: pid_t, id: Int)
    /// A window has been moved, resized or retitled, so is worth reading again once it settles
    case changed(pid: pid_t, id: Int)
    /// A window has been minimized or unminimized, so is worth reading again now
    case minimizedChanged(pid: pid_t, id: Int)
    /// A window read again: nil if it couldn't be, `isGone` if that's because it no longer exists
    case read(pid: pid_t, id: Int, read: WindowRead?, isGone: Bool)
    /// Everything the worker was asked to do before this has been done
    case barrier(token: Int)
}

/// Carries `WorkerEvent`s from the workers' queues to the main thread.
///
/// Events are handled on the main thread as soon as it's free, through the main queue. Code on
/// the main thread that needs the latest picture right now (e.g. `hs.window.allWindows()`) takes
/// them straight from here instead, without waiting for the main queue, and can wait a little
/// for ones it has asked for.
@_documentation(visibility: private)
nonisolated final class WindowStoreInbox: @unchecked Sendable {
    // Everything below is only touched with `condition` locked
    private let condition = NSCondition()
    private var events: [WorkerEvent] = []
    private var isDrainScheduled = false
    private let drain: @Sendable () -> Void

    /// - Parameter drain: Called on the main queue after events arrive, to handle them
    init(drain: @escaping @Sendable () -> Void) {
        self.drain = drain
    }

    func post(_ event: WorkerEvent) {
        condition.lock()
        events.append(event)
        let shouldSchedule = !isDrainScheduled
        isDrainScheduled = true
        condition.broadcast()
        condition.unlock()
        if shouldSchedule {
            DispatchQueue.main.async(execute: drain)
        }
    }

    /// Takes every event waiting
    func takeAll() -> [WorkerEvent] {
        condition.lock()
        defer { condition.unlock() }
        let taken = events
        events = []
        isDrainScheduled = false
        return taken
    }

    /// Waits until an event is waiting, or `deadline` passes
    /// - Returns: Whether an event is waiting
    @discardableResult
    func wait(until deadline: Date) -> Bool {
        condition.lock()
        defer { condition.unlock() }
        while events.isEmpty {
            if !condition.wait(until: deadline) {
                break
            }
        }
        return !events.isEmpty
    }
}
