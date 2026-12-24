//
//  HSPowerModule.swift
//  Hammerspoon 2
//

import AppKit
import Foundation
import JavaScriptCore
import IOKit
import IOKit.ps
import IOKit.pwr_mgt

// MARK: - Module API protocol

/// Monitor and control system power: prevent sleep, read battery state, respond to
/// power events, and lock or sleep the machine.
///
/// ## Preventing sleep
///
/// ```js
/// // Prevent the display from sleeping while a task runs
/// hs.power.preventSleep("display")
/// // ... do work ...
/// hs.power.allowSleep("display")
/// ```
///
/// ## Watching for system events
///
/// ```js
/// hs.power.on("screensDidLock", () => console.log("Screen locked!"))
/// ```
///
/// ## Reading battery state
///
/// ```js
/// const info = hs.power.batteryInfo()
/// if (info) {
///     console.log(`Battery: ${info.percentage}%, ${info.timeRemaining} minutes remaining`)
/// }
/// ```
@objc protocol HSPowerModuleAPI: JSExport {

    // MARK: Sleep Prevention

    /// Prevents the specified type of system sleep.
    ///
    /// Creates an IOKit power assertion that stops macOS from allowing the specified
    /// type of sleep. Call `allowSleep` with the same type to release the assertion.
    /// - Parameter type: The sleep type to prevent. One of: `"display"` (prevent display
    ///   idle sleep), `"systemIdle"` (prevent system idle sleep), `"system"` (prevent
    ///   all system sleep, including from power button or lid close).
    /// - Returns: `true` if the assertion was created successfully.
    /// - Example:
    ///   ```js
    ///   hs.power.preventSleep("display")
    ///   ```
    func preventSleep(_ type: String) -> Bool

    /// Releases a previously created sleep prevention assertion.
    ///
    /// - Parameter type: The sleep type to allow again. One of: `"display"`, `"systemIdle"`, `"system"`.
    /// - Returns: `true` if an assertion existed and was released, `false` if none was active.
    /// - Example:
    ///   ```js
    ///   hs.power.allowSleep("display")
    ///   ```
    func allowSleep(_ type: String) -> Bool

    /// Returns whether Hammerspoon is currently preventing the specified type of sleep.
    ///
    /// - Parameter type: The sleep type to check. One of: `"display"`, `"systemIdle"`, `"system"`.
    /// - Returns: `true` if this sleep type is currently being prevented.
    /// - Example:
    ///   ```js
    ///   if (hs.power.isSleepPrevented("display")) console.log("display sleep is prevented")
    ///   ```
    func isSleepPrevented(_ type: String) -> Bool

    /// Simulates user activity, briefly resetting the display idle timer.
    ///
    /// Equivalent to moving the mouse — does not create a persistent assertion.
    /// - Example:
    ///   ```js
    ///   hs.power.declareActivity()
    ///   ```
    func declareActivity()

    /// Returns the active power management assertions from all processes on the system.
    ///
    /// - Returns: The assertions
    ///   - pid: {number} The process that holds the assertion
    ///   - name?: {string} The assertion's name, if it has one
    ///   - type?: {string} The kind of assertion, e.g. `"PreventUserIdleDisplaySleep"`
    /// - Example:
    ///   ```js
    ///   hs.power.currentAssertions().forEach(a => console.log(a.pid + " " + a.name))
    ///   ```
    func currentAssertions() -> [[String: Any]]

    // MARK: System Actions

    /// Puts the system to sleep immediately.
    ///
    /// Requires the Automation permission for System Events.
    /// - Example:
    ///   ```js
    ///   hs.power.systemSleep()
    ///   ```
    func systemSleep()

    /// Locks the screen immediately.
    ///
    /// - Note: This function uses private API to lock the screen, it may break in a future macOS update
    /// - Example:
    ///   ```js
    ///   hs.power.lockScreen()
    ///   ```
    func lockScreen()

    /// Starts the screensaver immediately.
    ///
    /// - Example:
    ///   ```js
    ///   hs.power.startScreensaver()
    ///   ```
    func startScreensaver()

    // MARK: Battery & Power State

    /// The current battery charge percentage (0–100), or `-1` if no battery is present.
    ///
    /// - Example:
    ///   ```js
    ///   console.log("Battery:" + hs.power.percentage + "%")
    ///   ```
    var percentage: Int { get }

    /// Whether the battery is currently charging.
    ///
    /// Returns `false` when no battery is present.
    /// - Example:
    ///   ```js
    ///   if (hs.power.isCharging) console.log("Charging")
    ///   ```
    var isCharging: Bool { get }

    /// The current power source.
    ///
    /// Returns `"ac"` when plugged in, `"battery"` when on battery power, `"ups"` when
    /// powered by a UPS, or `"unknown"` if the source cannot be determined.
    /// - Example:
    ///   ```js
    ///   if (hs.power.powerSource === "battery") console.log("Running on battery")
    ///   ```
    var powerSource: String { get }

    /// Whether Low Power Mode is currently active.
    ///
    /// - Example:
    ///   ```js
    ///   if (hs.power.isLowPowerMode) console.log("Low power mode active")
    ///   ```
    var isLowPowerMode: Bool { get }

    /// Whether the screen is currently locked.
    ///
    /// This is `true` from the moment the login window takes over the screen (for example after
    /// `hs.power.lockScreen()`, or once the screensaver's password delay has passed) until the
    /// user unlocks it, and `false` otherwise. Use the `screensDidLock` and `screensDidUnlock`
    /// events to be told when this changes.
    /// - Example:
    ///   ```js
    ///   hs.power.lockScreen()
    ///   hs.timer.doAfter(1, () => {
    ///       if (!hs.power.isScreenLocked) console.log("The screen didn't lock")
    ///   })
    ///   ```
    var isScreenLocked: Bool { get }

    /// The current thermal state of the system.
    ///
    /// Returns one of: `"nominal"`, `"fair"`, `"serious"`, `"critical"`.
    /// - Example:
    ///   ```js
    ///   console.log("Thermal state: " + hs.power.thermalState)
    ///   ```
    var thermalState: String { get }

    /// Returns a snapshot of all available battery information, or `null` if no battery is present.
    ///
    /// - Returns: The battery's information, or `null` if no battery is present. Values are `null` if unavailable on the current hardware
    ///   - percentage: {number} Charge level 0–100, or `-1` if unknown
    ///   - isCharging: {boolean} Whether it's charging
    ///   - isCharged: {boolean} Whether it's fully charged
    ///   - source: {"ac" | "battery" | "ups" | "unknown"} What the Mac is running on
    ///   - cycleCount: {number | null} Charge cycle count
    ///   - capacity: {number | null} Current capacity in mAh
    ///   - maxCapacity: {number | null} Current maximum capacity in mAh
    ///   - designCapacity: {number | null} Original design capacity in mAh
    ///   - voltage: {number | null} Voltage in millivolts
    ///   - amperage: {number | null} Current in milliamps (negative when discharging)
    ///   - watts: {number | null} Power in watts (negative when discharging)
    ///   - temperature: {number | null} Temperature in °C
    ///   - timeRemaining: {number | null} Estimated minutes until the battery is empty, or `null` if calculating or not running on battery
    ///   - timeToFullCharge: {number | null} Estimated minutes to full charge, or `null` if calculating or not charging
    ///   - serial: {string | null} Battery serial number
    /// - Example:
    ///   ```js
    ///   const info = hs.power.batteryInfo()
    ///   if (info) console.log(`${info.percentage}% — ${info.timeRemaining}m remaining`)
    ///   ```
    func batteryInfo() -> [String: Any]?

    // MARK: Watcher

    // NOTE: Private API consumed only by hs.power.js. Two independent native watcher
    // families exist - system power/session events share one notification stream, battery
    // state uses a separate IOPS run-loop source - so each gets its own emitter in JS.
    /// SKIP_DOCS
    @objc(_addEventWatcher:) func _addEventWatcher(_ callback: JSFunction) -> Bool
    /// SKIP_DOCS
    @objc func _removeEventWatcher()
    /// SKIP_DOCS
    @objc var _eventWatcherEmitter: JSFunction? { get set }

    /// SKIP_DOCS
    @objc(_addBatteryWatcher:) func _addBatteryWatcher(_ callback: JSFunction) -> Bool
    /// SKIP_DOCS
    @objc func _removeBatteryWatcher()
    /// SKIP_DOCS
    @objc var _batteryWatcherEmitter: JSFunction? { get set }

    /// The event names `on()`/`once()` accept, across both watcher families - see HSPowerEvent
    /// SKIP_DOCS
    @objc var _eventNames: [String] { get }

    // MARK: - Swift-retained storage for JS-defined enhancements
    // These are set by hs.power.js. They must be real, pre-declared properties (not
    // dynamically-added JS properties) or JavaScriptCore silently drops them the first time
    // it garbage collects the wrapper it created for this object - see issue #185.

    /// SKIP_DOCS
    @objc var on: JSFunction? { get set }
    /// SKIP_DOCS
    @objc var off: JSFunction? { get set }
    /// SKIP_DOCS
    @objc var once: JSFunction? { get set }
}

// MARK: - Module implementation

/// Events emitted by hs.power's two watchers: `change` comes from the battery watcher, every
/// other case from the system power/session event watcher.
nonisolated enum HSPowerEvent: String, HSEventName {
    case screensDidSleep // The displays went to sleep
    case screensDidWake // The displays woke up
    case screensDidLock // The screen was locked
    case screensDidUnlock // The screen was unlocked
    case screensaverDidStart // The screensaver started
    case screensaverDidStop // The screensaver stopped
    case screensaverWillStop // The screensaver is about to stop
    case systemWillSleep // The Mac is about to sleep
    case systemDidWake // The Mac woke from sleep
    case systemWillPowerOff // The user is logging out, or the Mac is about to shut down or restart
    case sessionDidBecomeActive // This user's session became the active one again, after fast user switching
    case sessionDidResignActive // Fast user switching moved to another user's session
    case change // The battery state changed. Read `hs.power.batteryInfo()` for the new state
}

@safe @_documentation(visibility: private)
@MainActor
@objc class HSPowerModule: NSObject, HSModuleAPI, HSPowerModuleAPI {
    var moduleName = "hs.power"
    let engineID: UUID

    private var sleepAssertions: [String: IOPMAssertionID] = [:]

    @objc var _eventWatcherEmitter: JSFunction?
    @objc var _eventNames: [String] { HSPowerEvent.allNames }
    @objc var on: JSFunction?
    @objc var off: JSFunction?
    @objc var once: JSFunction?
    private var eventWatcherCallback: JSCallback?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []

    @objc var _batteryWatcherEmitter: JSFunction?
    private var batteryWatcherCallback: JSCallback?
    private var batteryRunLoopSource: CFRunLoopSource?
    private var batteryContextPointer: UnsafeMutableRawPointer?

    private static let workspaceEvents: [(NSNotification.Name, HSPowerEvent)] = [
        // swiftlint:disable comma
        (NSWorkspace.screensDidSleepNotification,        .screensDidSleep),
        (NSWorkspace.screensDidWakeNotification,         .screensDidWake),
        (NSWorkspace.willSleepNotification,              .systemWillSleep),
        (NSWorkspace.didWakeNotification,                .systemDidWake),
        (NSWorkspace.willPowerOffNotification,           .systemWillPowerOff),
        (NSWorkspace.sessionDidBecomeActiveNotification, .sessionDidBecomeActive),
        (NSWorkspace.sessionDidResignActiveNotification, .sessionDidResignActive),
        // swiftlint:enable comma
    ]

    private static let distributedEvents: [(String, HSPowerEvent)] = [
        // swiftlint:disable comma
        ("com.apple.screensaver.didstart", .screensaverDidStart),
        ("com.apple.screensaver.didstop",  .screensaverDidStop),
        ("com.apple.screensaver.willstop", .screensaverWillStop),
        ("com.apple.screenIsLocked",       .screensDidLock),
        ("com.apple.screenIsUnlocked",     .screensDidUnlock),
        // swiftlint:enable comma
    ]

    required init(engineID: UUID) {
        self.engineID = engineID
        super.init()
        AKGarbage("Init of \(moduleName): \(engineID)")
    }

    func shutdown() {
        for type in Array(sleepAssertions.keys) {
            _ = allowSleep(type)
        }
        _removeEventWatcher()
        _removeBatteryWatcher()
        _eventWatcherEmitter = nil
        _batteryWatcherEmitter = nil
        on = nil
        off = nil
        once = nil
    }

    isolated deinit {
        AKGarbage("Deinit of \(moduleName): \(engineID)")
    }

    @objc func toString() -> String {
        let n = sleepAssertions.count
        return "<\(moduleName): \(n) sleep assertion\(n == 1 ? "" : "s")>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    // MARK: - Sleep Prevention

    func preventSleep(_ type: String) -> Bool {
        guard sleepAssertions[type] == nil else { return true }

        let assertionType: CFString
        switch type {
        case "display":
            assertionType = kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString
        case "systemIdle":
            assertionType = kIOPMAssertionTypePreventUserIdleSystemSleep as CFString
        case "system":
            assertionType = kIOPMAssertionTypePreventSystemSleep as CFString
        default:
            AKWarning("hs.power.preventSleep: unknown type '\(type)' — use 'display', 'systemIdle', or 'system'")
            return false
        }

        var assertionID: IOPMAssertionID = 0
        let result = unsafe IOPMAssertionCreateWithName(
            assertionType,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Hammerspoon 2" as CFString,
            &assertionID
        )

        guard result == kIOReturnSuccess else {
            AKError("hs.power.preventSleep(\(type)): IOPMAssertionCreateWithName failed (\(result))")
            return false
        }

        sleepAssertions[type] = assertionID
        AKDebug("hs.power.preventSleep(\(type)): assertion \(assertionID) created")
        return true
    }

    func allowSleep(_ type: String) -> Bool {
        guard let assertionID = sleepAssertions[type] else { return false }

        let result = IOPMAssertionRelease(assertionID)

        if result != kIOReturnSuccess {
            AKError("hs.power.allowSleep(\(type)): IOPMAssertionRelease failed (\(result))")
            return false
        }

        sleepAssertions.removeValue(forKey: type)
        AKDebug("hs.power.allowSleep(\(type)): assertion \(assertionID) released")
        return true
    }

    func isSleepPrevented(_ type: String) -> Bool {
        return sleepAssertions[type] != nil
    }

    func declareActivity() {
        var assertionID: IOPMAssertionID = 0
        _ = unsafe IOPMAssertionDeclareUserActivity(
            "Hammerspoon 2" as CFString,
            kIOPMUserActiveLocal,
            &assertionID
        )
    }

    func currentAssertions() -> [[String: Any]] {
        var ref: Unmanaged<CFDictionary>?
        guard unsafe IOPMCopyAssertionsByProcess(&ref) == kIOReturnSuccess,
              let dict = unsafe ref?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else {
            return []
        }

        var result: [[String: Any]] = []
        for (pid, list) in dict {
            for entry in list {
                var item: [String: Any] = ["pid": pid.intValue]
                if let n = entry["AssertName"] as? String { item["name"] = n }
                if let t = entry["AssertType"] as? String { item["type"] = t }
                result.append(item)
            }
        }
        return result
    }

    // MARK: - System Actions

    func systemSleep() {
        let script = NSAppleScript(source: #"tell application "System Events" to sleep"#)
        var error: NSDictionary?
        unsafe script?.executeAndReturnError(&error)
        if let error {
            AKError("hs.power.systemSleep: \(error)")
        }
    }

    func lockScreen() {
        // Use private API via dlopen. This method was copied from https://github.com/AerialScreensaver/Aerial
        if let libHandle = unsafe dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY) {
            defer { unsafe dlclose(libHandle) }

            guard let sym = unsafe dlsym(libHandle, "SACScreenSaverStartNow") else {
                AKWarning("SACScreenSaverStartNow symbol is unavailable, the screen will not lock")
                return
            }
            typealias SACFunction = @convention(c) () -> Void
            let SACLockScreenImmediate = unsafe unsafeBitCast(sym, to: SACFunction.self)
            SACLockScreenImmediate()

        }
    }

    func startScreensaver() {
        NSWorkspace.shared.open(
            URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")
        )
        AKDebug("hs.power.startScreensaver: ScreenSaverEngine opened")
    }

    // MARK: - Battery & Power State

    var percentage: Int {
        return batteryRegistryProperties()?["CurrentCapacity"] as? Int ?? -1
    }

    var isCharging: Bool {
        return batteryRegistryProperties()?["IsCharging"] as? Bool ?? false
    }

    var powerSource: String {
        return resolvePowerSource()
    }

    var isLowPowerMode: Bool {
        return ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    var isScreenLocked: Bool {
        // The window server only includes this key in the session dictionary while the screen is
        // locked; it's the same value v1's hs.caffeinate.sessionProperties() reports.
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    var thermalState: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal:        return "nominal"
        case .fair:           return "fair"
        case .serious:        return "serious"
        case .critical:       return "critical"
        @unknown default:     return "nominal"
        }
    }

    func batteryInfo() -> [String: Any]? {
        guard let props = batteryRegistryProperties() else { return nil }

        // Read power source info once for both the source and the time fields
        let blob = unsafe IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        return Self.batteryInfo(
            registry: props,
            powerSource: blob.flatMap { internalBatteryDescription(from: $0) } ?? [:],
            source: blob.map { resolvePowerSource(from: $0) } ?? "unknown",
            sensorTemperature: BatteryTemperatureSensor.read
        )
    }

    /// Builds the `batteryInfo()` result from what macOS reported.
    ///
    /// - Parameters:
    ///   - props: The `IOPMPowerSource` registry entry's properties
    ///   - powerSource: The internal battery's IOPS description, empty if there isn't one
    ///   - source: What the Mac is running on
    ///   - sensorTemperature: Reads the temperature in °C; only called if the registry has none
    nonisolated static func batteryInfo(
        registry props: [String: Any],
        powerSource: [String: Any],
        source: String,
        sensorTemperature: () -> Double?
    ) -> [String: Any] {
        var info: [String: Any] = [:]
        info["percentage"] = props["CurrentCapacity"] as? Int ?? -1
        info["isCharging"] = props["IsCharging"] as? Bool ?? false
        info["isCharged"]  = props["FullyCharged"] as? Bool ?? false
        info["source"]     = source

        info["cycleCount"]     = props["CycleCount"] as? Int ?? NSNull()
        info["capacity"]       = batteryCapacity("AppleRawCurrentCapacity", in: props) ?? NSNull()
        info["maxCapacity"]    = batteryCapacity("AppleRawMaxCapacity", in: props) ?? NSNull()
        info["designCapacity"] = batteryCapacity("DesignCapacity", in: props) ?? NSNull()
        info["voltage"]        = props["Voltage"] as? Int ?? NSNull()

        if let amps = props["Amperage"] as? Int {
            info["amperage"] = amps
            if let volts = props["Voltage"] as? Int {
                // mV × mA ÷ 10^6 = W; sign naturally conveys charge vs discharge
                info["watts"] = Double(volts) * Double(amps) / 1_000_000.0
            } else {
                info["watts"] = NSNull()
            }
        } else {
            info["amperage"] = NSNull()
            info["watts"]    = NSNull()
        }

        if let raw = props["Temperature"] as? Int {
            info["temperature"] = Double(raw) / 100.0
        } else {
            info["temperature"] = sensorTemperature() ?? NSNull()
        }

        // The registry's TimeRemaining is the time to full while charging, so use the IOPS
        // estimates instead. They are 0 when not applicable, and -1 while being calculated.
        let onBattery = powerSource[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
        if onBattery, let minutes = powerSource[kIOPSTimeToEmptyKey] as? Int, minutes > 0 {
            info["timeRemaining"] = minutes
        } else {
            info["timeRemaining"] = NSNull()
        }
        if !onBattery, let minutes = powerSource[kIOPSTimeToFullChargeKey] as? Int, minutes > 0 {
            info["timeToFullCharge"] = minutes
        } else {
            info["timeToFullCharge"] = NSNull()
        }

        info["serial"] = props["Serial"] as? String ?? NSNull()
        return info
    }

    // MARK: - Event Watcher

    @objc(_addEventWatcher:) func _addEventWatcher(_ callback: JSFunction) -> Bool {
        guard eventWatcherCallback == nil else {
            AKWarning("hs.power._addEventWatcher: already watching — refusing second subscription")
            return false
        }
        eventWatcherCallback = JSCallback(value: callback, owner: self)

        for (name, event) in HSPowerModule.workspaceEvents {
            let obs = NSWorkspace.shared.notificationCenter.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.fireEvent(event) }
            }
            workspaceObservers.append(obs)
        }

        for (name, event) in HSPowerModule.distributedEvents {
            let obs = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name(name),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.fireEvent(event) }
            }
            distributedObservers.append(obs)
        }

        AKDebug("hs.power._addEventWatcher: started")
        return true
    }

    @objc func _removeEventWatcher() {
        guard eventWatcherCallback != nil else { return }

        for obs in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
        for obs in distributedObservers {
            DistributedNotificationCenter.default().removeObserver(obs)
        }
        workspaceObservers.removeAll()
        distributedObservers.removeAll()
        eventWatcherCallback?.detach(from: self)
        eventWatcherCallback = nil

        AKDebug("hs.power._removeEventWatcher: stopped")
    }

    // MARK: - Battery Watcher

    @objc(_addBatteryWatcher:) func _addBatteryWatcher(_ callback: JSFunction) -> Bool {
        guard batteryWatcherCallback == nil else {
            AKWarning("hs.power._addBatteryWatcher: already watching — refusing second subscription")
            return false
        }
        batteryWatcherCallback = JSCallback(value: callback, owner: self)

        let ptr = unsafe Unmanaged.passRetained(self).toOpaque()
        unsafe batteryContextPointer = ptr

        // The callback fires on the main RunLoop, so MainActor.assumeIsolated is safe.
        // The outer closure captures nothing from the surrounding scope, making it
        // implicitly @convention(c) as required by IOPSNotificationCreateRunLoopSource.
        let callback: IOPowerSourceCallbackType = { context in
            guard let ctx = unsafe context else { return }
            let module = unsafe Unmanaged<HSPowerModule>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated {
                _ = module.batteryWatcherCallback?.call(withArguments: [HSPowerEvent.change.rawValue])
            }
        }
        let source = unsafe IOPSNotificationCreateRunLoopSource(callback, ptr)?.takeRetainedValue()

        guard let source else {
            AKError("hs.power._addBatteryWatcher: IOPSNotificationCreateRunLoopSource failed")
            unsafe Unmanaged<HSPowerModule>.fromOpaque(ptr).release()
            unsafe batteryContextPointer = nil
            batteryWatcherCallback?.detach(from: self)
            batteryWatcherCallback = nil
            return false
        }

        batteryRunLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        AKDebug("hs.power._addBatteryWatcher: started")
        return true
    }

    @objc func _removeBatteryWatcher() {
        guard batteryWatcherCallback != nil else { return }

        if let source = batteryRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            batteryRunLoopSource = nil
        }
        if let ptr = unsafe batteryContextPointer {
            unsafe Unmanaged<HSPowerModule>.fromOpaque(ptr).release()
            unsafe batteryContextPointer = nil
        }
        batteryWatcherCallback?.detach(from: self)
        batteryWatcherCallback = nil

        AKDebug("hs.power._removeBatteryWatcher: stopped")
    }

    // MARK: - Private Helpers

    /// Reads a battery capacity value (in mAh) from the `IOPMPowerSource` registry entry.
    ///
    /// macOS 27.2 only publishes `AppleRawCurrentCapacity`, `AppleRawMaxCapacity` and
    /// `DesignCapacity` inside the entry's `BatteryData` dictionary (#611), so fall back to that
    /// when they aren't at the top level of the entry.
    /// The fallback is limited to these keys: some other `BatteryData` keys share a name with
    /// a top-level key but have a different type (e.g. `FullyCharged`).
    nonisolated static func batteryCapacity(_ key: String, in props: [String: Any]) -> Int? {
        if let value = props[key] as? Int { return value }
        return (props["BatteryData"] as? [String: Any])?[key] as? Int
    }

    private func batteryRegistryProperties() -> [String: Any]? {
        let service = unsafe IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("IOPMPowerSource")
        )
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }

        var propsRef: Unmanaged<CFMutableDictionary>?
        guard unsafe IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == kIOReturnSuccess,
              let props = unsafe propsRef?.takeRetainedValue() as? [String: Any] else { return nil }
        return props
    }

    /// The IOPS description of the built-in battery. The list can also include UPSes.
    private func internalBatteryDescription(from blob: CFTypeRef) -> [String: Any]? {
        guard let sources = unsafe IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as [CFTypeRef]? else {
            return nil
        }
        return sources.lazy
            .compactMap { unsafe IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any] }
            .first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }
    }

    private func resolvePowerSource() -> String {
        guard let blob = unsafe IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return "unknown" }
        return resolvePowerSource(from: blob)
    }

    private func resolvePowerSource(from blob: CFTypeRef) -> String {
        guard let str = unsafe IOPSGetProvidingPowerSourceType(blob)?.takeUnretainedValue() as String? else {
            return "unknown"
        }
        switch str {
        case "AC Power":      return "ac"
        case "Battery Power": return "battery"
        case "UPS Power":     return "ups"
        default:              return "unknown"
        }
    }

    private func fireEvent(_ event: HSPowerEvent) {
        _ = eventWatcherCallback?.call(withArguments: [event.rawValue])
    }
}
