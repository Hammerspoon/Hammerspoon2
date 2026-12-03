//
//  RunningApplicationsMonitorTests.swift
//  Hammerspoon 2Tests
//

import Testing
import AppKit
@testable import Hammerspoon_2

/// Tests for the process-wide monitor of application launches, terminations and activation
/// policy changes. The monitor is shared with every other suite running at the same time, so
/// assertions only look at the events of the copies of the test app these tests launch.
@Suite("RunningApplicationsMonitor tests", .serialized)
@MainActor
struct RunningApplicationsMonitorTests {
    private let monitor = RunningApplicationsMonitor.shared

    /// A short description of each event, as "kind:policy"
    private final class Recorder {
        var events: [String] = []

        func record(_ event: RunningApplicationsMonitor.Event, pid: pid_t) {
            guard event.application.processIdentifier == pid else { return }
            let kind = switch event.kind {
            case .willLaunch: "willLaunch"
            case .didLaunch: "didLaunch"
            case .didChangeActivationPolicy(let previous): "didChangeActivationPolicy(from \(previous.rawValue))"
            case .didTerminate: "didTerminate"
            }
            events.append("\(kind):\(event.activationPolicy.rawValue)")
        }
    }

    private func waitUntil(_ condition: () -> Bool) async throws -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while !condition(), Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    @Test("an agent's launch, change of activation policy and termination are reported")
    func testAgentLifecycle() async throws {
        let recorder = Recorder()
        var pid: pid_t = 0
        let subscription = monitor.subscribe { recorder.record($0, pid: pid) }
        defer { subscription.cancel() }

        // The pid is only known once launched; events delivered before then are matched against
        // it afterwards, so record everything for the bundle ID first
        var launchEvents: [RunningApplicationsMonitor.Event] = []
        let launchSubscription = monitor.subscribe { event in
            if event.application.bundleIdentifier == TestAppControl.agentBundleID { launchEvents.append(event) }
        }
        let agent = try #require(await TestAppControl.launch(detail: "Launched, made regular and quit as an agent", asAgent: true))
        defer { agent.forceTerminate() }
        launchSubscription.cancel()
        pid = agent.processIdentifier
        launchEvents.forEach { recorder.record($0, pid: pid) }

        let accessory = NSApplication.ActivationPolicy.accessory.rawValue
        let regular = NSApplication.ActivationPolicy.regular.rawValue
        // willLaunch only comes when the list changes before the application finishes launching
        #expect(recorder.events.last == "didLaunch:\(accessory)")
        #expect(recorder.events.dropLast().allSatisfy { $0 == "willLaunch:\(accessory)" })
        #expect(recorder.events.count <= 2)

        TestAppControl.setActivationPolicy(.regular, in: pid)
        #expect(try await waitUntil { recorder.events.contains { $0.hasPrefix("didChangeActivationPolicy") } })
        #expect(recorder.events.last == "didChangeActivationPolicy(from \(accessory)):\(regular)")

        agent.terminate()
        #expect(try await waitUntil { recorder.events.contains { $0.hasPrefix("didTerminate") } })
        #expect(recorder.events.last == "didTerminate:\(regular)")
    }

    /// A handler can cause another event, e.g. through a nested run loop in which the list of
    /// applications changes; every client must still hear of the events in order
    @Test("an event raised while one is being delivered reaches every client after it")
    func testNestedEventsStayInOrder() throws {
        // Only delivery is simulated, with a real background-only process: no client acts on
        // the launch of one, so this disturbs no other suite
        let background = try #require(NSWorkspace.shared.runningApplications.first { $0.activationPolicy == .prohibited && !$0.isTerminated })
        let first = RunningApplicationsMonitor.Event(kind: .willLaunch, application: background, activationPolicy: .prohibited)
        let second = RunningApplicationsMonitor.Event(kind: .didLaunch, application: background, activationPolicy: .prohibited)
        var seen: [String] = []
        func name(_ event: RunningApplicationsMonitor.Event) -> String { event.kind == .willLaunch ? "first" : "second" }

        let a = monitor.subscribe { [monitor] event in
            guard event.application == background else { return }
            seen.append("a:\(name(event))")
            if event.kind == .willLaunch { monitor.deliver(second) }
        }
        let b = monitor.subscribe { event in
            guard event.application == background else { return }
            seen.append("b:\(name(event))")
        }
        defer {
            a.cancel()
            b.cancel()
        }

        monitor.deliver(first)
        #expect(seen.filter { $0.hasSuffix("first") }.count == 2)
        #expect(seen.firstIndex { $0.hasSuffix("second") } == 2)
        #expect(seen.count == 4)
    }

    @Test("a cancelled or released subscription receives nothing")
    func testCancelledSubscription() throws {
        // Only delivery is simulated, with a real background-only process: no client acts on
        // the launch of one, so this disturbs no other suite
        let background = try #require(NSWorkspace.shared.runningApplications.first { $0.activationPolicy == .prohibited && !$0.isTerminated })
        let event = RunningApplicationsMonitor.Event(kind: .willLaunch, application: background, activationPolicy: .prohibited)
        var cancelledCount = 0
        var releasedCount = 0
        var keptCount = 0

        let cancelled = monitor.subscribe { _ in cancelledCount += 1 }
        var released: RunningApplicationsMonitor.Subscription? = monitor.subscribe { _ in releasedCount += 1 }
        let kept = monitor.subscribe { _ in keptCount += 1 }
        defer { kept.cancel() }
        #expect(monitor.isWatching)
        #expect(released != nil)

        cancelled.cancel()
        released = nil
        monitor.deliver(event)
        #expect(cancelledCount == 0)
        #expect(releasedCount == 0)
        #expect(keptCount == 1)
    }
}
