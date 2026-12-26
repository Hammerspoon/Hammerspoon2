//
//  HSEventTap.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore
import CoreGraphics

// MARK: - Protocol

/// An event tap watcher that intercepts input events from the system.
///
/// Obtain instances via `hs.eventtap.addWatcher()` — do not instantiate directly.
///
/// ## Monitoring keyboard events
///
/// ```js
/// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], (event) => {
///     console.log("Key pressed: " + event.keyCode)
/// })
/// ```
@objc protocol HSEventTapAPI: HSTypeAPI, JSExport {
    /// A unique identifier for this tap
    /// - Example:
    /// ```js
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], (event) => {})
    /// console.log(tap.identifier)
    /// ```
    @objc var identifier: String { get }

    /// Start receiving events. Requires Accessibility permission.
    /// - Note: A started tap, and its callback, stay alive until it's stopped, even if you don't keep a reference to it
    /// - Returns: This tap, for chaining
    /// - Example:
    /// ```js
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], (event) => {
    ///     console.log("Key: " + event.keyCode)
    /// })
    /// tap.start()
    /// ```
    @objc @discardableResult func start() -> HSEventTap

    /// Stop receiving events
    /// - Returns: This tap, for chaining
    /// - Example:
    /// ```js
    /// tap.stop()
    /// ```
    @objc @discardableResult func stop() -> HSEventTap

    /// Replace the callback function
    /// - Parameter callback: {(event: HSEventTapEvent) => boolean | [boolean, HSEventTapEvent[]] | undefined} A function called for each matching event. Return false to consume (suppress) the event; return anything else to pass it through. To also post events, return `[decision, events]`: the events skip this tap, and enter the event stream ahead of the one being handled. Listen-only taps can post events too, but ignore `decision`, and their events arrive just after the handled one.
    /// - Returns: This tap, for chaining
    /// - Example:
    /// ```js
    /// tap.setCallback((event) => {
    ///     console.log("Key: " + event.keyCode)
    ///     return false  // consume the event
    /// })
    /// ```
    @objc func setCallback(_ callback: JSFunction) -> HSEventTap

    /// Whether this tap is currently active
    /// - Returns: True if the tap is running
    /// - Example:
    /// ```js
    /// console.log("Running: " + tap.isEnabled())
    /// ```
    @objc func isEnabled() -> Bool

    /// Whether this tap has been registered with macOS
    /// - Returns: True if the tap has been created
    /// - Example:
    /// ```js
    /// console.log("Created: " + tap.isCreated())
    /// ```
    @objc func isCreated() -> Bool

    /// Whether this tap was created as listen-only (events are observed but never modified or suppressed)
    /// - Example:
    /// ```js
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], (event) => {}, true)
    /// console.log(tap.listenOnly)  // true
    /// ```
    @objc var listenOnly: Bool { get }
}

// MARK: - Implementation

@_documentation(visibility: private)
@MainActor
@safe
@objc class HSEventTap: NSObject, HSEventTapAPI, HSTrackedObject {
    @objc var typeName = "HSEventTap"

    @objc func toString() -> String {
        return "<\(typeName): \(running ? "running" : "stopped")\(listenOnly ? ", listen-only" : "")>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }
    @objc let identifier = UUID().uuidString

    private let eventMask: CGEventMask
    @objc let listenOnly: Bool
    private var callback: JSCallback?
    private var hasWarnedAboutReturnValue = false

    // Swift-only callback for internal use (e.g. HSHotkeyModule). When set, takes
    // priority over the JS callback. Return the CGEvent to pass it through (possibly
    // modified), or nil to consume it. Must only be set/called on the MainActor.
    var swiftHandler: (@MainActor (CGEventType, CGEvent) -> CGEvent?)?

    // CFMachPort and its run loop source are C types; stored nonisolated(unsafe)
    // because they are only accessed on the MainActor (in start/stop/handleEvent)
    // and the static C callback guarantees main-thread delivery via CFRunLoopGetMain().
    nonisolated(unsafe) private var tapPort: CFMachPort?
    nonisolated(unsafe) private var runLoopSource: CFRunLoopSource?
    private weak var tracker: HSObjectTracker<HSEventTap>?

    // A running tap is active: it stays alive with its callback until it's stopped, even if the
    // user dropped their reference to it. The C callback's userInfo pointer is unretained, which
    // is safe because a tap is always stopped (in destroy(), from deinit) before it's freed.
    private var running = false {
        didSet { tracker?.setActive(self, running) }
    }

    /// - Parameter tracker: The module's tracker, or nil for an internal tap the module retains itself
    init(eventMask: CGEventMask, listenOnly: Bool = false, tracker: HSObjectTracker<HSEventTap>? = nil) {
        self.eventMask = eventMask
        self.listenOnly = listenOnly
        self.tracker = tracker
        super.init()
    }

    isolated deinit {
        destroy()
        AKGarbage("deinit of HSEventTap(\(identifier))")
    }

    func destroy() {
        _ = stop()
        callback?.detach(from: self)
        callback = nil
        swiftHandler = nil
    }

    // MARK: - HSEventTapAPI

    @objc @discardableResult func start() -> HSEventTap {
        guard !running else {
            AKWarning("hs.eventtap: tap \(identifier) is already running")
            return self
        }

        let port = unsafe CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: listenOnly ? .listenOnly : .defaultTap,
            eventsOfInterest: eventMask,
            callback: HSEventTap.tapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )

        guard let port else {
            AKError("hs.eventtap: Failed to create event tap for \(identifier) — Accessibility permission may be required")
            return self
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        unsafe tapPort = port
        unsafe runLoopSource = source
        running = true
        AKDebug("hs.eventtap: tap \(identifier) started")
        return self
    }

    @objc @discardableResult func stop() -> HSEventTap {
        guard running else { return self }

        if let port = unsafe tapPort {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        if let source = unsafe runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }

        unsafe tapPort = nil
        unsafe runLoopSource = nil
        running = false
        AKDebug("hs.eventtap: tap \(identifier) stopped")
        return self
    }

    @objc func setCallback(_ fn: JSFunction) -> HSEventTap {
        callback?.detach(from: self)
        callback = JSCallback(value: fn, owner: self)
        return self
    }

    @objc func isEnabled() -> Bool {
        return running
    }

    @objc func isCreated() -> Bool {
        return unsafe tapPort != nil
    }

    // MARK: - C callback bridge

    // Static @convention(c) function used as the CGEventTap callback.
    // Delivery is always on the main run loop thread (we use CFRunLoopGetMain()).
    private static let tapCallback: CGEventTapCallBack = { proxy, type, event, userInfo in
        guard let userInfo = unsafe userInfo else {
            // Pass the event through unowned — we did not create it, so no retain is needed.
            return unsafe Unmanaged.passUnretained(event)
        }
        let tap = unsafe Unmanaged<HSEventTap>.fromOpaque(userInfo).takeUnretainedValue()
        return unsafe tap.handleEvent(proxy: proxy, type: type, event: event)
    }

    private func handleEvent(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS disables taps that take too long; re-enable immediately.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = unsafe tapPort {
                CGEvent.tapEnable(tap: port, enable: true)
            }
            AKWarning("hs.eventtap: tap \(identifier) was disabled by system — re-enabled")
            return unsafe Unmanaged.passUnretained(event)
        }

        if let handler = swiftHandler {
            let result = handler(type, event)
            // For listen-only taps the OS ignores the return value; pass the event through
            // explicitly for clarity. For modify taps, nil return consumes the event.
            if listenOnly { return unsafe Unmanaged.passUnretained(event) }
            if let result { return unsafe Unmanaged.passUnretained(result) }
            return nil
        }

        guard let callbackFn = callback?.value, !callbackFn.isNull else {
            return unsafe Unmanaged.passUnretained(event)
        }

        let wrapper = HSEventTapEvent(cgEvent: event)
        let result = callbackFn.call(withArguments: [wrapper])

        if let context = callbackFn.context, let exc = context.exception, !exc.isUndefined {
            AKError("hs.eventtap: Error in tap callback: \(exc.toString() ?? "unknown")")
            context.exception = nil
        }

        let decision = Self.interpretCallbackResult(result, tapIdentifier: identifier)

        // Post any events the callback returned, from either kind of tap. Posting through the tap's
        // proxy puts them into the event stream past this tap (as v1 did). For a modify tap they're
        // ahead of the event being handled; a listen-only tap doesn't hold the event, so it has
        // already moved on and they land just after it.
        if !decision.eventsToPost.isEmpty {
            PermissionsManager.shared.warnIfEventPostingDenied("hs.eventtap(\(identifier))")
            for newEvent in decision.eventsToPost {
                unsafe newEvent.cgEvent.tapPostEvent(proxy)
            }
        }

        // For listen-only taps the OS ignores the decision; always pass through.
        if listenOnly { return unsafe Unmanaged.passUnretained(event) }

        // Warn once per modify tap if the callback does not explicitly return a boolean.
        if !hasWarnedAboutReturnValue, !decision.isExplicit {
            AKWarning("hs.eventtap(\(identifier)): callback did not return hs.eventtap.consume or hs.eventtap.emit — defaulting to emit (pass-through). Return false/hs.eventtap.consume to suppress events, or true/hs.eventtap.emit to pass them through.")
            hasWarnedAboutReturnValue = true
        }

        // Returning false from the callback suppresses (consumes) the event.
        if !decision.passThrough {
            return nil
        }

        // Return the event from the wrapper in case the callback modified any properties.
        // Still the same CGEvent we were given, so no retain is needed.
        return unsafe Unmanaged.passUnretained(wrapper.cgEvent)
    }

    // MARK: - Callback results

    /// What a modify tap's callback asked for
    struct CallbackDecision {
        /// Whether the handled event passes through (false consumes it)
        var passThrough = true
        /// Events to post ahead of the handled event
        var eventsToPost: [HSEventTapEvent] = []
        /// Whether the callback returned a boolean decision (alone or as the first element of an array)
        var isExplicit = false
    }

    /// The most events one callback can return to post
    nonisolated static let maxEventsToPost = 1000

    /// Interpret a modify tap callback's return value: a boolean, or `[boolean, HSEventTapEvent[]]`.
    /// Anything else passes the event through. Invalid entries in the events array are skipped with a warning.
    static func interpretCallbackResult(_ result: JSValue?, tapIdentifier: String) -> CallbackDecision {
        var decision = CallbackDecision()
        guard let result else { return decision }

        if result.isBoolean {
            decision.passThrough = result.toBool()
            decision.isExplicit = true
            return decision
        }

        guard result.isArray else { return decision }

        if let first = result.atIndex(0), first.isBoolean {
            decision.passThrough = first.toBool()
            decision.isExplicit = true
        }

        guard let events = result.atIndex(1), !events.isUndefined, !events.isNull else { return decision }
        guard events.isArray else {
            AKWarning("hs.eventtap(\(tapIdentifier)): the second element of the callback's return value must be an array of events — ignoring it")
            return decision
        }

        // JS array lengths are unsigned 32-bit, so read the length without signed wrapping, and refuse
        // lists far longer than any callback needs (a sparse array can be huge and hold nothing).
        let count = Int(events.forProperty("length")?.toUInt32() ?? 0)
        guard count <= maxEventsToPost else {
            AKWarning("hs.eventtap(\(tapIdentifier)): the callback returned \(count) events, more than the limit of \(maxEventsToPost) — ignoring them")
            return decision
        }
        for index in 0..<count {
            guard let element = events.atIndex(index), element.isObject,
                  let event = element.toObjectOf(HSEventTapEvent.self) as? HSEventTapEvent else {
                AKWarning("hs.eventtap(\(tapIdentifier)): element \(index) of the callback's events array is not an HSEventTapEvent — skipping it")
                continue
            }
            decision.eventsToPost.append(event)
        }
        return decision
    }
}
