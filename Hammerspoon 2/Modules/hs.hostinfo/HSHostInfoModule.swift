//
//  HSHostInfoModule.swift
//  Hammerspoon 2
//

import AppKit
import Foundation
import JavaScriptCore

// MARK: - Declare our JavaScript API

/// Information about this Mac's hardware and how busy it is (CPU and memory usage, load
/// average, swap and memory pressure), how long since someone last used it, and whether it is
/// in light or dark mode.
///
/// Every reading is a single cheap system call, so to monitor something over time, read it from
/// an `hs.timer`. The exception is CPU usage, which macOS only reports as running totals: a
/// percentage needs two readings some time apart, so `cpuUsage()` and `cpuCoreUsage()` return
/// Promises that resolve after the interval you choose.
///
/// ```js
/// hs.timer.every(5, async () => {
///     const cpu = await hs.hostinfo.cpuUsage(1)
///     const mem = hs.hostinfo.memoryUsage()
///     console.log(`CPU ${cpu.active.toFixed(0)}%, app memory ${(mem.appMemory / 2 ** 30).toFixed(1)} GiB`)
/// })
/// ```
///
/// - Typedef HSCPUUsage: How a CPU's time was spent over a sampling interval, as percentages
///   - user: {number} Time spent running user processes
///   - system: {number} Time spent in the kernel
///   - nice: {number} Time spent running low-priority (niced) user processes
///   - idle: {number} Time spent idle
///   - active: {number} Time spent doing anything (`user + system + nice`, or `100 - idle`)
@objc protocol HSHostInfoModuleAPI: JSExport {
    /// The number of logical CPU cores available on this Mac
    /// - Example:
    /// ```js
    /// console.log(hs.hostinfo.cpuCount)
    /// ```
    @objc var cpuCount: Int { get }

    /// The amount of physical RAM installed on this Mac, in whole gigabytes. `memoryUsage().total`
    /// gives the exact amount in bytes.
    /// - Example:
    /// ```js
    /// console.log(hs.hostinfo.ramAmount)
    /// ```
    @objc var ramAmount: Int { get }

    /// Measures how busy the CPU is, across all of its cores, over an interval.
    ///
    /// macOS only reports how much CPU time has been spent since the Mac started, so this takes
    /// one reading now and another after `seconds`, and reports how the time in between was
    /// spent. Nothing blocks while it waits. Shorter intervals react faster but are noisier.
    /// - Parameter seconds?: How long to measure for, in seconds, up to an hour (3600). Defaults to 1.
    /// - Returns: {Promise<HSCPUUsage>} A Promise that resolves with the CPU usage over the interval, or rejects with an `EINVALIDARG` error if `seconds` isn't a positive number no larger than 3600
    /// - Example:
    /// ```js
    /// const cpu = await hs.hostinfo.cpuUsage(0.5)
    /// console.log(`CPU is ${cpu.active.toFixed(0)}% busy`)
    /// ```
    @objc func cpuUsage(_ seconds: Double) -> JSPromise?

    /// Measures how busy each CPU core is over an interval. See `cpuUsage()` for how the
    /// measurement works.
    /// - Parameter seconds?: How long to measure for, in seconds, up to an hour (3600). Defaults to 1.
    /// - Returns: {Promise<HSCPUUsage[]>} A Promise that resolves with one entry per core, in the order macOS numbers them, or rejects with an `EINVALIDARG` error if `seconds` isn't a positive number no larger than 3600
    /// - Example:
    /// ```js
    /// const cores = await hs.hostinfo.cpuCoreUsage()
    /// cores.forEach((core, i) => console.log(`Core ${i}: ${core.active.toFixed(0)}%`))
    /// ```
    @objc func cpuCoreUsage(_ seconds: Double) -> JSPromise?

    /// How physical memory is being used right now, in bytes.
    ///
    /// The fields match the kernel's accounting (what `vm_stat` prints, converted from pages to
    /// bytes). Little memory is ever "free" on macOS, since the system keeps recently used files
    /// in memory until something else needs it, so `appMemory` is usually the most useful figure.
    /// Activity Monitor's "Memory Used" is `appMemory + wired + compressed`.
    /// - Returns: How memory is being used, or `null` if macOS wouldn't say
    ///   - total: {number} The physical memory installed
    ///   - free: {number} Memory not being used for anything
    ///   - active: {number} Memory in use that has been used recently
    ///   - inactive: {number} Memory in use that hasn't been used recently, and can be reclaimed
    ///   - speculative: {number} Memory holding data read ahead of time, in case it's needed
    ///   - wired: {number} Memory the kernel has locked in place, which can't be compressed or swapped out
    ///   - purgeable: {number} Memory apps have marked as safe for the system to discard
    ///   - compressed: {number} Memory used to hold compressed data (Activity Monitor's "Compressed")
    ///   - appMemory: {number} Memory used by apps and processes (Activity Monitor's "App Memory")
    ///   - cachedFiles: {number} Memory holding file contents that can be dropped if needed (Activity Monitor's "Cached Files")
    /// - Example:
    /// ```js
    /// const mem = hs.hostinfo.memoryUsage()
    /// const used = mem.appMemory + mem.wired + mem.compressed
    /// console.log(`${(used / mem.total * 100).toFixed(0)}% of memory used`)
    /// ```
    @objc func memoryUsage() -> [String: Any]?

    /// How much swap space is in use, in bytes. macOS grows and shrinks the swap space as it
    /// needs to, so `total` changes over time and is 0 when nothing is swapped out.
    /// - Returns: Swap usage, or `null` if macOS wouldn't say
    ///   - total: {number} The size of the swap space
    ///   - used: {number} How much of it is in use
    ///   - available: {number} How much of it is not in use
    /// - Example:
    /// ```js
    /// const swap = hs.hostinfo.swapUsage()
    /// console.log(`${(swap.used / 2 ** 20).toFixed(0)} MiB of swap in use`)
    /// ```
    @objc func swapUsage() -> [String: Any]?

    /// The system load average: the average number of processes running or waiting to run, over
    /// the last 1, 5 and 15 minutes.
    /// - Returns: {number[] | null} The 1, 5 and 15 minute load averages, or `null` if macOS wouldn't say
    /// - Example:
    /// ```js
    /// const [one, five, fifteen] = hs.hostinfo.loadAverage()
    /// console.log(`Load: ${one.toFixed(2)} ${five.toFixed(2)} ${fifteen.toFixed(2)}`)
    /// ```
    @objc func loadAverage() -> [Double]?

    /// How long it has been since the last keyboard, mouse, trackpad or other input, in seconds.
    ///
    /// This is the same measure macOS uses to decide when to dim the display or start the screen
    /// saver. Input that apps synthesize (including `hs.eventtap`'s) counts as input too.
    /// - Returns: {number | null} Seconds since the last input, with a fractional part, or `null` if macOS wouldn't say
    /// - Example:
    /// ```js
    /// hs.timer.every(15, () => {
    ///     if (hs.hostinfo.idleTime() > 300) {
    ///         console.log("Nobody has touched this Mac for five minutes")
    ///     }
    /// })
    /// ```
    @objc func idleTime() -> NSNumber?

    /// How short of memory the system is right now, as macOS judges it. This is the same
    /// measure as the graph in Activity Monitor's Memory tab. To be told when it changes, use
    /// `on("memoryPressure", ...)`.
    /// - Returns: {"normal" | "warning" | "critical" | null} The memory pressure level, or `null` if macOS wouldn't say
    /// - Example:
    /// ```js
    /// if (hs.hostinfo.memoryPressure() !== "normal") {
    ///     console.log("The system is short of memory")
    /// }
    /// ```
    @objc func memoryPressure() -> String?

    /// Whether macOS is using its light or dark appearance right now. When the appearance is set
    /// to Auto, this is the one currently in use. To be told when it changes, use
    /// `on("interfaceStyle", ...)`.
    /// - Returns: {"light" | "dark"} The current interface style
    /// - Example:
    /// ```js
    /// if (hs.hostinfo.interfaceStyle() === "dark") {
    ///     console.log("Dark mode is on")
    /// }
    /// ```
    @objc func interfaceStyle() -> String

    // NOTE: Private API consumed only by hs.hostinfo.js
    /// SKIP_DOCS
    @objc(_addWatcher::) func _addWatcher(_ event: String, _ callback: JSFunction) -> Bool
    /// SKIP_DOCS
    @objc func _removeWatcher(_ event: String)
    /// SKIP_DOCS
    @objc var _watcherEmitter: JSFunction? { get set }

    /// The event names `on()`/`once()` accept - see HSHostInfoEvent
    /// SKIP_DOCS
    @objc var _eventNames: [String] { get }

    // Set by hs.hostinfo.js. Must be pre-declared properties, or JSC drops them on GC (issue #185).
    /// SKIP_DOCS
    @objc var on: JSFunction? { get set }
    /// SKIP_DOCS
    @objc var off: JSFunction? { get set }
    /// SKIP_DOCS
    @objc var once: JSFunction? { get set }
}

/// Events emitted by hs.hostinfo's watchers. Each has its own native watcher.
nonisolated enum HSHostInfoEvent: String, HSEventName {
    case memoryPressure // The system's memory pressure level changed
    case interfaceStyle // macOS switched between its light and dark appearance
}

/// The interface styles hs.hostinfo reports
nonisolated enum HSInterfaceStyle: String {
    case light
    case dark

    init(appearance: NSAppearance) {
        // bestMatch folds the high contrast and vibrant variants into plain light or dark
        self = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
    }
}

/// The memory pressure levels hs.hostinfo reports
nonisolated enum HSMemoryPressureLevel: String {
    case normal
    case warning
    case critical

    /// - Parameter sysctlLevel: The value of `kern.memorystatus_vm_pressure_level`
    init?(sysctlLevel: Int32) {
        switch sysctlLevel {
        case 1: self = .normal
        case 2: self = .warning
        case 4: self = .critical
        default: return nil
        }
    }

    init(dispatchEvent: DispatchSource.MemoryPressureEvent) {
        if dispatchEvent.contains(.critical) {
            self = .critical
        } else if dispatchEvent.contains(.warning) {
            self = .warning
        } else {
            self = .normal
        }
    }
}

// MARK: - Implementation

@_documentation(visibility: private)
@MainActor
@objc class HSHostInfoModule: NSObject, HSModuleAPI, HSHostInfoModuleAPI {
    var moduleName = "hs.hostinfo"
    let engineID: UUID

    @objc var _watcherEmitter: JSFunction?
    @objc var _eventNames: [String] { HSHostInfoEvent.allNames }
    @objc var on: JSFunction?
    @objc var off: JSFunction?
    @objc var once: JSFunction?
    private var watcherCallbacks: [HSHostInfoEvent: JSCallback] = [:]
    private var pressureSource: (any DispatchSourceMemoryPressure)?
    private var appearanceObservation: NSKeyValueObservation?
    /// The style last delivered to `interfaceStyle` listeners, so they only hear about real
    /// changes, not about appearance changes that keep the same style (e.g. Increase Contrast)
    private var lastInterfaceStyle: HSInterfaceStyle?

    /// The longest CPU measurement interval allowed, in seconds
    private static let maximumInterval: Double = 3600

    /// CPU measurements waiting for their second reading, cancelled by `shutdown()`
    private var measurements: [UUID: Task<Void, Never>] = [:]

    // MARK: - Module lifecycle

    required init(engineID: UUID) {
        self.engineID = engineID
        super.init()
        AKGarbage("Init of \(moduleName): \(engineID)")
    }

    func shutdown() {
        for measurement in measurements.values {
            measurement.cancel()
        }
        measurements.removeAll()
        for event in HSHostInfoEvent.allCases {
            _removeWatcher(event.rawValue)
        }
        _watcherEmitter = nil
        on = nil
        off = nil
        once = nil
    }

    isolated deinit {
        AKGarbage("Deinit of \(moduleName): \(engineID)")
    }

    @objc func toString() -> String {
        "<\(moduleName)>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    // MARK: - Static hardware information

    @objc var cpuCount: Int { ProcessInfo.processInfo.processorCount }
    @objc var ramAmount: Int { Int(ProcessInfo.processInfo.physicalMemory / 1024 / 1024 / 1024) }

    // MARK: - CPU usage

    @objc func cpuUsage(_ seconds: Double) -> JSPromise? {
        measureCPU(caller: "cpuUsage", sample: HostStatistics.cpuTicks) { start, end in
            end.usage(since: start)
        }
    }

    @objc func cpuCoreUsage(_ seconds: Double) -> JSPromise? {
        measureCPU(caller: "cpuCoreUsage", sample: HostStatistics.coreTicks) { start, end in
            // The core count never changes while the Mac is running, but don't trust that blindly
            zip(start, end).map { $1.usage(since: $0) }
        }
    }

    /// Takes a CPU sample now and another after the interval the caller asked for, then resolves
    /// the returned Promise with the two compared.
    private func measureCPU<Sample>(caller: String,
                                    sample: @escaping () -> Sample?,
                                    compare: @escaping (Sample, Sample) -> Any) -> JSPromise? {
        guard let context = JSContext.current() else { return nil }

        // The interval is read from the arguments the call was made with, since JSExport turns a
        // missing number into NaN and a non-number into whatever it coerces to
        let arguments = JSContext.currentArguments() as? [JSValue] ?? []
        let interval: Double
        if let argument = arguments.first, !argument.isUndefined {
            // Capped, because Duration traps on a number of seconds too large to represent
            guard argument.isNumber, argument.toDouble() > 0, argument.toDouble() <= Self.maximumInterval else {
                return rejectedPromise(in: context, code: "EINVALIDARG",
                                       message: "hs.hostinfo.\(caller)(): the interval must be a positive number of seconds, no more than \(Int(Self.maximumInterval))")
            }
            interval = argument.toDouble()
        } else {
            interval = 1
        }

        guard let start = sample() else {
            return rejectedPromise(in: context, code: "EUNAVAILABLE",
                                   message: "hs.hostinfo.\(caller)(): macOS didn't report CPU usage")
        }

        return wrapAsyncInJSPromise(in: context) { [weak self] holder in
            guard let self else { return }
            let id = UUID()
            measurements[id] = Task { @MainActor [weak self] in
                defer { self?.measurements[id] = nil }
                do {
                    try await Task.sleep(for: .seconds(interval))
                } catch {
                    // Cancelled by shutdown(): the JSContext is going away, so there's nobody to tell
                    return
                }
                guard let end = sample() else {
                    holder.rejectWith(code: "EUNAVAILABLE", message: "hs.hostinfo.\(caller)(): macOS didn't report CPU usage")
                    return
                }
                holder.resolveWith(compare(start, end))
            }
        }
    }

    private func rejectedPromise(in context: JSContext, code: String, message: String) -> JSPromise? {
        wrapAsyncInJSPromise(in: context) { holder in
            holder.rejectWith(code: code, message: message)
        }
    }

    // MARK: - Memory, swap and load

    @objc func memoryUsage() -> [String: Any]? {
        HostStatistics.memoryUsage()
    }

    @objc func swapUsage() -> [String: Any]? {
        HostStatistics.swapUsage()
    }

    @objc func loadAverage() -> [Double]? {
        HostStatistics.loadAverage()
    }

    @objc func idleTime() -> NSNumber? {
        HostStatistics.idleTime().map { NSNumber(value: $0) }
    }

    @objc func memoryPressure() -> String? {
        guard let level = HostStatistics.memoryPressureLevel() else { return nil }
        guard let pressure = HSMemoryPressureLevel(sysctlLevel: level) else {
            AKWarning("hs.hostinfo.memoryPressure(): unknown memory pressure level \(level)")
            return nil
        }
        return pressure.rawValue
    }

    // MARK: - Interface style

    @objc func interfaceStyle() -> String {
        HSInterfaceStyle(appearance: NSApplication.shared.effectiveAppearance).rawValue
    }

    // MARK: - Watchers

    @objc(_addWatcher::) func _addWatcher(_ eventName: String, _ callback: JSFunction) -> Bool {
        guard let event = HSHostInfoEvent(rawValue: eventName) else {
            AKError("hs.hostinfo._addWatcher: unknown event '\(eventName)'")
            return false
        }
        guard watcherCallbacks[event] == nil else {
            AKWarning("hs.hostinfo._addWatcher: already watching '\(eventName)' — refusing second subscription")
            return false
        }

        switch event {
        case .memoryPressure:
            let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
            source.setEventHandler { [weak self, weak source] in
                guard let source else { return }
                let level = HSMemoryPressureLevel(dispatchEvent: source.data)
                MainActor.assumeIsolated {
                    self?.deliverMemoryPressure(level)
                }
            }
            source.activate()
            pressureSource = source
        case .interfaceStyle:
            lastInterfaceStyle = HSInterfaceStyle(appearance: NSApplication.shared.effectiveAppearance)
            // effectiveAppearance is KVO-compliant, and changes on the main thread
            appearanceObservation = NSApplication.shared.observe(\.effectiveAppearance, options: [.new]) { [weak self] app, _ in
                MainActor.assumeIsolated {
                    self?.deliverInterfaceStyle(HSInterfaceStyle(appearance: app.effectiveAppearance))
                }
            }
        }
        watcherCallbacks[event] = JSCallback(value: callback, owner: self)
        AKDebug("hs.hostinfo._addWatcher: started watching '\(eventName)'")
        return true
    }

    @objc func _removeWatcher(_ eventName: String) {
        guard let event = HSHostInfoEvent(rawValue: eventName),
              let callback = watcherCallbacks.removeValue(forKey: event) else { return }
        switch event {
        case .memoryPressure:
            pressureSource?.cancel()
            pressureSource = nil
        case .interfaceStyle:
            appearanceObservation?.invalidate()
            appearanceObservation = nil
            lastInterfaceStyle = nil
        }
        callback.detach(from: self)
        AKDebug("hs.hostinfo._removeWatcher: stopped watching '\(eventName)'")
    }

    /// Whether the native watcher for `event` is running
    func isWatching(_ event: HSHostInfoEvent) -> Bool {
        watcherCallbacks[event] != nil
    }

    /// Tells the watcher's listeners that the memory pressure level has changed
    func deliverMemoryPressure(_ level: HSMemoryPressureLevel) {
        _ = watcherCallbacks[.memoryPressure]?.call(withArguments: [HSHostInfoEvent.memoryPressure.rawValue, level.rawValue])
    }

    /// Tells the watcher's listeners that the interface style has changed, if it really has
    func deliverInterfaceStyle(_ style: HSInterfaceStyle) {
        guard let callback = watcherCallbacks[.interfaceStyle], style != lastInterfaceStyle else { return }
        lastInterfaceStyle = style
        _ = callback.call(withArguments: [HSHostInfoEvent.interfaceStyle.rawValue, style.rawValue])
    }
}
