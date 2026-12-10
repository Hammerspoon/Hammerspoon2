//
//  HSTaskIntegrationTests.swift
//  Hammerspoon 2Tests
//
//  Created by Claude on 10/02/2026.
//

import Testing
import JavaScriptCore
@testable import Hammerspoon_2

/// Integration tests for hs.task module
///
/// These tests verify task creation, process execution, callbacks, and JavaScript enhancements.
/// Tests use real system commands (/bin/echo, /bin/sh, etc.) to verify actual process behavior.
@Suite("hs.task tests", .serialized) struct HSTaskIntegrationTests {

    // MARK: - Test Lifecycle

    init() async {
        // Drain MainActor queue before each test to prevent interference
        await JSTestHarness.drainMainActorQueue()
    }

    // MARK: - Basic Task Creation Tests

    @Test("hs.task.create() creates a task object")
    func testNewTask() {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("""
        var task = hs.task.create('/bin/echo', ['hello']);
        """)

        #expect(harness.evalTypeOf("task") == "object")
        #expect(harness.evalTypeOf("task.start") == "function")
        #expect(harness.evalTypeOf("task.terminate") == "function")
    }

    @Test("hs.task object has all expected methods")
    func testTaskObjectAPI() {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("var t = hs.task.create('/bin/echo', ['test'])")

        // Lifecycle methods
        #expect(harness.evalTypeOf("t.start") == "function")
        #expect(harness.evalTypeOf("t.terminate") == "function")
        #expect(harness.evalTypeOf("t.kill9") == "function")
        #expect(harness.evalTypeOf("t.terminateProcessGroup") == "function")
        #expect(harness.evalTypeOf("t.interrupt") == "function")
        #expect(harness.evalTypeOf("t.pause") == "function")
        #expect(harness.evalTypeOf("t.resume") == "function")
        #expect(harness.evalTypeOf("t.blockUntilExit") == "function")
        #expect(harness.evalTypeOf("t.waitUntilExit") == "function")

        // stdin/stdout methods
        #expect(harness.evalTypeOf("t.sendInput") == "function")
        #expect(harness.evalTypeOf("t.closeInput") == "function")

        // Properties
        #expect(harness.evalTypeOf("t.isRunning") == "boolean")
        #expect(harness.evalTypeOf("t.pid") == "number")

        // State properties (can be null/undefined initially)
        harness.expectTrue("t.terminationStatus == null || typeof t.terminationStatus === 'number'")
        harness.expectTrue("t.terminationReason == null || typeof t.terminationReason === 'string'")
    }

    // MARK: - Task Execution Tests

    @Test("Task executes and fires termination callback")
    func testTaskExecution() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var callbackFired = false
        var receivedExitCode: Int = -999
        harness.registerCallback("taskComplete") { (exitCode: Int) in
            callbackFired = true
            receivedExitCode = exitCode
        }

        harness.eval("""
        var task = hs.task.create('/bin/echo', ['hello'], function(exitCode, reason) {
            taskComplete(exitCode);
        });
        task.start();
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { callbackFired }
        #expect(success, "Task termination callback should fire")
        #expect(receivedExitCode == 0, "Exit code should be 0 for successful task")
    }

    @Test("Task captures stdout via streaming callback")
    func testStdoutStreaming() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var stdoutReceived = false
        var capturedOutput = ""
        harness.registerCallback("onOutput") { (output: String) in
            stdoutReceived = true
            capturedOutput = output
        }

        harness.eval("""
        var task = hs.task.create(
            '/bin/echo',
            ['Hello from stdout'],
            null,
            null,
            function(stream, data) {
                if (stream === 'stdout') {
                    onOutput(data);
                }
            }
        );
        task.start();
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { stdoutReceived }
        #expect(success, "Should receive stdout output")
        #expect(capturedOutput.contains("Hello from stdout"), "Output should contain expected text")
        #expect(await harness.waitForTasksToComplete(), "The task should finish")
    }

    @Test("Task captures stderr via streaming callback")
    func testStderrStreaming() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var stderrReceived = false
        var capturedError = ""
        harness.registerCallback("onError") { (output: String) in
            stderrReceived = true
            capturedError = output
        }

        harness.eval("""
        var task = hs.task.create(
            '/bin/sh',
            ['-c', 'echo "Error message" >&2'],
            null,
            null,
            function(stream, data) {
                if (stream === 'stderr') {
                    onError(data);
                }
            }
        );
        task.start();
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { stderrReceived }
        #expect(success, "Should receive stderr output")
        #expect(capturedError.contains("Error message"), "Error output should contain expected text")
        #expect(await harness.waitForTasksToComplete(), "The task should finish")
    }

    // MARK: - Task State Tests

    @Test("isRunning reflects task state correctly")
    func testIsRunning() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var taskCompleted = false
        harness.registerCallback("onComplete") {
            taskCompleted = true
        }

        // Use an indefinitely-running process so there is no race between
        // "is it running yet?" and "has it already finished?" — we kill it
        // explicitly once we've confirmed it started.
        harness.eval("""
        var task = hs.task.create('/bin/sleep', ['9999'], function() {
            __test_callback('onComplete');
        }, null);
        """)

        // Before starting
        #expect(harness.evalBool("task.isRunning") == false)

        // Start the task
        harness.eval("task.start()")

        // Wait until the process is actually running
        let started = await harness.waitForAsync(timeout: 5.0) {
            harness.evalValue("task.isRunning")?.toBool() ?? false
        }
        #expect(started, "Task should start within 5 seconds")

        // Now kill it explicitly and wait for the completion callback
        harness.eval("task.terminate()")
        let completed = await harness.waitForAsync(timeout: 5.0) { taskCompleted }
        #expect(completed, "Task should complete after terminate()")

        // Should not be running anymore
        let stopped = await harness.waitForAsync(timeout: 5.0) {
            !(harness.evalValue("task.isRunning")?.toBool() ?? true)
        }
        #expect(stopped, "Task should stop within 5 seconds after terminate()")
    }

    // MARK: - Waiting For Exit

    @Test("blockUntilExit() gives up on a task that keeps running, and reports one that finished")
    func testBlockUntilExitTimeout() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("var slow = hs.task.create('/bin/sleep', ['30'], null).start()")
        let start = Date()
        #expect(harness.evalBool("slow.blockUntilExit(0.2)") == false)
        #expect(Date().timeIntervalSince(start) < 5)
        #expect(harness.evalBool("slow.isRunning") == true)
        harness.eval("slow.terminate()")
        #expect(harness.evalBool("slow.blockUntilExit(5)") == true)

        harness.eval("var quick = hs.task.create('/usr/bin/true', [], null).start()")
        #expect(harness.evalBool("quick.blockUntilExit(5)") == true)

        // blockUntilExit blocks the main thread, so the terminations are still to be processed
        #expect(await harness.waitForTasksToComplete())
    }

    @Test("blockUntilExit() with no timeout waits for the task, and its exit status is set when it returns")
    func testBlockUntilExitNoTimeout() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        for timeout in ["", "undefined", "null", "Infinity", "1e300"] {
            harness.eval("var t = hs.task.create('/bin/sh', ['-c', 'sleep 0.3; exit 3'], null).start()")
            let start = Date()
            #expect(harness.evalBool("t.blockUntilExit(\(timeout))") == true, "blockUntilExit(\(timeout))")
            #expect(Date().timeIntervalSince(start) >= 0.25, "blockUntilExit(\(timeout)) should wait for the task")
            // Set by blockUntilExit itself: the termination handler can't have run yet, since it
            // needs the main thread
            #expect(harness.evalValue("t.terminationStatus")?.toInt32() == 3, "blockUntilExit(\(timeout))")
            #expect(harness.evalString("t.terminationReason") == "exit", "blockUntilExit(\(timeout))")
        }
        #expect(!harness.hasException)
        #expect(await harness.waitForTasksToComplete())
    }

    @Test("blockUntilExit() doesn't run other JavaScript while it waits")
    func testBlockUntilExitDoesntReenter() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")
        harness.loadModule(HSTimerModule.self, as: "timer")

        // Process.waitUntilExit() runs the run loop while it waits, which would fire this timer
        // in the middle of the blockUntilExit() call
        harness.eval("var timerRan = false; hs.timer.doAfter(0.1, () => { timerRan = true })")
        harness.eval("var t = hs.task.create('/bin/sleep', ['0.5'], null).start()")
        #expect(harness.evalBool("t.blockUntilExit(); timerRan") == false)
        #expect(await harness.waitForAsync(timeout: 2) { harness.evalBool("timerRan") == true })
        #expect(await harness.waitForTasksToComplete())
    }

    @Test("blockUntilExit() doesn't wait for a task that hasn't started, or for a timeout that isn't a positive number")
    func testBlockUntilExitEdgeCases() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("var idle = hs.task.create('/bin/echo', ['hi'], null)")
        #expect(harness.evalBool("idle.blockUntilExit(5)") == true)
        #expect(harness.evalBool("idle.blockUntilExit()") == true)

        harness.eval("var slow = hs.task.create('/bin/sleep', ['30'], null).start()")
        // JavaScriptCore would convert some of these to positive numbers, but they aren't numbers
        let start = Date()
        for value in ["0", "-1", "NaN", "-Infinity", "true", "'60'", "[60]", "new Number(60)", "{}"] {
            #expect(harness.evalBool("slow.blockUntilExit(\(value))") == false, "blockUntilExit(\(value))")
        }
        #expect(!harness.hasException)
        #expect(Date().timeIntervalSince(start) < 1)

        harness.eval("slow.terminate()")
        #expect(await harness.waitForTasksToComplete())
    }

    @Test("waitUntilExit() resolves to true once the task has exited and its termination callback has been called")
    func testWaitUntilExitResolves() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("""
        var events = [];
        var t = hs.task.create('/bin/sh', ['-c', 'echo hi; exit 2'], () => events.push('callback'), null,
                               () => {}).start();
        // Two waiters, to check both are resolved
        t.waitUntilExit().then(exited => events.push('first ' + exited + ' ' + t.isRunning + ' ' + t.terminationStatus));
        t.waitUntilExit(30).then(exited => events.push('second ' + exited));
        """)

        #expect(await harness.waitForAsync(timeout: 5) { harness.evalValue("events.length")?.toInt32() == 3 })
        #expect(harness.evalString("events.join(',')") == "callback,first true false 2,second true")
        #expect(await harness.waitForTasksToComplete())
    }

    @Test("waitUntilExit() resolves to false when the time runs out, without blocking")
    func testWaitUntilExitTimeout() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("""
        var results = [];
        var slow = hs.task.create('/bin/sleep', ['30'], null).start();
        slow.waitUntilExit(0.2).then(exited => results.push('timed ' + exited));
        slow.waitUntilExit(0).then(exited => results.push('zero ' + exited));
        slow.waitUntilExit('60').then(exited => results.push('string ' + exited));
        slow.waitUntilExit().then(exited => results.push('unlimited ' + exited));
        """)
        // It returned straight away, rather than blocking
        #expect(harness.evalValue("results.length")?.toInt32() == 0)

        #expect(await harness.waitForAsync(timeout: 5) { harness.evalValue("results.length")?.toInt32() == 3 })
        #expect(harness.evalBool("results.includes('timed false')") == true)
        #expect(harness.evalBool("results.includes('zero false')") == true)
        #expect(harness.evalBool("results.includes('string false')") == true)
        #expect(harness.evalBool("slow.isRunning") == true)

        // The one with no timeout is still waiting, until the task exits
        harness.eval("slow.terminate()")
        #expect(await harness.waitForAsync(timeout: 5) { harness.evalValue("results.length")?.toInt32() == 4 })
        #expect(harness.evalString("results[3]") == "unlimited true")
        #expect(await harness.waitForTasksToComplete())
    }

    @Test("waitUntilExit()'s timeout counts from the call, even if the main thread is then busy")
    func testWaitUntilExitTimeoutStartsAtCall() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("""
        var result = null;
        var slow = hs.task.create('/bin/sleep', ['30'], null).start();
        slow.waitUntilExit(0.5).then(exited => { result = exited });
        // Keep the main thread busy for longer than the timeout
        hs.task.create('/bin/sleep', ['1'], null).start().blockUntilExit();
        """)

        // The timeout has already passed, so it resolves as soon as the main thread is free,
        // not 0.5 seconds later
        let start = Date()
        #expect(await harness.waitForAsync(timeout: 5) { harness.evalValue("result")?.isBoolean == true })
        #expect(Date().timeIntervalSince(start) < 0.4)
        #expect(harness.evalBool("result") == false)

        harness.eval("slow.terminate()")
        #expect(await harness.waitForTasksToComplete())
    }

    @Test("waitUntilExit() resolves to true straight away for a task that isn't running")
    func testWaitUntilExitNotRunning() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("""
        var results = [];
        var idle = hs.task.create('/bin/echo', ['hi'], null);
        idle.waitUntilExit().then(exited => results.push('idle ' + exited));
        var missing = hs.task.create('/no/such/command', [], null).start();
        missing.waitUntilExit(5).then(exited => results.push('missing ' + exited));
        """)

        #expect(await harness.waitForAsync(timeout: 5) { harness.evalValue("results.length")?.toInt32() == 2 })
        #expect(harness.evalBool("results.includes('idle true')") == true)
        #expect(harness.evalBool("results.includes('missing true')") == true)

        // Once finished, a new waiter resolves straight away too
        harness.eval("missing.waitUntilExit().then(exited => results.push('finished ' + exited))")
        #expect(await harness.waitForAsync(timeout: 5) { harness.evalValue("results.length")?.toInt32() == 3 })
        #expect(harness.evalString("results[2]") == "finished true")
        #expect(await harness.waitForTasksToComplete())
    }

    @Test("pid returns valid process ID")
    func testPid() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

//        var taskStarted = false
//        harness.registerCallback("onStart") {
//            taskStarted = true
//        }

        harness.eval("""
        var task = hs.task.create('/bin/sleep', ['0.1']);
        """)

        // Before starting, pid should be -1
        harness.expectEqual("task.pid", Int32(-1))

        // Start and capture pid
        harness.eval("""
        task.start();
        var capturedPid = task.pid;
        """)

        // After starting, should have valid pid
        harness.expectTrue("capturedPid > 0")

        // Wait for task to complete
        let finished = await harness.waitForTasksToComplete(timeout: 2.0)
        #expect(finished, "Task should have terminated")
    }

    @Test("terminationStatus returns exit code")
    func testTerminationStatus() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var taskCompleted = false
        harness.registerCallback("onComplete") {
            taskCompleted = true
        }

        harness.eval("""
        var task = hs.task.create('/bin/sh', ['-c', 'exit 42'], function() {
            __test_callback('onComplete');
        });
        """)

        // Before termination (can be null or undefined)
        harness.expectTrue("task.terminationStatus == null")

        // Start and wait
        harness.eval("task.start()")
        let success = await harness.waitForAsync(timeout: 2.0) { taskCompleted }
        #expect(success, "Task should complete")

        // After termination - give extra time for MainActor tasks to complete
        try? await Task.sleep(for: .seconds(0.2))
        harness.expectEqual("task.terminationStatus", 42)
    }

    @Test("terminationReason returns exit for normal termination")
    func testTerminationReason() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var taskCompleted = false
        harness.registerCallback("onComplete") {
            taskCompleted = true
        }

        harness.eval("""
        var task = hs.task.create('/bin/echo', ['test'], function() {
            __test_callback('onComplete');
        });
        task.start();
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { taskCompleted }
        #expect(success, "Task should complete")

        try? await Task.sleep(for: .seconds(0.1))
        harness.expectEqual("task.terminationReason", "exit")
    }

    // MARK: - Signal Control Tests

    @Test("terminate stops a running task")
    func testTerminate() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var taskTerminated = false
        harness.registerCallback("onTerminate") {
            taskTerminated = true
        }

        harness.eval("""
        var task = hs.task.create('/bin/sleep', ['10'], function() {
            __test_callback('onTerminate');
        });
        task.start();
        """)

        try? await Task.sleep(for: .seconds(0.1))
        #expect(harness.evalBool("task.isRunning") == true)

        // Terminate the task
        harness.eval("task.terminate()")

        let success = await harness.waitForAsync(timeout: 2.0) { taskTerminated }
        #expect(success, "Task should terminate")
    }

    @Test("pause and resume control task execution")
    func testPauseResume() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("""
        var outputCount = 0;
        var task = hs.task.create(
            '/bin/sh',
            ['-c', 'for i in 1 2 3 4 5; do echo $i; sleep 1; done'],
            null,
            null,
            function(stream, data) {
                outputCount++;
            }
        );
        task.start();
        """)

        try? await Task.sleep(for: .seconds(0.15))

        // Pause the task
        harness.eval("task.pause()")
        let countWhilePaused = harness.eval("outputCount") as? Int ?? -1

        try? await Task.sleep(for: .seconds(0.25))

        // Count should not increase much while paused
        let countAfterPause = harness.eval("outputCount") as? Int ?? -1
        #expect(countAfterPause <= countWhilePaused + 1, "Output should not increase while paused")

        // Resume the task
        harness.eval("task.resume()")
        try? await Task.sleep(for: .seconds(1.3))

        // Count should increase after resume
        let countAfterResume = harness.eval("outputCount") as? Int ?? -1
        #expect(countAfterResume > countAfterPause, "Output should increase after resume")

        // Cleanup
        harness.eval("if (task.isRunning) task.terminate()")
        // terminate() only signals the process: wait for its termination to be delivered
        #expect(await harness.waitForTasksToComplete(), "The task should finish")
    }

    // MARK: - stdin Tests

    @Test("sendInput writes to task stdin")
    func testSendInput() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var echoReceived = false
        var echoedText = ""
        harness.registerCallback("onEcho") { (output: String) in
            echoReceived = true
            echoedText = output
        }

        harness.eval("""
        var task = hs.task.create(
            '/bin/cat',
            [],
            null,
            null,
            function(stream, data) {
                onEcho(data);
            }
        );
        task.start();
        task.sendInput('Hello stdin\\n');
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { echoReceived }
        #expect(success, "Should receive echoed input")
        #expect(echoedText.contains("Hello stdin"), "Echoed text should match input")

        // Cleanup
        harness.eval("task.closeInput()")
        #expect(await harness.waitForTasksToComplete(), "The task should finish")
    }

    @Test("closeInput closes stdin and signals EOF")
    func testCloseInput() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var taskExited = false
        harness.registerCallback("onExit") {
            taskExited = true
        }

        harness.eval("""
        var task = hs.task.create('/bin/cat', [], function() {
            __test_callback('onExit');
        });
        task.start();
        task.sendInput('test\\n');
        """)

        try? await Task.sleep(for: .seconds(0.1))
        #expect(harness.evalBool("task.isRunning") == true)

        // Close stdin - cat should exit
        harness.eval("task.closeInput()")

        let success = await harness.waitForAsync(timeout: 2.0) { taskExited }
        #expect(success, "Task should exit after stdin closes")
    }

    // MARK: - Environment and Working Directory Tests

    @Test("Task respects custom environment variables")
    func testEnvironmentVariables() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var outputReceived = false
        var capturedOutput = ""
        harness.registerCallback("onOutput") { (output: String) in
            outputReceived = true
            capturedOutput = output
        }

        harness.eval("""
        var task = hs.task.create(
            '/usr/bin/env',
            ['bash', '-c', 'echo $MY_TEST_VAR'],
            null,
            { MY_TEST_VAR: 'CustomValue123' },
            function(stream, data) {
                onOutput(data);
            }
        );
        task.start();
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { outputReceived }
        #expect(success, "Should receive output")
        #expect(capturedOutput.contains("CustomValue123"), "Should see custom environment variable value")
        #expect(await harness.waitForTasksToComplete(), "The task should finish")
    }

    @Test("Task respects custom working directory")
    func testWorkingDirectory() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var outputReceived = false
        var capturedPath = ""
        harness.registerCallback("onOutput") { (output: String) in
            outputReceived = true
            capturedPath = output
        }

        harness.eval("""
        var task = hs.task.create(
            '/bin/pwd',
            [],
            null,
            null,
            function(stream, data) {
                onOutput(data);
            }
        );
        task.workingDirectory = '/private/tmp';
        task.start();
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { outputReceived }
        #expect(success, "Should receive output")
        #expect(capturedPath.trimmingCharacters(in: .whitespacesAndNewlines) == "/private/tmp", "Working directory should be /private/tmp")
        #expect(await harness.waitForTasksToComplete(), "The task should finish")
    }

    @Test("Cannot modify environment after task starts")
    func testEnvironmentImmutableAfterStart() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("""
        var task = hs.task.create('/bin/echo', ['test']);
        task.environment = { TEST: 'before' };
        task.start();
        task.environment = { TEST: 'after' };
        """)

        // Should see a warning but not crash
        // The test just verifies it doesn't crash
        let finished = await harness.waitForTasksToComplete(timeout: 2.0)
        #expect(finished, "Task should have terminated")
    }

    @Test("Cannot modify working directory after task starts")
    func testWorkingDirectoryImmutableAfterStart() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("""
        var task = hs.task.create('/bin/echo', ['test']);
        task.workingDirectory = '/tmp';
        task.start();
        task.workingDirectory = '/var';
        """)

        // Should see a warning but not crash
        let finished = await harness.waitForTasksToComplete(timeout: 2.0)
        #expect(finished, "Task should have terminated")
    }

    // MARK: - JavaScript Enhancement Tests - async/await API

    @Test("hs.task.runAsync() exists as async function")
    func testRunExists() {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        #expect(harness.evalTypeOf("hs.task.runAsync") == "function")
    }

    @Test("hs.task.runAsync() returns Promise with stdout/stderr/exitCode")
    func testRunReturnsPromise() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var promiseResolved = false
        var capturedStdout = ""
        var capturedExitCode: Int = -1
        harness.registerCallback("onResolve") { (stdout: String) in
            promiseResolved = true
            capturedStdout = stdout
        }
        harness.registerCallback("onExitCode") { (exitCode: Int) in
            capturedExitCode = exitCode
        }

        harness.eval("""
        hs.task.runAsync('/bin/echo', ['Hello async']).then(function(result) {
            onResolve(result.stdout);
            onExitCode(result.exitCode);
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { promiseResolved }
        #expect(success, "Promise should resolve")
        #expect(capturedStdout.contains("Hello async"), "Should capture stdout")
        #expect(capturedExitCode == 0, "Exit code should be 0")
    }

    @Test("hs.task.runAsync() rejects on non-zero exit code")
    func testRunRejectsOnFailure() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var promiseRejected = false
        var capturedExitCode: Int = -1
        harness.registerCallback("onReject") { (exitCode: Int) in
            promiseRejected = true
            capturedExitCode = exitCode
        }

        harness.eval("""
        hs.task.runAsync('/bin/sh', ['-c', 'exit 5']).catch(function(error) {
            onReject(error.exitCode);
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { promiseRejected }
        #expect(success, "Promise should reject on failure")
        #expect(capturedExitCode == 5, "Should capture non-zero exit code")
    }

    @Test("hs.task.runAsync() rejects with an Error that carries the result")
    func testRunRejectsWithError() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var rejection: [String: Any]?
        harness.registerCallback("onReject") { (info: [String: Any]) in
            rejection = info
        }

        harness.eval("""
        hs.task.runAsync('/bin/sh', ['-c', 'echo out; echo err >&2; exit 5']).catch(function(error) {
            onReject({
                isError: error instanceof Error,
                message: error.message,
                exitCode: error.exitCode,
                stdout: error.stdout,
                stderr: error.stderr,
                reason: error.reason
            });
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { rejection != nil }
        #expect(success, "Promise should reject on failure")
        #expect(rejection?["isError"] as? Bool == true)
        #expect(rejection?["message"] as? String == "/bin/sh exited with status 5")
        #expect(rejection?["exitCode"] as? Int == 5)
        #expect(rejection?["stdout"] as? String == "out\n")
        #expect(rejection?["stderr"] as? String == "err\n")
        #expect(rejection?["reason"] as? String == "exit")
    }

    @Test("hs.task.runAsync() rejection names the signal that killed the task")
    func testRunRejectsWithSignalError() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var rejection: [String: Any]?
        harness.registerCallback("onReject") { (info: [String: Any]) in
            rejection = info
        }

        harness.eval("""
        hs.task.runAsync('/bin/sh', ['-c', 'kill -TERM $$']).catch(function(error) {
            onReject({ isError: error instanceof Error, message: error.message, reason: error.reason });
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { rejection != nil }
        #expect(success, "Promise should reject when the task is killed")
        #expect(rejection?["isError"] as? Bool == true)
        #expect(rejection?["message"] as? String == "/bin/sh was terminated by signal 15")
        #expect(rejection?["reason"] as? String == "uncaughtSignal")
    }

    @Test("A task whose program can't be started calls its termination callback")
    func testLaunchFailureCallsTerminationCallback() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var termination: [String: Any]?
        harness.registerCallback("onTerminate") { (info: [String: Any]) in
            termination = info
        }

        harness.eval("""
        var task = hs.task.create('/no/such/command', [], function(exitCode, reason, error) {
            onTerminate({ exitCode: exitCode, reason: reason, error: error });
        });
        var startReturned = task.start() === task;
        """)

        harness.expectTrue("startReturned")
        harness.expectFalse("task.isRunning")
        harness.expectEqual("task.pid", -1)
        harness.expectEqual("task.terminationReason", "launchFailed")

        let success = await harness.waitForAsync(timeout: 2.0) { termination != nil }
        #expect(success, "Termination callback should be called when the program can't be started")
        #expect(termination?["exitCode"] as? Int == -1)
        #expect(termination?["reason"] as? String == "launchFailed")
        #expect((termination?["error"] as? String)?.isEmpty == false)

        let tasksCompleted = await harness.waitForTasksToComplete(timeout: 2.0)
        #expect(tasksCompleted, "A task that couldn't start should not stay active")
        await harness.cleanup()
    }

    @Test("hs.task.runAsync() rejects when the program can't be started")
    func testRunAsyncRejectsOnLaunchFailure() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var rejection: [String: Any]?
        harness.registerCallback("onReject") { (info: [String: Any]) in
            rejection = info
        }

        harness.eval("""
        hs.task.runAsync('/no/such/command', [], { input: 'hello' }).then(function() {
            onReject({ resolved: true });
        }, function(error) {
            onReject({ isError: error instanceof Error, message: error.message, reason: error.reason });
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { rejection != nil }
        #expect(success, "Promise should settle when the program can't be started")
        #expect(rejection?["resolved"] == nil)
        #expect(rejection?["isError"] as? Bool == true)
        #expect(rejection?["reason"] as? String == "launchFailed")
        let message = rejection?["message"] as? String ?? ""
        #expect(message.hasPrefix("/no/such/command could not be started: "), "Unexpected message: \(message)")

        let tasksCompleted = await harness.waitForTasksToComplete(timeout: 2.0)
        #expect(tasksCompleted, "A task that couldn't start should not stay active")
        await harness.cleanup()
    }

    @Test("hs.task.runAsync() with legacy callbacks streams output and keeps the environment")
    func testRunAsyncLegacyCallbacks() async {
        // The legacy form used to pass its stream callback where create() takes the environment,
        // which replaced the task's environment with an empty one and never streamed anything
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var streamed = ""
        var exitCode: Int?
        harness.registerCallback("onOutput") { (data: String) in
            streamed += data
        }
        harness.registerCallback("onExit") { (code: Int) in
            exitCode = code
        }

        harness.eval("""
        hs.task.runAsync('/bin/sh', ['-c', 'echo "$HOME"'], function(code) {
            onExit(code);
        }, function(stream, data) {
            onOutput(data);
        });
        """)
        #expect(!harness.hasException)

        let finished = await harness.waitForAsync(timeout: 2.0) { exitCode != nil && !streamed.isEmpty }
        #expect(finished, "the task should finish and stream its output")
        #expect(exitCode == 0)
        #expect(streamed.trimmingCharacters(in: .whitespacesAndNewlines) == NSHomeDirectory())
    }

    @Test("hs.task.runAsync() writes the input option to stdin")
    func testRunAsyncInput() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var output: String?
        harness.registerCallback("onResolve") { (stdout: String) in
            output = stdout
        }

        harness.eval("""
        hs.task.runAsync('/usr/bin/sort', [], { input: 'b\\na\\n' }).then(function(result) {
            onResolve(result.stdout);
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { output != nil }
        #expect(success, "Promise should resolve")
        #expect(output == "a\nb\n")
    }

    @Test("hs.task.runAsync() closes stdin when there is no input")
    func testRunAsyncClosesStdin() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var output: String?
        harness.registerCallback("onResolve") { (stdout: String) in
            output = stdout
        }

        harness.eval("""
        hs.task.runAsync('/bin/cat', []).then(function(result) {
            onResolve(result.stdout);
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { output != nil }
        #expect(success, "A command that reads stdin should finish instead of waiting for input")
        #expect(output == "")
    }

    @Test("hs.task.runAsync() writes input larger than the pipe buffer")
    func testRunAsyncLargeInput() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var outputLength: Int?
        harness.registerCallback("onResolve") { (length: Int) in
            outputLength = length
        }

        // Much larger than a pipe's buffer, so writing it would block until cat reads it
        harness.eval("""
        hs.task.runAsync('/bin/cat', [], { input: 'x'.repeat(4 * 1024 * 1024) }).then(function(result) {
            onResolve(result.stdout.length);
        });
        """)

        let success = await harness.waitForAsync(timeout: 10.0) { outputLength != nil }
        #expect(success, "Promise should resolve")
        #expect(outputLength == 4 * 1024 * 1024)
    }

    @Test("hs.task.runAsync() settles when the task exits without reading its input")
    func testRunAsyncUnreadInput() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var exitCode: Int?
        harness.registerCallback("onResolve") { (code: Int) in
            exitCode = code
        }

        // true never reads stdin, so writing to it fails once true has exited. That must not
        // raise SIGPIPE, which would kill the test host.
        harness.eval("""
        hs.task.runAsync('/usr/bin/true', [], { input: 'x'.repeat(4 * 1024 * 1024) }).then(function(result) {
            onResolve(result.exitCode);
        });
        """)

        let success = await harness.waitForAsync(timeout: 5.0) { exitCode != nil }
        #expect(success, "Promise should resolve")
        #expect(exitCode == 0)
    }

    @Test("hs.task.runAsync() rejects input that isn't a string")
    func testRunAsyncRejectsNonStringInput() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var errorName: String?
        harness.registerCallback("onReject") { (name: String) in
            errorName = name
        }

        harness.eval("""
        hs.task.runAsync('/bin/cat', [], { input: 42 }).catch(function(error) {
            onReject(error.name);
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { errorName != nil }
        #expect(success, "Promise should reject")
        #expect(errorName == "TypeError")
        #expect(await harness.waitForTasksToComplete(), "No task should have been started")
    }

    // MARK: - Timeouts

    @Test("terminateProcessGroup() ends the task and the processes it started")
    func testTerminateProcessGroup() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var reason: String?
        harness.registerCallback("onTerminate") { (terminationReason: String) in
            reason = terminationReason
        }

        // sh waits for sleep, which holds the task's output open, so terminate() alone would
        // leave the task running until sleep finished. sh prints once sleep has been started,
        // so the task isn't terminated before there's a process for it to start.
        harness.eval("""
        var t = hs.task.create('/bin/sh', ['-c', 'sleep 30 & echo started; wait'], function(code, reason) {
            onTerminate(reason);
        }, null, function(stream, data) {
            t.terminateProcessGroup();
        }).start();
        """)
        #expect(!harness.hasException)

        let success = await harness.waitForAsync(timeout: 3.0) { reason != nil }
        #expect(success, "The task should finish once its process group has been terminated")
        #expect(reason == "uncaughtSignal")
        #expect(await harness.waitForTasksToComplete())
    }

    @Test("hs.task.runAsync() rejects with ETIMEDOUT and the output so far when the timeout runs out")
    func testRunAsyncTimeout() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var rejection: [String: Any]?
        harness.registerCallback("onReject") { (info: [String: Any]) in
            rejection = info
        }

        harness.eval("""
        var started = Date.now();
        hs.task.runAsync('/bin/sh', ['-c', 'echo started; exec sleep 30'], { timeout: 0.3 }).catch(function(error) {
            onReject({
                isError: error instanceof Error,
                message: error.message,
                code: error.code,
                reason: error.reason,
                exitCodeIsNull: error.exitCode === null,
                stdout: error.stdout,
                elapsed: (Date.now() - started) / 1000
            });
        });
        """)

        let success = await harness.waitForAsync(timeout: 3.0) { rejection != nil }
        #expect(success, "The promise should reject when the timeout runs out")
        #expect(rejection?["isError"] as? Bool == true)
        #expect(rejection?["message"] as? String == "/bin/sh timed out after 0.3 seconds")
        #expect(rejection?["code"] as? String == "ETIMEDOUT")
        #expect(rejection?["reason"] as? String == "timeout")
        #expect(rejection?["exitCodeIsNull"] as? Bool == true)
        #expect(rejection?["stdout"] as? String == "started\n")
        let elapsed = rejection?["elapsed"] as? Double ?? 0
        #expect(elapsed >= 0.3 && elapsed < 2.0)
        #expect(await harness.waitForTasksToComplete(), "The timed out task should have been killed")
    }

    @Test("hs.task.runAsync()'s timeout kills the processes the task started")
    func testRunAsyncTimeoutKillsProcessGroup() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var code: String?
        harness.registerCallback("onReject") { (errorCode: String) in
            code = errorCode
        }

        // sleep holds the task's output open, so the task only finishes once it's been killed too
        harness.eval("""
        hs.task.shell('sleep 30; echo done', { timeout: 0.2 }).catch(function(error) {
            onReject(error.code);
        });
        """)

        let success = await harness.waitForAsync(timeout: 3.0) { code != nil }
        #expect(success, "The promise should reject when the timeout runs out")
        #expect(code == "ETIMEDOUT")
        #expect(await harness.waitForTasksToComplete(timeout: 3.0), "The processes the task started should have been killed")
    }

    @Test("hs.task.runAsync()'s timeout rejects straight away, and kills a task that ignores SIGTERM")
    func testRunAsyncTimeoutStubbornTask() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var elapsed: Double?
        harness.registerCallback("onReject") { (seconds: Double) in
            elapsed = seconds
        }

        // Ignored signals stay ignored across exec, so sleep ignores SIGTERM
        harness.eval("""
        var started = Date.now();
        hs.task.runAsync('/bin/sh', ['-c', "trap '' TERM; exec sleep 30"], { timeout: 0.2 }).catch(function(error) {
            onReject((Date.now() - started) / 1000);
        });
        """)

        let success = await harness.waitForAsync(timeout: 3.0) { elapsed != nil }
        #expect(success, "The promise should reject without waiting for the task to exit")
        #expect((elapsed ?? .infinity) < 2.0)
        // SIGKILL comes after the reaper's 5 second grace period
        #expect(await harness.waitForTasksToComplete(timeout: 10.0), "The task should have been sent SIGKILL")
    }

    @Test("hs.task.runAsync() resolves as usual for a task that finishes within its timeout")
    func testRunAsyncWithinTimeout() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var results: [String] = []
        harness.registerCallback("onResolve") { (stdout: String) in
            results.append(stdout)
        }
        harness.registerCallback("onReject") { (message: String) in
            results.append("rejected: \(message)")
        }

        harness.eval("""
        hs.task.runAsync('/bin/echo', ['quick'], { timeout: 0.2 }).then(r => onResolve(r.stdout), e => onReject(e.message));
        hs.task.runAsync('/bin/echo', ['forever'], { timeout: Infinity }).then(r => onResolve(r.stdout), e => onReject(e.message));
        hs.task.runAsync('/bin/echo', ['none'], { timeout: null }).then(r => onResolve(r.stdout), e => onReject(e.message));
        """)

        let success = await harness.waitForAsync(timeout: 3.0) { results.count == 3 }
        #expect(success, "All three promises should settle")
        // Long enough for the first one's timeout to have run out, had it been left running
        try? await Task.sleep(for: .milliseconds(400))
        #expect(results.sorted() == ["forever\n", "none\n", "quick\n"])
        #expect(await harness.waitForTasksToComplete())
    }

    @Test("hs.task.runAsync() rejects a timeout that isn't a number greater than 0", arguments: ["0", "-1", "'5'", "NaN", "{}"])
    func testRunAsyncRejectsBadTimeout(timeout: String) async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var errorName: String?
        harness.registerCallback("onReject") { (name: String) in
            errorName = name
        }

        harness.eval("""
        hs.task.runAsync('/bin/echo', ['hi'], { timeout: \(timeout) }).catch(function(error) {
            onReject(error.name);
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { errorName != nil }
        #expect(success, "Promise should reject")
        #expect(errorName == "TypeError")
        #expect(await harness.waitForTasksToComplete(), "No task should have been started")
    }

    @Test("TaskBuilder.withTimeout() limits how long run() lets the task run")
    func testBuilderWithTimeout() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var code: String?
        harness.registerCallback("onReject") { (errorCode: String) in
            code = errorCode
        }

        harness.eval("""
        hs.task.builder('/bin/sleep').withArgs('30').withTimeout(0.2).run().catch(function(error) {
            onReject(error.code);
        });
        """)

        let success = await harness.waitForAsync(timeout: 3.0) { code != nil }
        #expect(success, "The promise should reject when the timeout runs out")
        #expect(code == "ETIMEDOUT")
        #expect(await harness.waitForTasksToComplete())
    }

    @Test("TaskBuilder.build() throws when withTimeout() was used")
    func testBuilderBuildRejectsTimeout() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("hs.task.builder('/bin/sleep').withArgs('30').withTimeout(1).build()")
        harness.expectException()
        #expect(await harness.waitForTasksToComplete(), "No task should have been started")
    }

    @Test("TaskBuilder.withInput() writes to stdin")
    func testBuilderWithInput() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var output: String?
        harness.registerCallback("onResolve") { (stdout: String) in
            output = stdout
        }

        harness.eval("""
        hs.task.builder('/usr/bin/sort').withInput('d\\nc\\n').run().then(function(result) {
            onResolve(result.stdout);
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { output != nil }
        #expect(success, "Promise should resolve")
        #expect(output == "c\nd\n")
    }

    @Test("TaskBuilder.build() throws when withInput() was used")
    func testBuilderBuildRejectsInput() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("hs.task.builder('/bin/cat').withInput('hello').build()")
        harness.expectException()
        #expect(await harness.waitForTasksToComplete(), "No task should have been started")
    }

    @Test("hs.task.runAsync() supports onOutput streaming callback")
    func testRunOnOutput() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var streamingFired = false
        var streamedData = ""
        harness.registerCallback("onStream") { (data: String) in
            streamingFired = true
            streamedData = data
        }

        harness.eval("""
        hs.task.runAsync('/bin/echo', ['Streaming test'], {
            onOutput: function(stream, data) {
                onStream(data);
            }
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { streamingFired }
        #expect(success, "Streaming callback should fire")
        #expect(streamedData.contains("Streaming test"), "Should stream output")
        #expect(await harness.waitForTasksToComplete(), "The task should finish")
    }

    @Test("hs.task.runAsync() supports workingDirectory option")
    func testRunWorkingDirectory() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var promiseResolved = false
        var capturedPath = ""
        harness.registerCallback("onResolve") { (stdout: String) in
            promiseResolved = true
            capturedPath = stdout
        }

        harness.eval("""
        hs.task.runAsync('/bin/pwd', [], {
            workingDirectory: '/private/tmp'
        }).then(function(result) {
            onResolve(result.stdout);
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { promiseResolved }
        #expect(success, "Promise should resolve")
        #expect(capturedPath.trimmingCharacters(in: .whitespacesAndNewlines) == "/private/tmp", "Should use custom working directory")
    }

    @Test("hs.task.runAsync() supports environment option")
    func testRunEnvironment() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var promiseResolved = false
        var capturedEnv = ""
        harness.registerCallback("onResolve") { (stdout: String) in
            promiseResolved = true
            capturedEnv = stdout
        }

        harness.eval("""
        hs.task.runAsync('/usr/bin/env', ['bash', '-c', 'echo $CUSTOM_VAR'], {
            environment: { CUSTOM_VAR: 'test123' }
        }).then(function(result) {
            onResolve(result.stdout);
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { promiseResolved }
        #expect(success, "Promise should resolve")
        #expect(capturedEnv.contains("test123"), "Should use custom environment")
    }

    // MARK: - JavaScript Enhancement Tests - Helper Functions

    @Test("hs.task.shell() executes shell commands")
    func testShell() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var promiseResolved = false
        var capturedOutput = ""
        harness.registerCallback("onResolve") { (stdout: String) in
            promiseResolved = true
            capturedOutput = stdout
        }

        harness.eval("""
        hs.task.shell('echo "Shell command test" && pwd').then(function(result) {
            onResolve(result.stdout);
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { promiseResolved }
        #expect(success, "Shell command should complete")
        #expect(capturedOutput.contains("Shell command test"), "Should execute shell command")
        let tasksCompleted = await harness.waitForTasksToComplete(timeout: 2.0)
        #expect(tasksCompleted, "Shell task should be cleaned up")
        await harness.cleanup()
    }

    @Test("hs.task.shell() can run repeatedly without leaving active tasks")
    func testShellRepeatedCleanup() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var promiseResolved = false
        var count = 0
        harness.registerCallback("onResolve") { (_: String) in
            count += 1
            if count >= 3 {
                promiseResolved = true
            }
            print("COUNT: \(count) (\(promiseResolved))")
        }

        harness.eval("""
        Promise.all([
            hs.task.shell('printf "one"'),
            hs.task.shell('printf "two"'),
            hs.task.shell('printf "three"')
        ]).then(function(results) {
            results.forEach(function(result) {
                onResolve(result.stdout);
            });
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { promiseResolved }
        #expect(success, "Repeated shell commands should complete")
        #expect(count == 3, "All shell command results should resolve")
        let tasksCompleted = await harness.waitForTasksToComplete(timeout: 2.0)
        #expect(tasksCompleted, "Repeated shell commands should leave no active tasks")

        promiseResolved = false
        harness.eval("""
        hs.task.shell('printf "four"').then(function(result) {
            onResolve(result.stdout);
        });
        """)

        let followupSuccess = await harness.waitForAsync(timeout: 2.0) { promiseResolved }
        #expect(followupSuccess, "Follow-up shell command should complete after cleanup")
        #expect(count == 4, "Follow-up shell command should also resolve")
        await harness.cleanup()
    }

    @Test("hs.task.parallel() runs tasks concurrently")
    func testParallel() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var promiseResolved = false
        var resultsCount: Int = 0
        harness.registerCallback("onResolve") { (count: Int) in
            promiseResolved = true
            resultsCount = count
        }

        harness.eval("""
        hs.task.parallel([
            { path: '/bin/echo', args: ['task1'] },
            { path: '/bin/echo', args: ['task2'] },
            { path: '/bin/echo', args: ['task3'] }
        ]).then(function(results) {
            onResolve(results.length);
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { promiseResolved }
        #expect(success, "Parallel tasks should complete")
        #expect(resultsCount == 3, "Should return 3 results")
    }

    @Test("hs.task.sequence() runs tasks sequentially")
    func testSequence() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var promiseResolved = false
        var resultsCount: Int = 0
        harness.registerCallback("onResolve") { (count: Int) in
            promiseResolved = true
            resultsCount = count
        }

        harness.eval("""
        hs.task.sequence([
            { path: '/bin/echo', args: ['seq1'] },
            { path: '/bin/echo', args: ['seq2'] },
            { path: '/bin/echo', args: ['seq3'] }
        ]).then(function(results) {
            onResolve(results.length);
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { promiseResolved }
        #expect(success, "Sequential tasks should complete")
        #expect(resultsCount == 3, "Should return 3 results")
    }

    // MARK: - JavaScript Enhancement Tests - Builder API

    @Test("hs.task.builder() creates TaskBuilder")
    func testBuilderCreation() {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("var builder = hs.task.builder('/bin/echo')")

        #expect(harness.evalTypeOf("builder") == "object")
        #expect(harness.evalTypeOf("builder.withArgs") == "function")
        #expect(harness.evalTypeOf("builder.withEnvironment") == "function")
        #expect(harness.evalTypeOf("builder.inDirectory") == "function")
        #expect(harness.evalTypeOf("builder.onOutput") == "function")
        #expect(harness.evalTypeOf("builder.withTimeout") == "function")
        #expect(harness.evalTypeOf("builder.run") == "function")
        #expect(harness.evalTypeOf("builder.build") == "function")
    }

    @Test("TaskBuilder.withArgs() adds arguments")
    func testBuilderWithArgs() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var promiseResolved = false
        var promiseRejected = false
        var capturedOutput = ""
        var errorMessage = ""
        harness.registerCallback("onResolve") { (stdout: String) in
            promiseResolved = true
            capturedOutput = stdout
        }
        harness.registerCallback("onReject") { (msg: String) in
            promiseRejected = true
            errorMessage = msg
        }

        harness.eval("""
        hs.task.builder('/bin/echo')
            .withArgs('arg1', 'arg2', 'arg3')
            .run()
            .then(function(result) {
                onResolve(result.stdout);
            })
            .catch(function(error) {
                onReject(JSON.stringify(error));
            });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { promiseResolved || promiseRejected }
        #expect(success, "Builder task should complete or reject")
        #expect(promiseResolved, "Promise should be resolved")
        #expect(!promiseRejected, "Promise should not be rejected. Error: \(errorMessage)")
        #expect(capturedOutput.contains("arg1 arg2 arg3"), "Should pass all arguments")

        // Ensure all tasks complete before test ends
        await harness.cleanup()
    }

    @Test("TaskBuilder.withEnvironment() sets environment")
    func testBuilderWithEnvironment() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var promiseResolved = false
        var capturedEnv = ""
        harness.registerCallback("onResolve") { (stdout: String) in
            promiseResolved = true
            capturedEnv = stdout
        }

        harness.eval("""
        hs.task.builder('/usr/bin/env')
            .withArgs('bash', '-c', 'echo $BUILDER_VAR')
            .withEnvironment({ BUILDER_VAR: 'builder_test' })
            .run()
            .then(function(result) {
                onResolve(result.stdout);
            });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { promiseResolved }
        #expect(success, "Builder task should complete")
        #expect(capturedEnv.contains("builder_test"), "Should use builder environment")
    }

    @Test("TaskBuilder.inDirectory() sets working directory")
    func testBuilderInDirectory() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var promiseResolved = false
        var capturedPath = ""
        harness.registerCallback("onResolve") { (stdout: String) in
            promiseResolved = true
            capturedPath = stdout
        }

        harness.eval("""
        hs.task.builder('/bin/pwd')
            .inDirectory('/tmp')
            .run()
            .then(function(result) {
                onResolve(result.stdout);
            });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { promiseResolved }
        #expect(success, "Builder task should complete")
        #expect(capturedPath.trimmingCharacters(in: .whitespacesAndNewlines) == "/private/tmp", "Should use builder working directory")
    }

    @Test("TaskBuilder.onOutput() sets streaming callback")
    func testBuilderOnOutput() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var streamingFired = false
        var streamedData = ""
        harness.registerCallback("onStream") { (data: String) in
            streamingFired = true
            streamedData = data
        }

        harness.eval("""
        hs.task.builder('/bin/echo')
            .withArgs('builder output test')
            .onOutput(function(stream, data) {
                onStream(data);
            })
            .run();
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { streamingFired }
        #expect(success, "Builder streaming should fire")
        #expect(streamedData.contains("builder output test"), "Should stream builder output")
        #expect(await harness.waitForTasksToComplete(), "The task should finish")
    }

    @Test("TaskBuilder.build() creates task without running")
    func testBuilderBuild() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        harness.eval("""
        var task = hs.task.builder('/bin/echo')
            .withArgs('not started yet')
            .build();
        """)

        // Task should exist but not be running
        #expect(harness.evalTypeOf("task") == "object")
        #expect(harness.evalBool("task.isRunning") == false)

        // Should be able to start it
        harness.eval("task.start()")
        let finished = await harness.waitForTasksToComplete(timeout: 2.0)
        #expect(finished, "Task should have terminated")
    }

    @Test("TaskBuilder supports method chaining")
    func testBuilderChaining() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var promiseResolved = false
        harness.registerCallback("onResolve") {
            promiseResolved = true
        }

        harness.eval("""
        hs.task.builder('/bin/echo')
            .withArgs('chaining')
            .withEnvironment({ TEST: 'chain' })
            .inDirectory('/tmp')
            .onOutput(function() {})
            .run()
            .then(function() {
                __test_callback('onResolve');
            });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { promiseResolved }
        #expect(success, "Chained builder should complete")
    }

    // MARK: - Real-World Use Case Tests

    @Test("Command pipeline pattern works")
    func testCommandPipeline() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var pipelineComplete = false
        var resultCount: Int = 0
        harness.registerCallback("onComplete") { (count: Int) in
            pipelineComplete = true
            resultCount = count
        }

        harness.eval("""
        hs.task.sequence([
            { path: '/bin/echo', args: ['step 1'] },
            { path: '/bin/echo', args: ['step 2'] },
            { path: '/bin/echo', args: ['step 3'] }
        ])
        .then(function(results) {
            onComplete(results.length);
        })
        .catch(function(error) {
            console.error('Pipeline failed:', error);
        });
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { pipelineComplete }
        #expect(success, "Pipeline should complete")
        #expect(resultCount == 3, "All pipeline steps should execute")
    }

    @Test("Background task monitoring pattern works")
    func testBackgroundMonitoring() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var outputLines = 0
        harness.registerCallback("onLine") {
            outputLines += 1
        }

        harness.eval("""
        var monitoredTask = hs.task.create(
            '/bin/sh',
            ['-c', 'for i in 1 2 3; do echo "line $i"; sleep 0.05; done'],
            null,
            null,
            function(stream, data) {
                if (stream === 'stdout') {
                    __test_callback('onLine');
                }
            }
        );
        monitoredTask.start();
        """)

        let success = await harness.waitForAsync(timeout: 2.0) { outputLines >= 3 }
        #expect(success, "Should monitor background task output")
        #expect(outputLines >= 3, "Should capture all output lines")

        // The script is still in its final sleep when the third line arrives. Let it exit before the
        // harness is torn down, otherwise teardown races the process's exit and pipe EOF handlers.
        let tasksCompleted = await harness.waitForTasksToComplete(timeout: 2.0)
        #expect(tasksCompleted, "Monitored task should exit and be cleaned up")
    }

    @Test("Error handling pattern with retries works")
    func testErrorHandlingWithRetries() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var finalResult = false
        var attemptCount: Int = 0
        harness.registerCallback("onFinal") { (attempts: Int) in
            finalResult = true
            attemptCount = attempts
        }

        harness.eval("""
        var attempts = 0;
        var maxRetries = 3;

        function runWithRetry() {
            attempts++;
            return hs.task.runAsync('/bin/sh', ['-c', 'exit 1'])
                .catch(function(error) {
                    if (attempts < maxRetries) {
                        return runWithRetry();
                    } else {
                        onFinal(attempts);
                        throw error;
                    }
                });
        }

        runWithRetry();
        """)

        let success = await harness.waitForAsync(timeout: 3.0) { finalResult }
        #expect(success, "Retry pattern should complete")
        #expect(attemptCount == 3, "Should retry specified number of times")
    }

    @Test("Interactive input pattern works")
    func testInteractiveInput() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var allOutput = ""
        harness.registerCallback("onOutput") { (output: String) in
            allOutput += output
        }

        harness.eval("""
        var interactiveTask = hs.task.create(
            '/bin/cat',
            [],
            null,
            null,
            function(stream, data) {
                onOutput(data);
            }
        );
        interactiveTask.start();
        interactiveTask.sendInput('First line\\n');
        interactiveTask.sendInput('Second line\\n');
        interactiveTask.sendInput('Third line\\n');
        """)

        // Wait for all output to be received
        let success = await harness.waitForAsync(timeout: 2.0) {
            allOutput.contains("First line") &&
            allOutput.contains("Second line") &&
            allOutput.contains("Third line")
        }
        #expect(success, "Should receive all three lines")

        // Verify we got all three lines
        let lines = allOutput.split(separator: "\n").filter { !$0.isEmpty }
        #expect(lines.count >= 3, "Should have at least 3 lines of output")

        harness.eval("interactiveTask.closeInput()")
        #expect(await harness.waitForTasksToComplete(), "The task should finish")
    }

    @Test("Timeout pattern with task termination works")
    func testTimeoutPattern() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")
        harness.loadModule(HSTimerModule.self, as: "timer")

        var timeoutFired = false
        harness.registerCallback("onTimeout") {
            timeoutFired = true
        }

        harness.eval("""
        var longTask = hs.task.create('/bin/sleep', ['10']);
        longTask.start();

        var timeout = hs.timer.doAfter(0.2, function() {
            if (longTask.isRunning) {
                longTask.terminate();
                __test_callback('onTimeout');
            }
        });
        """)

        let success = await harness.waitForAsync(timeout: 1.0) { timeoutFired }
        #expect(success, "Timeout should fire and terminate task")
        // terminate() only signals the process: wait for its termination to be delivered
        #expect(await harness.waitForTasksToComplete(), "The terminated task should finish")
    }

    // MARK: - Shutdown Tests

    @Test("A task that ignores SIGTERM is killed when the app terminates")
    func testShutdownKillsStubbornTaskOnTermination() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var ready = false
        harness.registerCallback("onReady") {
            ready = true
        }

        // The trap must be installed before shutdown() sends SIGTERM, so the task reports when
        // it's ready. exec keeps the PID the same, and ignored signals stay ignored across exec.
        harness.eval("""
        var t = hs.task.create('/bin/sh', ['-c', "trap '' TERM; echo ready; exec /bin/sleep 30"],
                               null, null, (stream, data) => __test_callback('onReady'));
        t.start();
        """)
        #expect(!harness.hasException)

        let started = await harness.waitForAsync(timeout: 2.0) { ready }
        #expect(started, "Task should have started")
        let pid = pid_t(harness.evalInt("t.pid") ?? -1)
        #expect(pid > 0)

        // shutdown() sends SIGTERM, which is ignored, and hands the process to the reaper with
        // the default grace period. drain() is what applicationWillTerminate uses; a short
        // timeout makes it SIGKILL the process without waiting out that grace period.
        harness.shutdownForLeakTest()
        #expect(kill(pid, 0) == 0, "Task should have survived SIGTERM")

        HSTaskReaper.shared.drain(timeout: .milliseconds(200))

        let exited = await harness.waitForAsync(timeout: 2.0) { kill(pid, 0) != 0 }
        #expect(exited, "Task should have been killed by the reaper")
    }

    // MARK: - Garbage Collection Tests (issue #267)


    @Test("A running task the caller didn't keep survives garbage collection")
    func testUnreferencedRunningTaskSurvivesGC() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var exitCode: Int?
        harness.registerCallback("onDone") { (code: Int) in
            exitCode = code
        }

        // `void` so the script's completion value doesn't hand the test a JSValue pinning the task
        autoreleasepool { _ = harness.eval("void hs.task.create('/bin/sleep', ['0.3'], function(code) { onDone(code); }).start()") }
        #expect(!harness.hasException)
        harness.collectGarbage()

        let success = await harness.waitForAsync(timeout: 3.0) { exitCode != nil }
        #expect(success, "Termination callback should fire after a collection")
        #expect(exitCode == 0, "The process should exit normally, not be killed")
        await harness.cleanup()
    }

    @Test("hs.task.shell() settles even if a collection runs while the command is running")
    func testShellPromiseSettlesAfterGC() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var output: String?
        harness.registerCallback("onResolve") { (stdout: String) in
            output = stdout
        }

        autoreleasepool { _ = harness.eval("void hs.task.shell('sleep 0.3; echo hi').then(function(r) { onResolve(r.stdout); })") }
        #expect(!harness.hasException)
        harness.collectGarbage()

        let success = await harness.waitForAsync(timeout: 3.0) { output != nil }
        #expect(success, "shell() promise should settle after a collection")
        #expect(output == "hi\n")
        await harness.cleanup()
    }

    @Test("A terminated task the caller didn't keep is garbage collected")
    func testTerminatedTaskIsCollected() async {
        let harness = JSTestHarness()
        harness.loadModule(HSTaskModule.self, as: "task")

        var done = false
        harness.registerCallback("onDone") { done = true }

        weak var task: HSTask?
        autoreleasepool {
            harness.eval("var t = hs.task.create('/usr/bin/true', [], function() { __test_callback('onDone'); }).start()")
            task = harness.evalValue("t")?.toObjectOf(HSTask.self) as? HSTask
            harness.eval("t = null")
        }
        #expect(task != nil)

        let success = await harness.waitForAsync(timeout: 3.0) { done }
        #expect(success, "Task should terminate")
        await harness.cleanup()

        harness.collectGarbage()
        #expect(task == nil, "A terminated task must not be kept alive")
    }

    // MARK: - Memory Leak Tests

    @Test("Running HSTask is released after shutdown")
    func testTaskDoesNotLeakAfterReload() {
        let tracker = WeakLeakTracker()
        autoreleasepool {
            let harness = JSTestHarness()
            harness.loadModule(HSTaskModule.self, as: "task")
            // start() registers the task in taskTracker (strong). We use a long-running
            // command so the process is definitely still running when shutdown() is called.
            // shutdown() → destroy() sends SIGTERM, then the module is freed (releasing
            // taskTracker), which drops the last strong ref and frees HSTask.
            harness.eval("var t = hs.task.create('/bin/sleep', ['10'], null, null, null)")
            harness.eval("t.start()")
            if let obj = harness.evalValue("t")?.toObjectOf(HSTask.self) as? HSTask {
                tracker.track(obj)
            }
            harness.eval("t = null")
            harness.shutdownForLeakTest()
        }
        tracker.assertNoLeaks()
    }
}
