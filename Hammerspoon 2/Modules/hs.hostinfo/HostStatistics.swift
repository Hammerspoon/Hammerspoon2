//
//  HostStatistics.swift
//  Hammerspoon 2
//

import Darwin
import Foundation
import IOKit

/// Cumulative CPU time, in scheduler ticks, as macOS counts it from boot.
///
/// The kernel keeps these as 32-bit counters, and the whole-machine counter adds up every core,
/// so it wraps after about 2^32 / (100 × cores) seconds (around 35 days on a 14-core Mac).
/// `usage(since:)` subtracts with wrapping arithmetic, which is correct as long as less than one
/// wrap period passes between the two samples.
@_documentation(visibility: private)
nonisolated struct CPUTicks: Equatable, Sendable {
    var user: UInt32
    var system: UInt32
    var idle: UInt32
    var nice: UInt32

    /// The share of time spent in each state between `earlier` and `self`, as percentages that
    /// add up to 100. `active` is everything that isn't idle.
    func usage(since earlier: CPUTicks) -> [String: Double] {
        let user = Double(self.user &- earlier.user)
        let system = Double(self.system &- earlier.system)
        let idle = Double(self.idle &- earlier.idle)
        let nice = Double(self.nice &- earlier.nice)
        let total = user + system + idle + nice
        guard total > 0 else {
            // No ticks at all passed (the interval was shorter than a tick), so there's nothing
            // to divide by. Report an idle CPU rather than NaN.
            return ["user": 0, "system": 0, "nice": 0, "idle": 100, "active": 0]
        }
        return [
            "user": user / total * 100,
            "system": system / total * 100,
            "nice": nice / total * 100,
            "idle": idle / total * 100,
            "active": (user + system + nice) / total * 100,
        ]
    }
}

/// Readings of this Mac's CPU, memory and swap. Each one is a single system call, costing well
/// under 5µs, so there's nothing to cache.
@_documentation(visibility: private)
@MainActor
enum HostStatistics {
    /// The host port. Each `mach_host_self()` call adds a reference to the send right that is
    /// never released, so it's fetched once and kept for the life of the app.
    private static let host = mach_host_self()

    /// The whole machine's CPU ticks, summed over every core.
    static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = unsafe withUnsafeMutablePointer(to: &info) { pointer in
            unsafe pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                unsafe host_statistics(host, HOST_CPU_LOAD_INFO, reboundPointer, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            AKError("hs.hostinfo: host_statistics(HOST_CPU_LOAD_INFO) failed: \(result)")
            return nil
        }
        return CPUTicks(user: info.cpu_ticks.0, system: info.cpu_ticks.1, idle: info.cpu_ticks.2, nice: info.cpu_ticks.3)
    }

    /// Each core's CPU ticks, in the order macOS numbers the cores.
    static func coreTicks() -> [CPUTicks]? {
        var coreCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = unsafe host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &coreCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info = unsafe info else {
            AKError("hs.hostinfo: host_processor_info(PROCESSOR_CPU_LOAD_INFO) failed: \(result)")
            return nil
        }
        defer {
            // host_processor_info hands back memory the caller owns
            let size = vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            _ = unsafe vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        let stride = Int(CPU_STATE_MAX)
        return (0..<Int(coreCount)).map { core in
            let base = core * stride
            func ticks(_ state: Int32) -> UInt32 {
                UInt32(bitPattern: unsafe info[base + Int(state)])
            }
            return CPUTicks(user: ticks(CPU_STATE_USER), system: ticks(CPU_STATE_SYSTEM),
                            idle: ticks(CPU_STATE_IDLE), nice: ticks(CPU_STATE_NICE))
        }
    }

    /// How physical memory is being used, in bytes.
    static func memoryUsage() -> [String: Int]? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = unsafe withUnsafeMutablePointer(to: &stats) { pointer in
            unsafe pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                unsafe host_statistics64(host, HOST_VM_INFO64, reboundPointer, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            AKError("hs.hostinfo: host_statistics64(HOST_VM_INFO64) failed: \(result)")
            return nil
        }

        let pageSize = Int(getpagesize())
        func bytes(_ pages: some BinaryInteger) -> Int { Int(pages) * pageSize }
        return [
            "total": Int(ProcessInfo.processInfo.physicalMemory),
            "free": bytes(stats.free_count),
            "active": bytes(stats.active_count),
            "inactive": bytes(stats.inactive_count),
            "speculative": bytes(stats.speculative_count),
            "wired": bytes(stats.wire_count),
            "purgeable": bytes(stats.purgeable_count),
            "compressed": bytes(stats.compressor_page_count),
            "appMemory": bytes(stats.internal_page_count) - bytes(stats.purgeable_count),
            "cachedFiles": bytes(stats.external_page_count) + bytes(stats.purgeable_count),
        ]
    }

    /// Swap space in use and available, in bytes.
    static func swapUsage() -> [String: Int]? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard unsafe sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else {
            AKError("hs.hostinfo: sysctl vm.swapusage failed: \(String(cString: strerror(errno)))")
            return nil
        }
        return [
            "total": Int(usage.xsu_total),
            "used": Int(usage.xsu_used),
            "available": Int(usage.xsu_avail),
        ]
    }

    /// The 1, 5 and 15 minute load averages.
    static func loadAverage() -> [Double]? {
        var loads = [Double](repeating: 0, count: 3)
        let found = unsafe loads.withUnsafeMutableBufferPointer { unsafe getloadavg($0.baseAddress, 3) }
        guard found == 3 else {
            AKError("hs.hostinfo: getloadavg() returned \(found) values")
            return nil
        }
        return loads
    }

    /// How long it has been since the last keyboard, mouse or other HID input, in seconds.
    ///
    /// This is IOHIDSystem's `HIDIdleTime`, as Hammerspoon 1's `hs.host.idleTime()` and
    /// `ioreg -c IOHIDSystem` read it. Unlike `CGEventSource.secondsSinceLastEventType`, it is
    /// also reset by events that apps post at the session level.
    static func idleTime() -> Double? {
        let service = unsafe IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != IO_OBJECT_NULL else {
            AKError("hs.hostinfo: couldn't find the IOHIDSystem service")
            return nil
        }
        defer { IOObjectRelease(service) }

        guard let property = unsafe IORegistryEntryCreateCFProperty(service, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() else {
            AKError("hs.hostinfo: IOHIDSystem has no HIDIdleTime property")
            return nil
        }
        // HIDIdleTime is in nanoseconds. It has been a number for many years, but was once data.
        let nanoseconds: UInt64
        if let number = property as? NSNumber {
            nanoseconds = number.uint64Value
        } else if let data = property as? Data, data.count == MemoryLayout<UInt64>.size {
            nanoseconds = unsafe data.withUnsafeBytes { unsafe $0.loadUnaligned(as: UInt64.self) }
        } else {
            AKError("hs.hostinfo: HIDIdleTime has an unexpected type: \(property)")
            return nil
        }
        return Double(nanoseconds) / Double(NSEC_PER_SEC)
    }

    /// The kernel's current memory pressure level (`kern.memorystatus_vm_pressure_level`):
    /// 1 for normal, 2 for warning, 4 for critical.
    static func memoryPressureLevel() -> Int32? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard unsafe sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            AKError("hs.hostinfo: sysctl kern.memorystatus_vm_pressure_level failed: \(String(cString: strerror(errno)))")
            return nil
        }
        return level
    }
}
