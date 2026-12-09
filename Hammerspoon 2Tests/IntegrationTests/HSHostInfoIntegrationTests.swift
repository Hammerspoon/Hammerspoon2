//
//  HSHostInfoIntegrationTests.swift
//  Hammerspoon 2Tests
//

import AppKit
import Foundation
import JavaScriptCore
import Testing
@testable import Hammerspoon_2

@Suite("hs.hostinfo tests")
@MainActor
struct HSHostInfoIntegrationTests {
    private func makeHarness() -> (JSTestHarness, HSHostInfoModule) {
        let harness = JSTestHarness()
        let module = HSHostInfoModule(engineID: UUID())
        harness.loadModule(module, as: "hostinfo")
        return (harness, module)
    }

    /// Waits for the JS global `name` to be set to something other than null/undefined
    private func waitForGlobal(_ name: String, in harness: JSTestHarness, timeout: TimeInterval = 5) async -> Bool {
        await harness.waitForAsync(timeout: timeout) {
            guard let value = harness.evalValue(name) else { return false }
            return !value.isNull && !value.isUndefined
        }
    }

    // MARK: - Static information

    @Test("cpuCount and ramAmount match ProcessInfo")
    func staticInformation() {
        let (harness, _) = makeHarness()
        harness.expectEqual("hs.hostinfo.cpuCount", ProcessInfo.processInfo.processorCount)
        harness.expectEqual("hs.hostinfo.ramAmount", Int(ProcessInfo.processInfo.physicalMemory / 1024 / 1024 / 1024))
    }

    // MARK: - Memory, swap, load and pressure

    @Test("memoryUsage() reports every field in bytes")
    func memoryUsage() {
        let (harness, _) = makeHarness()
        harness.eval("var mem = hs.hostinfo.memoryUsage()")
        harness.expectEqual("mem.total", Int(ProcessInfo.processInfo.physicalMemory))
        for field in ["free", "active", "inactive", "speculative", "wired", "purgeable", "compressed", "appMemory", "cachedFiles"] {
            harness.expectTrue("typeof mem.\(field) === 'number' && mem.\(field) >= 0 && mem.\(field) <= mem.total")
        }
        // Byte counts are whole multiples of the page size, not page counts
        harness.expectTrue("mem.wired > 0 && mem.wired % \(getpagesize()) === 0")
        harness.expectTrue("mem.appMemory + mem.wired + mem.compressed <= mem.total")
    }

    @Test("swapUsage() reports total, used and available")
    func swapUsage() {
        let (harness, _) = makeHarness()
        harness.eval("var swap = hs.hostinfo.swapUsage()")
        harness.expectTrue("swap.total >= 0 && swap.used >= 0 && swap.available >= 0")
        harness.expectTrue("swap.used + swap.available === swap.total")
    }

    @Test("loadAverage() returns three non-negative numbers")
    func loadAverage() {
        let (harness, _) = makeHarness()
        harness.expectTrue("hs.hostinfo.loadAverage().length === 3")
        harness.expectTrue("hs.hostinfo.loadAverage().every(n => typeof n === 'number' && n >= 0)")
    }

    @Test("memoryPressure() returns a known level")
    func memoryPressure() {
        let (harness, _) = makeHarness()
        harness.expectTrue("['normal', 'warning', 'critical'].includes(hs.hostinfo.memoryPressure())")
    }

    @Test("kernel and dispatch pressure levels map to names", arguments: [
        (Int32(1), "normal"), (Int32(2), "warning"), (Int32(4), "critical"),
    ])
    func pressureLevelMapping(level: Int32, name: String) {
        #expect(HSMemoryPressureLevel(sysctlLevel: level)?.rawValue == name)
    }

    @Test("an unknown kernel pressure level isn't mapped")
    func unknownPressureLevel() {
        #expect(HSMemoryPressureLevel(sysctlLevel: 3) == nil)
    }

    @Test("dispatch pressure events map to the most severe level")
    func dispatchPressureMapping() {
        #expect(HSMemoryPressureLevel(dispatchEvent: .normal) == .normal)
        #expect(HSMemoryPressureLevel(dispatchEvent: .warning) == .warning)
        #expect(HSMemoryPressureLevel(dispatchEvent: [.warning, .critical]) == .critical)
    }

    // MARK: - Idle time

    @Test("idleTime() returns a non-negative number of seconds that counts up while there's no input")
    func idleTimeCountsUp() async throws {
        let (harness, _) = makeHarness()
        harness.expectTrue("typeof hs.hostinfo.idleTime() === 'number' && hs.hostinfo.idleTime() >= 0")
        // Fractional seconds, not the whole seconds Hammerspoon 1 returned. The value has
        // nanosecond resolution, so a reading that lands exactly on a whole second is vanishingly
        // rare, but a few more readings rule it out.
        let fractional = await harness.waitForAsync(timeout: 1) {
            guard let seconds = harness.evalDouble("hs.hostinfo.idleTime()") else { return false }
            return seconds != seconds.rounded()
        }
        #expect(fractional, "idleTime() should have a fractional part")

        // And it keeps counting, rather than being a stale value: two readings a little apart
        // differ (input arriving in between resets it, which also changes it)
        let first = try #require(harness.evalDouble("hs.hostinfo.idleTime()"))
        try await Task.sleep(for: .milliseconds(200))
        let second = try #require(harness.evalDouble("hs.hostinfo.idleTime()"))
        #expect(second != first)
    }

    @Test("idleTime() drops back to zero when input arrives",
          .enabled(if: CGPreflightPostEventAccess(), "Posting events needs the PostEvent permission"))
    func idleTimeResetsOnInput() async throws {
        let (harness, _) = makeHarness()

        // Let the Mac go idle for a moment first, so there's a drop to see. Someone using the
        // host Mac may never let it, in which case the reading after the event below is still low.
        let wentIdle = await harness.waitForAsync(timeout: 15) {
            (harness.evalDouble("hs.hostinfo.idleTime()") ?? 0) >= 1.5
        }

        // A mouse move to where the pointer already is, posted at the HID level like real input
        let location = try #require(CGEvent(source: nil)).location
        let move = try #require(CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState),
                                        mouseType: .mouseMoved, mouseCursorPosition: location, mouseButton: .left))
        move.post(tap: .cghidEventTap)

        let reset = await harness.waitForAsync(timeout: 5) {
            (harness.evalDouble("hs.hostinfo.idleTime()") ?? .infinity) < 1
        }
        #expect(reset, "idleTime() should drop below a second after input (it went idle first: \(wentIdle))")
    }

    // MARK: - CPU usage

    @Test("cpuUsage() resolves with percentages that add up to 100")
    func cpuUsage() async throws {
        let (harness, _) = makeHarness()
        harness.eval("var cpu = null; hs.hostinfo.cpuUsage(0.2).then(r => { cpu = r }, e => { cpu = 'error: ' + e.message })")
        try #require(await waitForGlobal("cpu", in: harness))
        harness.expectTrue("typeof cpu === 'object'")
        for field in ["user", "system", "nice", "idle", "active"] {
            harness.expectTrue("cpu.\(field) >= 0 && cpu.\(field) <= 100")
        }
        harness.expectTrue("Math.abs(cpu.user + cpu.system + cpu.nice + cpu.idle - 100) < 0.001")
        harness.expectTrue("Math.abs(cpu.active + cpu.idle - 100) < 0.001")
    }

    @Test("cpuUsage() defaults to a one second interval")
    func cpuUsageDefaultInterval() async throws {
        let (harness, _) = makeHarness()
        harness.eval("var cpu = null; var started = Date.now(); hs.hostinfo.cpuUsage().then(r => { cpu = Date.now() - started })")
        try #require(await waitForGlobal("cpu", in: harness))
        harness.expectTrue("cpu >= 950")
    }

    @Test("cpuCoreUsage() resolves with one entry per core")
    func cpuCoreUsage() async throws {
        let (harness, _) = makeHarness()
        harness.eval("var cores = null; hs.hostinfo.cpuCoreUsage(0.2).then(r => { cores = r }, e => { cores = 'error: ' + e.message })")
        try #require(await waitForGlobal("cores", in: harness))
        harness.expectEqual("cores.length", ProcessInfo.processInfo.processorCount)
        harness.expectTrue("cores.every(c => c.active >= 0 && c.active <= 100 && Math.abs(c.active + c.idle - 100) < 0.001)")
    }

    @Test("cpuUsage() and cpuCoreUsage() reject an interval that isn't a positive number up to an hour",
          arguments: ["0", "-1", "'1'", "NaN", "Infinity", "null", "3600.5", "1e100"])
    func rejectsBadInterval(argument: String) async throws {
        let (harness, _) = makeHarness()
        harness.eval("""
            var codes = null
            Promise.allSettled([hs.hostinfo.cpuUsage(\(argument)), hs.hostinfo.cpuCoreUsage(\(argument))])
                .then(results => { codes = results.map(r => r.status === 'rejected' ? r.reason.code : 'resolved').join(',') })
            """)
        try #require(await waitForGlobal("codes", in: harness, timeout: 2))
        harness.expectEqual("codes", "EINVALIDARG,EINVALIDARG")
    }

    @Test("shutdown() abandons a measurement that hasn't finished")
    func shutdownCancelsMeasurement() async {
        let (harness, module) = makeHarness()
        harness.eval("var settled = false; hs.hostinfo.cpuUsage(0.2).then(() => { settled = true }, () => { settled = true })")
        module.shutdown()
        let settled = await harness.waitForAsync(timeout: 0.6) { harness.evalBool("settled") == true }
        #expect(!settled)
    }

    @Test("usage(since:) handles the 32-bit tick counters wrapping")
    func tickWraparound() {
        let earlier = CPUTicks(user: UInt32.max - 9, system: UInt32.max, idle: UInt32.max - 29, nice: 0)
        let later = CPUTicks(user: 10, system: 20, idle: 30, nice: 0)
        let usage = later.usage(since: earlier)
        // 20 user + 21 system + 60 idle ticks passed
        #expect(abs((usage["user"] ?? 0) - 20.0 / 101 * 100) < 0.0001)
        #expect(abs((usage["system"] ?? 0) - 21.0 / 101 * 100) < 0.0001)
        #expect(abs((usage["idle"] ?? 0) - 60.0 / 101 * 100) < 0.0001)
    }

    @Test("usage(since:) reports an idle CPU when no ticks passed")
    func noTicksPassed() {
        let ticks = CPUTicks(user: 1, system: 2, idle: 3, nice: 4)
        #expect(ticks.usage(since: ticks)["idle"] == 100)
        #expect(ticks.usage(since: ticks)["active"] == 0)
    }

    // MARK: - Memory pressure events

    @Test("on('memoryPressure') delivers the new level")
    func memoryPressureEvent() {
        let (harness, module) = makeHarness()
        harness.eval("var levels = []; hs.hostinfo.on('memoryPressure', level => levels.push(level))")
        #expect(!harness.hasException)
        module.deliverMemoryPressure(.warning)
        module.deliverMemoryPressure(.normal)
        harness.expectEqual("levels.join(',')", "warning,normal")
    }

    @Test("once('memoryPressure') fires only once")
    func memoryPressureOnce() {
        let (harness, module) = makeHarness()
        harness.eval("var count = 0; hs.hostinfo.once('memoryPressure', () => count++)")
        module.deliverMemoryPressure(.critical)
        module.deliverMemoryPressure(.normal)
        harness.expectEqual("count", 1)
    }

    @Test("off('memoryPressure') stops delivery")
    func memoryPressureOff() {
        let (harness, module) = makeHarness()
        harness.eval("var count = 0; var f = () => count++; hs.hostinfo.on('memoryPressure', f); hs.hostinfo.off('memoryPressure', f)")
        module.deliverMemoryPressure(.warning)
        harness.expectEqual("count", 0)
    }

    // MARK: - Interface style

    @Test("interfaceStyle() matches the app's effective appearance")
    func interfaceStyle() {
        let (harness, _) = makeHarness()
        let expected = HSInterfaceStyle(appearance: NSApplication.shared.effectiveAppearance).rawValue
        harness.expectEqual("hs.hostinfo.interfaceStyle()", expected)
    }

    @Test("appearances map to light or dark", arguments: [
        (NSAppearance.Name.aqua, "light"),
        (.darkAqua, "dark"),
        (.accessibilityHighContrastAqua, "light"),
        (.accessibilityHighContrastDarkAqua, "dark"),
    ])
    func appearanceMapping(name: NSAppearance.Name, style: String) throws {
        let appearance = try #require(NSAppearance(named: name))
        #expect(HSInterfaceStyle(appearance: appearance).rawValue == style)
    }

    @Test("on('interfaceStyle') delivers only real changes of style")
    func interfaceStyleEvent() {
        let (harness, module) = makeHarness()
        harness.eval("var styles = []; hs.hostinfo.on('interfaceStyle', style => styles.push(style))")
        #expect(!harness.hasException)
        let current = HSInterfaceStyle(appearance: NSApplication.shared.effectiveAppearance)
        let other: HSInterfaceStyle = current == .light ? .dark : .light
        module.deliverInterfaceStyle(current)
        module.deliverInterfaceStyle(other)
        module.deliverInterfaceStyle(other)
        module.deliverInterfaceStyle(current)
        harness.expectEqual("styles.join(',')", "\(other.rawValue),\(current.rawValue)")
    }

    // Synchronous, so no other test on the main actor can see the overridden appearance
    @Test("on('interfaceStyle') fires when the app's effective appearance changes")
    func interfaceStyleFromAppearance() {
        let (harness, _) = makeHarness()
        let app = NSApplication.shared
        let originalAppearance = app.appearance
        defer { app.appearance = originalAppearance }

        let current = HSInterfaceStyle(appearance: app.effectiveAppearance)
        let otherName: NSAppearance.Name = current == .light ? .darkAqua : .aqua
        harness.eval("var styles = []; hs.hostinfo.on('interfaceStyle', style => styles.push(style))")
        app.appearance = NSAppearance(named: otherName)
        harness.expectEqual("styles.join(',')", current == .light ? "dark" : "light")
        harness.expectEqual("hs.hostinfo.interfaceStyle()", current == .light ? "dark" : "light")
    }

    @Test("off('interfaceStyle') stops delivery")
    func interfaceStyleOff() {
        let (harness, module) = makeHarness()
        harness.eval("var count = 0; var f = () => count++; hs.hostinfo.on('interfaceStyle', f); hs.hostinfo.off('interfaceStyle', f)")
        module.deliverInterfaceStyle(.dark)
        module.deliverInterfaceStyle(.light)
        harness.expectEqual("count", 0)
    }

    @Test("each event starts and stops only its own native watcher")
    func independentWatchers() {
        let (harness, module) = makeHarness()
        harness.eval("var f = () => {}; hs.hostinfo.on('interfaceStyle', f)")
        #expect(module.isWatching(.interfaceStyle))
        #expect(!module.isWatching(.memoryPressure))

        harness.eval("var g = () => {}; hs.hostinfo.on('memoryPressure', g); hs.hostinfo.off('interfaceStyle', f)")
        #expect(!module.isWatching(.interfaceStyle))
        #expect(module.isWatching(.memoryPressure))

        module.shutdown()
        #expect(!module.isWatching(.memoryPressure))
    }

    @Test("on() throws for an unknown event")
    func unknownEvent() {
        let (harness, _) = makeHarness()
        harness.eval("hs.hostinfo.on('cpuSpike', () => {})")
        harness.expectException()
    }
}
