//
//  HSEventTapEvent.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore
import CoreGraphics
import Carbon

// MARK: - Protocol

/// An input event captured or constructed by hs.eventtap.
///
/// Objects of this type are passed to event tap callbacks and can also be created directly
/// via the factory methods on hs.eventtap. Properties can be inspected and modified before
/// the event is passed through or posted back to the system.
@objc protocol HSEventTapEventAPI: HSTypeAPI, JSExport {
    /// The numeric code of the kind of event this is, matching a value in hs.eventtap.eventTypes
    /// - Example:
    /// ```js
    /// const types = hs.eventtap.eventTypes
    /// hs.eventtap.addWatcher([types.keyDown, types.keyUp], (event) => {
    ///     if (event.code === types.keyDown) console.log("Key down")
    /// })
    /// ```
    @objc var code: Int { get }

    /// The name of the kind of event this is (e.g. "keyDown"), matching a key in hs.eventtap.eventTypes,
    /// or null if the event's code isn't one listed there
    /// - Example:
    /// ```js
    /// const types = hs.eventtap.eventTypes
    /// hs.eventtap.addWatcher([types.keyDown, types.keyUp], (event) => {
    ///     console.log("Event: " + event.name)
    /// })
    /// ```
    @objc var name: String? { get }

    /// The virtual key code for keyboard events (get/set)
    /// - Example:
    /// ```js
    /// hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], (event) => {
    ///     console.log("Key code: " + event.keyCode)
    /// })
    /// ```
    @objc var keyCode: Int { get set }

    /// The raw modifier flags bitmask (get/set). Use values from hs.eventtap.modifierFlags.
    /// - Example:
    /// ```js
    /// const evt = hs.eventtap.makeKeyEvent("a", true)
    /// evt.rawFlags = hs.eventtap.modifierFlags.cmd
    /// evt.post()
    /// ```
    @objc var rawFlags: Int { get set }

    /// An array of active modifier key names (e.g. ["cmd", "shift"]) (get/set).
    ///
    /// When a device-specific modifier is detected, both the generic and side-specific
    /// names are included — e.g. pressing the left Command key yields ["cmd", "leftCmd"].
    ///
    /// Setting this replaces the event's modifiers with the named ones, accepting the same names
    /// as `hs.eventtap.keyStroke()` ("cmd", "shift", "alt", "ctrl", "fn", "capslock", and the
    /// side-specific forms such as "rightCmd"). Unknown names are ignored. This only changes the
    /// event's flags: an application that tracks modifier key presses itself may also need to see
    /// the modifier keys go down and up, which `hs.eventtap.keyStroke(mods, key, app)` does for you.
    /// - Example:
    /// ```js
    /// hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], (event) => {
    ///     if (event.flags.includes("rightCmd")) console.log("Right Cmd held")
    /// })
    ///
    /// const evt = hs.eventtap.makeKeyEvent("r", true)
    /// evt.flags = ["cmd"]
    /// ```
    @objc var flags: JSArray<String> { get set }

    /// The event's screen position as {x, y} in Hammerspoon screen coordinates
    /// (top-left origin of primary display, y increases downward, matching hs.screen).
    /// - Example:
    /// ```js
    /// hs.eventtap.addWatcher([hs.eventtap.eventTypes.mouseMoved], (event) => {
    ///     const loc = event.location
    ///     console.log("Mouse at " + loc.x + ", " + loc.y)
    /// })
    /// ```
    @objc var location: JSDictionary<Double> { get set }

    /// The mouse button number for mouse events (0=left, 1=right, 2=middle)
    /// - Example:
    /// ```js
    /// hs.eventtap.addWatcher([hs.eventtap.eventTypes.otherMouseDown], (event) => {
    ///     console.log("Button: " + event.buttonNumber)
    /// })
    /// ```
    @objc var buttonNumber: Int { get set }

    /// The horizontal scroll delta for scroll wheel events, in lines, which may be fractional.
    ///
    /// Setting this changes how far the event scrolls. The pixel delta (`scrollingPixelDeltaX`)
    /// is scaled to match, so negating this reverses the event's horizontal scrolling. To choose
    /// the pixel delta yourself, set `scrollingPixelDeltaX` after this.
    /// - Example:
    /// ```js
    /// hs.eventtap.addWatcher([hs.eventtap.eventTypes.scrollWheel], (event) => {
    ///     console.log("Scroll X: " + event.scrollingDeltaX)
    /// })
    /// ```
    @objc var scrollingDeltaX: Double { get set }

    /// The vertical scroll delta for scroll wheel events, in lines, which may be fractional.
    ///
    /// Setting this changes how far the event scrolls. The pixel delta (`scrollingPixelDeltaY`)
    /// is scaled to match, so negating this reverses the event's vertical scrolling. To choose
    /// the pixel delta yourself, set `scrollingPixelDeltaY` after this.
    /// - Example:
    /// ```js
    /// // Reverse the direction of the mouse wheel, but not of the trackpad
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.scrollWheel], (event) => {
    ///     if (!event.isContinuousScroll) event.scrollingDeltaY = -event.scrollingDeltaY
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var scrollingDeltaY: Double { get set }

    /// The horizontal scroll delta for scroll wheel events, in pixels.
    ///
    /// Applications that scroll smoothly, as most do on a trackpad, use this rather than
    /// `scrollingDeltaX`. Setting it changes only the pixel delta.
    /// - Example:
    /// ```js
    /// hs.eventtap.addWatcher([hs.eventtap.eventTypes.scrollWheel], (event) => {
    ///     console.log("Scrolled " + event.scrollingPixelDeltaX + " pixels horizontally")
    /// })
    /// ```
    @objc var scrollingPixelDeltaX: Double { get set }

    /// The vertical scroll delta for scroll wheel events, in pixels.
    ///
    /// Applications that scroll smoothly, as most do on a trackpad, use this rather than
    /// `scrollingDeltaY`. Setting it changes only the pixel delta.
    /// - Example:
    /// ```js
    /// // Make trackpad scrolling twice as fast
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.scrollWheel], (event) => {
    ///     if (event.isContinuousScroll) event.scrollingPixelDeltaY *= 2
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var scrollingPixelDeltaY: Double { get set }

    /// Where this scroll wheel event falls in a scrolling gesture on a trackpad or Magic Mouse:
    /// "mayBegin" (fingers touched down), "began", "changed", "ended" (fingers lifted) or
    /// "cancelled". Null for scrolling that isn't part of a gesture (such as a mouse wheel, or
    /// momentum scrolling after the fingers lift, which `momentumPhase` describes), and for
    /// events that aren't scroll wheel events.
    /// - Example:
    /// ```js
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.scrollWheel], (event) => {
    ///     if (event.scrollPhase === "began") console.log("Started scrolling")
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var scrollPhase: String? { get }

    /// Where this scroll wheel event falls in the momentum (inertial) scrolling that continues
    /// after the fingers lift from a trackpad or Magic Mouse: "began", "changed" or "ended".
    /// Null for scrolling that isn't momentum scrolling, and for events that aren't scroll
    /// wheel events.
    /// - Example:
    /// ```js
    /// // Ignore momentum scrolling, so scrolling stops as soon as the fingers lift
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.scrollWheel], (event) => {
    ///     if (event.momentumPhase !== null) return hs.eventtap.consume
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var momentumPhase: String? { get }

    /// Whether this scroll wheel event came from a device that scrolls continuously, such as a
    /// trackpad or Magic Mouse, rather than one that scrolls in discrete steps, such as a
    /// traditional mouse wheel. Always false for events that aren't scroll wheel events.
    /// - Example:
    /// ```js
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.scrollWheel], (event) => {
    ///     // Only affect the mouse wheel, not the trackpad
    ///     if (event.isContinuousScroll) return hs.eventtap.emit
    ///     console.log("Mouse wheel scrolled " + event.scrollingDeltaY + " lines")
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var isContinuousScroll: Bool { get }

    /// The Unicode characters produced by this keyboard event, or null for non-keyboard events
    /// - Example:
    /// ```js
    /// hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], (event) => {
    ///     console.log("Typed: " + event.characters)
    /// })
    /// ```
    @objc var characters: String? { get }

    /// Whether this key down event is an auto-repeat, generated by macOS while the key is held
    /// down, rather than a new press of the key. Always false for events that aren't key down
    /// events. For system keys (media, volume, brightness), use `systemKey.isRepeat` instead.
    /// - Example:
    /// ```js
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], (event) => {
    ///     // Only react to new presses, not to the key repeating while held
    ///     if (event.isRepeat) return hs.eventtap.emit
    ///     console.log("Pressed key " + event.keyCode)
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var isRepeat: Bool { get }

    /// {{key: string, keyCode: number, isDown: boolean, isRepeat: boolean} | null} For a system key event (media, volume, brightness and other special keys), an object
    /// describing the key; for any other event, null.
    ///
    /// The object has `key` (a name from `hs.eventtap.systemKeys`, or "unknown"), `keyCode`
    /// (the numeric system key code), `isDown` (true for key down, false for key up) and
    /// `isRepeat` (true if the key is auto-repeating). Watch for these events with
    /// `hs.eventtap.eventTypes.systemDefined`; other kinds of system-defined event, which don't
    /// represent a key, also yield null.
    /// - Example:
    /// ```js
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.systemDefined], (event) => {
    ///     const sysKey = event.systemKey
    ///     if (sysKey && sysKey.key === "PLAY" && sysKey.isDown) console.log("Play pressed")
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var systemKey: [String: Any]? { get }

    /// The Unix process ID of the process that generated this event.
    ///
    /// Input from real hardware (keyboards, mice, trackpads) reports 0, while events posted by an
    /// application (including events made with `hs.eventtap`) report that application's PID. This
    /// lets a watcher tell physical input apart from synthetic input.
    /// - Example:
    /// ```js
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], (event) => {
    ///     if (event.sourcePID === 0) console.log("Real key press")
    ///     else console.log("Synthetic key press from PID " + event.sourcePID)
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var sourcePID: Int { get }

    /// The Unix process ID of the process macOS intends to deliver this event to, or 0 if it
    /// hasn't chosen one.
    ///
    /// This is macOS's choice at the point event taps see the event, which for keyboard events
    /// is the frontmost application. Mouse events may also report the frontmost application,
    /// even when they are over another application's window: to find what is under the
    /// pointer, use `hs.window.windowAtPoint(event.location)`.
    /// - Example:
    /// ```js
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], (event) => {
    ///     const app = hs.application.frontmost()
    ///     if (app && event.targetPID === app.pid) console.log("Key press for " + app.name)
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var targetPID: Int { get }

    /// When this event occurred, in nanoseconds since the system started, on the same clock as
    /// `hs.timer.absoluteTime()`. Events made with `hs.eventtap`'s `make...` functions may
    /// report 0.
    /// - Example:
    /// ```js
    /// // Detect the Shift key being tapped twice within 300ms
    /// let lastShift = 0
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.flagsChanged], (event) => {
    ///     if (!event.flags.includes("shift")) return hs.eventtap.emit
    ///     if (event.timestamp - lastShift < 300e6) console.log("Double Shift")
    ///     lastShift = event.timestamp
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var timestamp: Int { get }

    /// A number stored in the event for your own use, 0 unless something has set it.
    ///
    /// Tag the events you post with a value of your choosing, and your watchers can then
    /// recognise them, for example to let them through rather than acting on them again.
    /// It is an integer: fractional values are truncated.
    /// - Example:
    /// ```js
    /// const MY_TAG = 4242
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], (event) => {
    ///     if (event.userData === MY_TAG) return hs.eventtap.emit  // posted by us below
    ///     console.log("Key pressed: " + event.keyCode)
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    ///
    /// const evt = hs.eventtap.makeKeyEvent("a", true)
    /// evt.userData = MY_TAG
    /// evt.post()  // passes through every tap, including the one above
    /// ```
    @objc var userData: Int { get set }

    /// The click count of a mouse button event: 1 for a single click, 2 for the second click of
    /// a double click, and so on. 0 for events that aren't mouse button or drag events.
    ///
    /// Setting this changes the click count that applications see, for example to turn a single
    /// click into a double click.
    /// - Example:
    /// ```js
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.leftMouseDown], (event) => {
    ///     if (event.clickCount === 2) console.log("Double click")
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var clickCount: Int { get set }

    /// How far the mouse moved horizontally since the previous mouse movement event, in
    /// pixels. Positive values are to the right. Unlike `location`, this keeps changing when
    /// the pointer is held at the edge of the screen. 0 for events that aren't mouse events.
    /// - Example:
    /// ```js
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.mouseMoved], (event) => {
    ///     console.log("Moved " + event.mouseDeltaX + ", " + event.mouseDeltaY)
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var mouseDeltaX: Double { get }

    /// How far the mouse moved vertically since the previous mouse movement event, in pixels.
    /// Positive values are downward. Unlike `location`, this keeps changing when the pointer
    /// is held at the edge of the screen. 0 for events that aren't mouse events.
    /// - Example:
    /// ```js
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.otherMouseDragged], (event) => {
    ///     console.log("Dragged " + event.mouseDeltaY + " pixels vertically")
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var mouseDeltaY: Double { get }

    /// How firmly a mouse button is being pressed, from 0 to 1. On a Force Touch trackpad this
    /// varies with the pressure applied; devices that can't sense pressure usually report 1
    /// while a button is down and 0 otherwise. 0 for events that aren't mouse events.
    /// - Example:
    /// ```js
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.leftMouseDragged], (event) => {
    ///     if (event.pressure > 0.8) console.log("Pressing hard")
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var pressure: Double { get }

    /// The hardware type of the keyboard that produced this keyboard event, as a number macOS
    /// assigns. It identifies the kind of keyboard, such as ANSI, ISO or JIS, that the key codes
    /// come from. 0 for events that aren't keyboard events.
    /// - Example:
    /// ```js
    /// const tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], (event) => {
    ///     console.log("Keyboard type: " + event.keyboardType)
    ///     return hs.eventtap.emit
    /// })
    /// tap.start()
    /// ```
    @objc var keyboardType: Int { get }

    /// Create an independent copy of this event
    /// - Returns: A new HSEventTapEvent with the same properties, or null if the copy failed
    /// - Example:
    /// ```js
    /// const copy = event.duplicate()
    /// copy.keyCode = 0  // modify the copy
    /// copy.post()
    /// ```
    @objc func duplicate() -> HSEventTapEvent?

    /// Post this event to the HID event stream, optionally targeting a specific application.
    ///
    /// When `app` is omitted or `null`, the event is posted to the global HID stream and
    /// delivered by the OS as if a real input device generated it. When an application is
    /// provided, the event is delivered directly to that process by PID.
    ///
    /// - Parameter app?: {HSApplication | null} The application to target, or null/omit to post globally
    /// - Example:
    /// ```js
    /// const evt = hs.eventtap.makeKeyEvent("a", true)
    /// evt.post()                              // post globally
    ///
    /// const safari = hs.application.find("Safari")
    /// if (safari) evt.post(safari)            // post directly to Safari
    /// ```
    @objc func post(_ app: HSApplication?)
}

// MARK: - Implementation

@_documentation(visibility: private)
@MainActor
@objc class HSEventTapEvent: NSObject, HSEventTapEventAPI {
    @objc var typeName = "HSEventTapEvent"

    @objc func toString() -> String {
        return "<\(typeName): \(name ?? String(code))>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    // The wrapped CGEvent. Mutable so property setters can update it.
    var cgEvent: CGEvent

    init(cgEvent: CGEvent) {
        self.cgEvent = cgEvent
    }

    isolated deinit {
        AKGarbage("deinit of HSEventTapEvent")
    }

    @objc var code: Int {
        return Int(cgEvent.type.rawValue)
    }

    @objc var name: String? {
        return HSEventTapModule.eventNames[code]
    }

    @objc var keyCode: Int {
        get { Int(cgEvent.getIntegerValueField(.keyboardEventKeycode)) }
        set { cgEvent.setIntegerValueField(.keyboardEventKeycode, value: Int64(newValue)) }
    }

    @objc var rawFlags: Int {
        get { Int(bitPattern: UInt(cgEvent.flags.rawValue & UInt64(Int.max))) }
        set { cgEvent.flags = CGEventFlags(rawValue: UInt64(bitPattern: Int64(newValue))) }
    }

    @objc var flags: JSArray<String> {
        get { JSValue.bridging(CGEventFlags.modifierNames(from: cgEvent.flags)) }
        set {
            guard let names = convertJSArguments("HSEventTapEvent", { try newValue.toArray(of: String.self, named: "flags") }) else { return }
            cgEvent.flags = cgEvent.flags.replacingModifiers(with: CGEventFlags.from(modifierNames: names))
        }
    }

    @objc var location: JSDictionary<Double> {
        get {
            let loc = cgEvent.location
            return JSValue.bridging(["x": Double(loc.x), "y": Double(loc.y)])
        }
        set {
            guard let location = convertJSArguments("HSEventTapEvent", { try newValue.toDictionary(of: Double.self, named: "location") }) else { return }
            let x = location["x"] ?? Double(cgEvent.location.x)
            let y = location["y"] ?? Double(cgEvent.location.y)
            cgEvent.location = CGPoint(x: x, y: y)
        }
    }

    @objc var buttonNumber: Int {
        get { Int(cgEvent.getIntegerValueField(.mouseEventButtonNumber)) }
        set { cgEvent.setIntegerValueField(.mouseEventButtonNumber, value: Int64(newValue)) }
    }

    @objc var scrollingDeltaX: Double {
        get { cgEvent.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2) }
        set { setScrollDelta(newValue, lines: .scrollWheelEventDeltaAxis2,
                             fractionalLines: .scrollWheelEventFixedPtDeltaAxis2,
                             pixels: .scrollWheelEventPointDeltaAxis2) }
    }

    @objc var scrollingDeltaY: Double {
        get { cgEvent.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1) }
        set { setScrollDelta(newValue, lines: .scrollWheelEventDeltaAxis1,
                             fractionalLines: .scrollWheelEventFixedPtDeltaAxis1,
                             pixels: .scrollWheelEventPointDeltaAxis1) }
    }

    @objc var scrollingPixelDeltaX: Double {
        get { cgEvent.getDoubleValueField(.scrollWheelEventPointDeltaAxis2) }
        set { cgEvent.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: newValue) }
    }

    @objc var scrollingPixelDeltaY: Double {
        get { cgEvent.getDoubleValueField(.scrollWheelEventPointDeltaAxis1) }
        set { cgEvent.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: newValue) }
    }

    /// Sets one axis of a scroll event's line delta, keeping its pixel delta in proportion.
    ///
    /// Setting the integer line field makes CoreGraphics recompute the other two fields for that
    /// axis, and its recomputed pixel delta has a different magnitude from the original (3 lines
    /// of 30 pixels, negated, becomes -24 pixels). So scale the original pixel delta instead,
    /// then restore the fractional line delta, which the recompute rounds.
    private func setScrollDelta(_ value: Double, lines: CGEventField,
                                fractionalLines: CGEventField, pixels: CGEventField) {
        // A NaN or infinite value from JS would trap when converted to an integer.
        guard value.isFinite else {
            AKError("HSEventTapEvent: scroll deltas must be finite numbers, not \(value)")
            return
        }
        let oldLines = cgEvent.getDoubleValueField(fractionalLines)
        let oldPixels = cgEvent.getDoubleValueField(pixels)
        let wholeLines = max(Double(Int32.min), min(Double(Int32.max), value.rounded()))
        cgEvent.setIntegerValueField(lines, value: Int64(wholeLines))
        cgEvent.setDoubleValueField(fractionalLines, value: value)
        if oldLines != 0 {
            cgEvent.setDoubleValueField(pixels, value: (oldPixels * value / oldLines).rounded())
        }
    }

    @objc var scrollPhase: String? {
        guard cgEvent.type == .scrollWheel else { return nil }
        switch CGScrollPhase(rawValue: UInt32(truncatingIfNeeded: cgEvent.getIntegerValueField(.scrollWheelEventScrollPhase))) {
        case .mayBegin: return "mayBegin"
        case .began: return "began"
        case .changed: return "changed"
        case .ended: return "ended"
        case .cancelled: return "cancelled"
        default: return nil
        }
    }

    @objc var momentumPhase: String? {
        guard cgEvent.type == .scrollWheel else { return nil }
        switch CGMomentumScrollPhase(rawValue: UInt32(truncatingIfNeeded: cgEvent.getIntegerValueField(.scrollWheelEventMomentumPhase))) {
        case .begin: return "began"
        case .continuous: return "changed"
        case .end: return "ended"
        default: return nil
        }
    }

    @objc var isContinuousScroll: Bool {
        guard cgEvent.type == .scrollWheel else { return false }
        return cgEvent.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
    }

    @objc var characters: String? {
        let t = cgEvent.type
        guard t == .keyDown || t == .keyUp else { return nil }
        var length = 0
        unsafe cgEvent.keyboardGetUnicodeString(maxStringLength: 0, actualStringLength: &length, unicodeString: nil)
        guard length > 0 else { return nil }
        var buffer = [UniChar](repeating: 0, count: length)
        unsafe cgEvent.keyboardGetUnicodeString(maxStringLength: length, actualStringLength: &length, unicodeString: &buffer)
        return unsafe String(utf16CodeUnits: buffer, count: length)
    }

    @objc var isRepeat: Bool {
        guard cgEvent.type == .keyDown else { return false }
        return cgEvent.getIntegerValueField(.keyboardEventAutorepeat) != 0
    }

    @objc var systemKey: [String: Any]? {
        return SystemKey.decode(cgEvent)
    }

    @objc var sourcePID: Int {
        return Int(cgEvent.getIntegerValueField(.eventSourceUnixProcessID))
    }

    @objc var targetPID: Int {
        return Int(cgEvent.getIntegerValueField(.eventTargetUnixProcessID))
    }

    @objc var timestamp: Int {
        return Int(clamping: cgEvent.timestamp)
    }

    @objc var userData: Int {
        get { Int(cgEvent.getIntegerValueField(.eventSourceUserData)) }
        set { cgEvent.setIntegerValueField(.eventSourceUserData, value: Int64(newValue)) }
    }

    @objc var clickCount: Int {
        get {
            guard Self.mouseButtonTypes.contains(cgEvent.type) else { return 0 }
            return Int(cgEvent.getIntegerValueField(.mouseEventClickState))
        }
        set { cgEvent.setIntegerValueField(.mouseEventClickState, value: Int64(newValue)) }
    }

    @objc var mouseDeltaX: Double {
        guard Self.mouseTypes.contains(cgEvent.type) else { return 0 }
        return cgEvent.getDoubleValueField(.mouseEventDeltaX)
    }

    @objc var mouseDeltaY: Double {
        guard Self.mouseTypes.contains(cgEvent.type) else { return 0 }
        return cgEvent.getDoubleValueField(.mouseEventDeltaY)
    }

    @objc var pressure: Double {
        guard Self.mouseTypes.contains(cgEvent.type) else { return 0 }
        return cgEvent.getDoubleValueField(.mouseEventPressure)
    }

    @objc var keyboardType: Int {
        guard Self.keyboardTypes.contains(cgEvent.type) else { return 0 }
        return Int(cgEvent.getIntegerValueField(.keyboardEventKeyboardType))
    }

    /// Mouse button events, which carry a click count.
    private static let mouseButtonTypes: Set<CGEventType> = [
        .leftMouseDown, .leftMouseUp, .leftMouseDragged,
        .rightMouseDown, .rightMouseUp, .rightMouseDragged,
        .otherMouseDown, .otherMouseUp, .otherMouseDragged,
    ]

    /// Mouse button and movement events, which carry movement deltas and pressure.
    private static let mouseTypes: Set<CGEventType> = mouseButtonTypes.union([.mouseMoved])

    /// Keyboard events, which carry a keyboard type.
    private static let keyboardTypes: Set<CGEventType> = [.keyDown, .keyUp, .flagsChanged]

    @objc func duplicate() -> HSEventTapEvent? {
        guard let copy = cgEvent.copy() else { return nil }
        return HSEventTapEvent(cgEvent: copy)
    }

    @objc func post(_ app: HSApplication?) {
        PermissionsManager.shared.warnIfEventPostingDenied("hs.eventtap.event.post")
        guard let app = app else {
            cgEvent.post(tap: .cghidEventTap)
            return
        }
        // Deliver directly to a specific application by PID (CGEvent.postToPid, macOS 10.11+).
        cgEvent.postToPid(pid_t(app.pid))
    }
}

// MARK: - CGEventFlags helpers

extension CGEventFlags {
    // Device-specific left/right modifier bits embedded in the low word of CGEventFlags.rawValue.
    // Values from IOKit/hidsystem/IOLLEvent.h (NX_DEVICE*KEYMASK constants).
    // swiftlint:disable colon
    private static let leftCtrlMask:   UInt64 = 0x00000001
    private static let leftShiftMask:  UInt64 = 0x00000002
    private static let rightShiftMask: UInt64 = 0x00000004
    private static let leftCmdMask:    UInt64 = 0x00000008
    private static let rightCmdMask:   UInt64 = 0x00000010
    private static let leftAltMask:    UInt64 = 0x00000020
    private static let rightAltMask:   UInt64 = 0x00000040
    private static let rightCtrlMask:  UInt64 = 0x00002000
    // swiftlint:enable colon

    /// Every bit that `from(modifierNames:)` can set: the modifier masks and their device bits.
    private static let allModifierBits: UInt64 =
        CGEventFlags([.maskCommand, .maskShift, .maskAlternate, .maskControl,
                      .maskSecondaryFn, .maskAlphaShift]).rawValue
        | leftCtrlMask | leftShiftMask | rightShiftMask | leftCmdMask
        | rightCmdMask | leftAltMask | rightAltMask | rightCtrlMask

    /// Returns these flags with their modifiers replaced by `modifiers`, keeping every other bit
    /// (e.g. `maskNonCoalesced`) as it was.
    func replacingModifiers(with modifiers: CGEventFlags) -> CGEventFlags {
        CGEventFlags(rawValue: (rawValue & ~Self.allModifierBits) | (modifiers.rawValue & Self.allModifierBits))
    }

    static func modifierNames(from flags: CGEventFlags) -> [String] {
        var names: [String] = []
        let raw = flags.rawValue

        if flags.contains(.maskCommand) {
            names.append("cmd")
            if raw & leftCmdMask  != 0 { names.append("leftCmd") }
            if raw & rightCmdMask != 0 { names.append("rightCmd") }
        }
        if flags.contains(.maskShift) {
            names.append("shift")
            if raw & leftShiftMask  != 0 { names.append("leftShift") }
            if raw & rightShiftMask != 0 { names.append("rightShift") }
        }
        if flags.contains(.maskAlternate) {
            names.append("alt")
            if raw & leftAltMask  != 0 { names.append("leftAlt") }
            if raw & rightAltMask != 0 { names.append("rightAlt") }
        }
        if flags.contains(.maskControl) {
            names.append("ctrl")
            if raw & leftCtrlMask  != 0 { names.append("leftCtrl") }
            if raw & rightCtrlMask != 0 { names.append("rightCtrl") }
        }
        if flags.contains(.maskSecondaryFn) { names.append("fn") }
        if flags.contains(.maskAlphaShift) { names.append("capslock") }
        return names
    }

    static func from(modifierNames names: [String]) -> CGEventFlags {
        var flags = CGEventFlags()
        var raw: UInt64 = 0
        for name in names {
            switch name.lowercased() {
            case "cmd", "command", "⌘":
                flags.insert(.maskCommand)
            case "leftcmd", "leftcommand":
                flags.insert(.maskCommand)
                raw |= leftCmdMask
            case "rightcmd", "rightcommand":
                flags.insert(.maskCommand)
                raw |= rightCmdMask
            case "shift", "⇧":
                flags.insert(.maskShift)
            case "leftshift":
                flags.insert(.maskShift)
                raw |= leftShiftMask
            case "rightshift":
                flags.insert(.maskShift)
                raw |= rightShiftMask
            case "alt", "option", "⌥":
                flags.insert(.maskAlternate)
            case "leftalt", "leftoption":
                flags.insert(.maskAlternate)
                raw |= leftAltMask
            case "rightalt", "rightoption":
                flags.insert(.maskAlternate)
                raw |= rightAltMask
            case "ctrl", "control", "⌃":
                flags.insert(.maskControl)
            case "leftctrl", "leftcontrol":
                flags.insert(.maskControl)
                raw |= leftCtrlMask
            case "rightctrl", "rightcontrol":
                flags.insert(.maskControl)
                raw |= rightCtrlMask
            case "fn": flags.insert(.maskSecondaryFn)
            case "capslock": flags.insert(.maskAlphaShift)
            default: break
            }
        }
        return CGEventFlags(rawValue: flags.rawValue | raw)
    }
}

// MARK: - Modifier key presses

/// A modifier key that `hs.eventtap.keyStroke(mods, key, app)` presses around the key, the way a
/// real keyboard would.
struct ModifierKey: Equatable {
    /// The virtual key code of the modifier key (e.g. kVK_Command)
    let keyCode: CGKeyCode
    /// The flags this key sets while it's held: the modifier mask plus the device bit for its side
    let flags: CGEventFlags

    /// Returns the modifier keys for the given modifier names, in the order given, without
    /// duplicates. Generic names ("cmd") press the left-hand key. Unknown names and "capslock",
    /// which is a toggle rather than a held key, are skipped.
    static func keys(forModifierNames names: [String]) -> [ModifierKey] {
        var keys: [ModifierKey] = []
        for name in names {
            let key: ModifierKey?
            switch name.lowercased() {
            case "cmd", "command", "⌘", "leftcmd", "leftcommand":
                key = ModifierKey(keyCode: CGKeyCode(kVK_Command), names: ["leftCmd"])
            case "rightcmd", "rightcommand":
                key = ModifierKey(keyCode: CGKeyCode(kVK_RightCommand), names: ["rightCmd"])
            case "shift", "⇧", "leftshift":
                key = ModifierKey(keyCode: CGKeyCode(kVK_Shift), names: ["leftShift"])
            case "rightshift":
                key = ModifierKey(keyCode: CGKeyCode(kVK_RightShift), names: ["rightShift"])
            case "alt", "option", "⌥", "leftalt", "leftoption":
                key = ModifierKey(keyCode: CGKeyCode(kVK_Option), names: ["leftAlt"])
            case "rightalt", "rightoption":
                key = ModifierKey(keyCode: CGKeyCode(kVK_RightOption), names: ["rightAlt"])
            case "ctrl", "control", "⌃", "leftctrl", "leftcontrol":
                key = ModifierKey(keyCode: CGKeyCode(kVK_Control), names: ["leftCtrl"])
            case "rightctrl", "rightcontrol":
                key = ModifierKey(keyCode: CGKeyCode(kVK_RightControl), names: ["rightCtrl"])
            case "fn":
                key = ModifierKey(keyCode: CGKeyCode(kVK_Function), names: ["fn"])
            default:
                key = nil
            }
            if let key, !keys.contains(key) { keys.append(key) }
        }
        return keys
    }

    private init(keyCode: CGKeyCode, names: [String]) {
        self.keyCode = keyCode
        self.flags = CGEventFlags.from(modifierNames: names)
    }

    /// Builds the events for a keystroke with modifiers, as Apple recommends for
    /// CGEventCreateKeyboardEvent and as a real keyboard produces them: each modifier key goes
    /// down (a flagsChanged event, adding its flags), then the key goes down and up carrying every
    /// modifier's flags, then the modifier keys come up in reverse order.
    ///
    /// Flags that have no held key of their own (capslock) are applied to every event.
    static func keyStrokeEvents(keyCode: CGKeyCode, modifierNames: [String],
                                source: CGEventSource?) -> [CGEvent] {
        let modifiers = keys(forModifierNames: modifierNames)
        let allFlags = CGEventFlags.from(modifierNames: modifierNames)
            .union(CGEventFlags(modifiers.map(\.flags)))
        let extraFlags = allFlags.subtracting(CGEventFlags(modifiers.map(\.flags)))

        var events: [CGEvent] = []
        var held = extraFlags

        func appendModifierEvent(_ modifier: ModifierKey, isDown: Bool) {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: modifier.keyCode,
                                      keyDown: isDown) else { return }
            event.type = .flagsChanged
            event.flags = event.flags.replacingModifiers(with: held)
            events.append(event)
        }

        for modifier in modifiers {
            held.formUnion(modifier.flags)
            appendModifierEvent(modifier, isDown: true)
        }
        for isDown in [true, false] {
            if let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: isDown) {
                event.flags = event.flags.replacingModifiers(with: allFlags)
                events.append(event)
            }
        }
        for (index, modifier) in modifiers.enumerated().reversed() {
            // Recompute from the keys still held, so a mask shared by both sides of a modifier
            // isn't dropped while the other side is still down.
            held = CGEventFlags(modifiers[..<index].map(\.flags)).union(extraFlags)
            appendModifierEvent(modifier, isDown: false)
        }
        return events
    }
}
