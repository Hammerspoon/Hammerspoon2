//
//  HSScreenIntegrationTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
import CoreGraphics
@testable import Hammerspoon_2

private nonisolated func hasScreens() -> Bool {
    var count: UInt32 = 0
    CGGetOnlineDisplayList(0, nil, &count)
    return count > 0
}

private enum OnlineDisplays {
    nonisolated static var ids: [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    nonisolated static var count: Int { ids.count }
}

/// Changing gamma tints the whole screen, so only do it where nobody's looking at it
private nonisolated func canChangeGamma() -> Bool {
    hasScreens() && ProcessInfo.processInfo.environment["HS2_VM"] != nil
}

/// Integration tests for hs.screen module.
///
/// These tests verify screen inspection and navigation on whatever displays
/// are attached at test time.  Display-configuration mutations (setMode,
/// setOrigin, setPrimary, mirrorOf, mirrorStop) are intentionally **not**
/// tested here to avoid disrupting the developer's desktop during a test run.
@Suite("hs.screen tests", .serialized)
struct HSScreenIntegrationTests {

    init() async {
        await JSTestHarness.drainMainActorQueue()
    }

    // MARK: - Module API Tests

    @Test("hs.screen is accessible as an object")
    func testModuleAccess() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        #expect(harness.evalTypeOf("hs.screen") == "object")
    }

    @Test("hs.screen exposes all expected functions")
    func testModuleFunctions() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        #expect(harness.evalTypeOf("hs.screen.all") == "function")
        #expect(harness.evalTypeOf("hs.screen.main") == "function")
        #expect(harness.evalTypeOf("hs.screen.primary") == "function")
        #expect(harness.evalTypeOf("hs.screen.on") == "function")
        #expect(harness.evalTypeOf("hs.screen.off") == "function")
        #expect(harness.evalTypeOf("hs.screen.once") == "function")
    }

    @Test("_watcherEmitter is populated after module load")
    func testWatcherEmitterExists() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.expectTrue(
            "typeof hs.screen._watcherEmitter === 'object' && hs.screen._watcherEmitter !== null"
        )
    }

    // MARK: - all / main / primary

    @Test("all() returns a non-empty array")
    func testAllScreensIsNonEmpty() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var screens = hs.screen.all();")
        harness.expectTrue("Array.isArray(screens)")
        harness.expectTrue("screens.length >= 1")
    }

    @Test("main() returns an HSScreen object")
    func testMainScreenReturnsObject() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var s = hs.screen.main();")
        harness.expectTrue("s !== null && s !== undefined")
        #expect(harness.evalTypeOf("s") == "object")
    }

    @Test("primary() returns an HSScreen object")
    func testPrimaryScreenReturnsObject() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var s = hs.screen.primary();")
        harness.expectTrue("s !== null && s !== undefined")
        #expect(harness.evalTypeOf("s") == "object")
    }

    // MARK: - Identity Properties

    @Test("Screen id is a positive integer")
    func testScreenID() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var s = hs.screen.primary();")
        harness.expectTrue("typeof s.id === 'number' && s.id > 0")
    }

    @Test("Screen name is a non-empty string")
    func testScreenName() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var s = hs.screen.primary();")
        harness.expectTrue("typeof s.name === 'string' && s.name.length > 0")
    }

    @Test("Screen uuid is a non-empty string")
    func testScreenUUID() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var s = hs.screen.primary();")
        harness.expectTrue("typeof s.uuid === 'string' && s.uuid.length > 0")
    }

    // MARK: - Geometry

    @Test("frame returns an object with x, y, w, h")
    func testFrameStructure() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var f = hs.screen.primary().frame;")
        harness.expectTrue("f !== null && f !== undefined")
        harness.expectTrue("'x' in f && 'y' in f && 'w' in f && 'h' in f")
        harness.expectTrue("typeof f.w === 'number' && f.w > 0")
        harness.expectTrue("typeof f.h === 'number' && f.h > 0")
    }

    @Test("fullFrame returns an object with x, y, w, h")
    func testFullFrameStructure() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var f = hs.screen.primary().fullFrame;")
        harness.expectTrue("f !== null && f !== undefined")
        harness.expectTrue("'x' in f && 'y' in f && 'w' in f && 'h' in f")
        harness.expectTrue("typeof f.w === 'number' && f.w > 0")
        harness.expectTrue("typeof f.h === 'number' && f.h > 0")
    }

    @Test("fullFrame area is >= frame area (frame excludes menu bar/dock)")
    func testFullFrameLargerThanFrame() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
        var s = hs.screen.primary();
        var ff = s.fullFrame;
        var f  = s.frame;
        var ffArea = ff.w * ff.h;
        var fArea  = f.w  * f.h;
        """)
        harness.expectTrue("ffArea >= fArea")
    }

    @Test("position returns an object with x and y")
    func testPositionStructure() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var p = hs.screen.primary().position;")
        harness.expectTrue("p !== null && p !== undefined")
        harness.expectTrue("'x' in p && 'y' in p")
        harness.expectTrue("typeof p.x === 'number' && typeof p.y === 'number'")
    }

    // MARK: - Display Modes

    @Test("mode returns an object with required keys")
    func testCurrentModeStructure() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var m = hs.screen.primary().mode;")
        harness.expectTrue("m !== null && m !== undefined")
        harness.expectTrue("'width' in m && 'height' in m && 'scale' in m && 'frequency' in m")
        harness.expectTrue("m.width > 0 && m.height > 0")
        harness.expectTrue("m.scale >= 1")
        harness.expectTrue("m.frequency > 0")
    }

    @Test("availableModes returns a non-empty array")
    func testAvailableModes() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var modes = hs.screen.primary().availableModes;")
        harness.expectTrue("Array.isArray(modes) && modes.length >= 1")
        harness.expectTrue("'width' in modes[0] && 'height' in modes[0]")
    }

    @Test("mode is contained in availableModes")
    func testCurrentModeInAvailableModes() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
        var s = hs.screen.primary();
        var cur = s.mode;
        var modes = s.availableModes;
        var found = modes.some(function(m) {
            return m.width === cur.width && m.height === cur.height && m.scale === cur.scale;
        });
        """)
        harness.expectTrue("found")
    }

    // MARK: - Rotation

    @Test("rotation returns a number (0, 90, 180, or 270)")
    func testRotation() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var r = hs.screen.primary().rotation;")
        #expect(harness.evalTypeOf("r") == "number")
        harness.expectTrue("r === 0 || r === 90 || r === 180 || r === 270")
    }

    @Test("setting rotation to the current value does not throw")
    func testSetRotationNoOp() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        // Re-applying the current rotation is a safe no-op and must not throw.
        harness.eval("""
        var s = hs.screen.primary();
        s.rotation = s.rotation;
        """)
        #expect(!harness.hasException, "Setting rotation to its current value should not throw a JS exception")
    }

    @Test("setting rotation to an invalid value does not throw")
    func testSetRotationInvalidValue() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("hs.screen.primary().rotation = 45;")
        #expect(!harness.hasException, "Setting an invalid rotation angle should not throw a JS exception")
    }

    // MARK: - Navigation

    @Test("next() returns an HSScreen object")
    func testNext() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var n = hs.screen.primary().next();")
        harness.expectTrue("n !== null && n !== undefined")
        #expect(harness.evalTypeOf("n") == "object")
        #expect(harness.evalTypeOf("n.id") == "number")
    }

    @Test("previous() returns an HSScreen object")
    func testPrevious() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var p = hs.screen.primary().previous();")
        harness.expectTrue("p !== null && p !== undefined")
        #expect(harness.evalTypeOf("p.id") == "number")
    }

    @Test("next() of previous() round-trips to the same screen")
    func testNextPreviousRoundTrip() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
        var s = hs.screen.primary();
        var roundTripped = s.next().previous().id === s.id;
        """)
        harness.expectTrue("roundTripped")
    }

    @Test("Single screen: next() and previous() return the same screen")
    func testSingleScreenNavigation() {
        // This test is only meaningful when exactly one screen is attached.
        // We check the invariant regardless: on any count of screens,
        // iterating next() N times (N = all().length) returns to origin.
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
        var screens = hs.screen.all();
        var s = screens[0];
        var cur = s;
        for (var i = 0; i < screens.length; i++) {
            cur = cur.next();
        }
        var backToStart = cur.id === s.id;
        """)
        harness.expectTrue("backToStart")
    }

    @Test("toEast/toWest/toNorth/toSouth are functions")
    func testDirectionalFunctions() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var s = hs.screen.primary();")
        #expect(harness.evalTypeOf("s.toEast") == "function")
        #expect(harness.evalTypeOf("s.toWest") == "function")
        #expect(harness.evalTypeOf("s.toNorth") == "function")
        #expect(harness.evalTypeOf("s.toSouth") == "function")
    }

    @Test("Directional methods return null or an HSScreen")
    func testDirectionalReturnTypes() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
        var s = hs.screen.primary();
        var east  = s.toEast();
        var west  = s.toWest();
        var north = s.toNorth();
        var south = s.toSouth();
        function isScreenOrNull(v) {
            return v == null || (typeof v == 'object' && typeof v.id == 'number');
        }
        var allValid = isScreenOrNull(east) && isScreenOrNull(west) &&
                       isScreenOrNull(north) && isScreenOrNull(south);
        """)
        harness.expectTrue("allValid")
    }

    // MARK: - Coordinate Conversion

    @Test("absoluteToLocal() offsets a rect by the screen origin")
    func testAbsoluteToLocal() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
        var s = hs.screen.primary();
        var origin = s.position;
        var absRect = new HSRect(origin.x + 10, origin.y + 20, 100, 50);
        var local = s.absoluteToLocal(absRect);
        """)
        harness.expectTrue("local !== null")
        harness.expectEqual("local.x", 10.0)
        harness.expectEqual("local.y", 20.0)
        harness.expectEqual("local.w", 100.0)
        harness.expectEqual("local.h", 50.0)
    }

    @Test("localToAbsolute() is the inverse of absoluteToLocal()")
    func testLocalToAbsoluteRoundTrip() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
        var s = hs.screen.primary();
        var orig = new HSRect(100, 200, 300, 400);
        var local = s.absoluteToLocal(orig);
        var back  = s.localToAbsolute(local);
        var roundTripped = Math.abs(back.x - orig.x) < 0.001 &&
                           Math.abs(back.y - orig.y) < 0.001 &&
                           Math.abs(back.w - orig.w) < 0.001 &&
                           Math.abs(back.h - orig.h) < 0.001;
        """)
        harness.expectTrue("roundTripped")
    }

    // MARK: - Ambient Light

    @Test("ambientLight returns a number or null", .disabled(if: !hasScreens(), "No screens available"))
    func testAmbientLight() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var lux = hs.screen.primary().ambientLight;")
        harness.expectTrue("lux == null || typeof lux === 'number'")
        #expect(!harness.hasException)
    }

    @Test("ambientLight is consistent across repeated reads", .disabled(if: !hasScreens(), "No screens available"))
    func testAmbientLightConsistency() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
        var s = hs.screen.primary();
        var a = s.ambientLight;
        var b = s.ambientLight;
        var bothNull = (a == null && b == null);
        var bothNumbers = (typeof a === 'number' && typeof b === 'number');
        var consistent = bothNull || bothNumbers;
        """)
        harness.expectTrue("consistent")
        #expect(!harness.hasException)
    }

    // MARK: - Brightness

    @Test("getBrightness() returns a number or null", .disabled(if: !hasScreens(), "No screens available"))
    func testGetBrightness() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var b = hs.screen.primary().getBrightness();")
        harness.expectTrue("b == null || (typeof b === 'number' && b >= 0 && b <= 1)")
        #expect(!harness.hasException)
    }

    @Test("getBrightness() is consistent across repeated reads", .disabled(if: !hasScreens(), "No screens available"))
    func testGetBrightnessConsistency() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
        var s = hs.screen.primary();
        var a = s.getBrightness();
        var b = s.getBrightness();
        var bothNull = (a == null && b == null);
        var bothNumbers = (typeof a === 'number' && typeof b === 'number');
        var consistent = bothNull || bothNumbers;
        """)
        harness.expectTrue("consistent")
        #expect(!harness.hasException)
    }

    // Re-applying the current brightness is a harmless no-op and avoids disrupting the
    // developer's desktop, matching the approach used for the rotation setter test above.
    @Test("setting brightness to the current value does not throw", .disabled(if: !hasScreens(), "No screens available"))
    func testSetBrightnessNoOp() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
        var s = hs.screen.primary();
        var b = s.getBrightness();
        var result = (b == null) ? null : s.setBrightness(b);
        """)
        #expect(!harness.hasException, "Setting brightness to its current value should not throw a JS exception")
        harness.expectTrue("result === null || typeof result === 'boolean'")
    }

    // MARK: - Desktop Image

    @Test("desktopImage returns a string or null")
    func testDesktopImage() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var img = hs.screen.primary().desktopImage;")
        harness.expectTrue("img === null || typeof img === 'string'")
    }

    @Test("setting desktopImage to a nonexistent path does not throw")
    func testSetDesktopImageMissingFile() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("hs.screen.primary().desktopImage = '/nonexistent/wallpaper.jpg';")
        #expect(!harness.hasException, "Setting invalid desktopImage path should not throw a JS exception")
    }

    // MARK: - Watcher

    @Test("on is populated after module load")
    func testWatcherOnOffOnceExist() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        #expect(harness.evalTypeOf("hs.screen.on") == "function")
        #expect(harness.evalTypeOf("hs.screen.off") == "function")
        #expect(harness.evalTypeOf("hs.screen.once") == "function")
    }

    @Test("on and off with the same function do not throw")
    func testAddThenRemoveWatcher() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
        var _handler = function() {};
        hs.screen.on('change', _handler);
        hs.screen.off('change', _handler);
        """)
        #expect(!harness.hasException)
    }

    @Test("off with an unregistered function does not throw")
    func testRemoveWatcherUnregistered() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("hs.screen.off('change', function() {})")
        #expect(!harness.hasException)
    }

    @Test("multiple watcher listeners can be added and removed independently")
    func testMultipleWatchersCanBeAdded() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
        var _w1 = function() {};
        var _w2 = function() {};
        hs.screen.on('change', _w1);
        hs.screen.on('change', _w2);
        hs.screen.off('change', _w1);
        hs.screen.off('change', _w2);
        """)
        #expect(!harness.hasException)
    }

    @Test("duplicate on registration is idempotent and does not throw")
    func testDuplicateWatcherIsIdempotent() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
        var _dupFn = function() {};
        hs.screen.on('change', _dupFn);
        hs.screen.on('change', _dupFn);
        hs.screen.off('change', _dupFn);
        """)
        #expect(!harness.hasException)
    }

    @Test("on with a number listener throws")
    func testAddWatcherNumberThrows() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("hs.screen.on('change', 42)")
        #expect(harness.hasException)
    }

    @Test("on with a string listener throws")
    func testAddWatcherStringThrows() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("hs.screen.on('change', 'callback')")
        #expect(harness.hasException)
    }

    @Test("on with a null listener throws")
    func testAddWatcherNullThrows() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("hs.screen.on('change', null)")
        #expect(harness.hasException)
    }

    @Test("on with an object listener throws")
    func testAddWatcherObjectThrows() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("hs.screen.on('change', {})")
        #expect(harness.hasException)
    }

    @Test("once-registered listener fires only one time")
    func testOnceFiresOnlyOnce() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
            var count = 0;
            hs.screen.once('change', function() { count++; });
            hs.screen._watcherEmitter.emit('change');
            hs.screen._watcherEmitter.emit('change');
        """)
        harness.expectEqual("count", 1)
        #expect(!harness.hasException)
    }

    @Test("on/off/once survive garbage collection of the module's JS wrapper")
    func testOnOffOnceSurviveModuleWrapperGC() {
        let (harness, _) = JSTestHarness.makeUnpinned(HSScreenModule.self, as: "screen")

        unsafe JSSynchronousGarbageCollectForDebugging(harness.context.jsGlobalContextRef)
        unsafe JSSynchronousGarbageCollectForDebugging(harness.context.jsGlobalContextRef)

        #expect(harness.evalTypeOf("hs.screen.on") == "function")
        #expect(harness.evalTypeOf("hs.screen.off") == "function")
        #expect(harness.evalTypeOf("hs.screen.once") == "function")

        harness.eval("""
            var fn = function() {};
            hs.screen.on('change', fn);
            hs.screen.off('change', fn);
        """)
        #expect(!harness.hasException)
    }

    @Test("_addWatcher and _removeWatcher cycle is safe")
    func testAddRemoveWatcherDirectly() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
        var first = hs.screen._addWatcher(function() {});
        var second = hs.screen._addWatcher(function() {});
        hs.screen._removeWatcher();
        """)
        #expect(!harness.hasException)
        #expect(harness.evalBool("first") == true)
        // A second subscription is refused, and reported as such rather than silently ignored.
        #expect(harness.evalBool("second") == false)
    }

    @Test("_removeWatcher is safe to call when not watching")
    func testRemoveWatcherWhenNotWatching() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("hs.screen._removeWatcher()")
        #expect(!harness.hasException)
    }
}

// MARK: - JSON Serialization

extension HSScreenIntegrationTests {
    @Test("JSON.stringify() of a screen includes its identity and geometry", .disabled(if: !hasScreens(), "No screens available"))
    func testScreenToJSON() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("""
            var screen = hs.screen.primary();
            var parsed = JSON.parse(JSON.stringify(screen));
            """)
        #expect(harness.evalString("Object.keys(parsed).sort().join(',')") == "frame,fullFrame,id,mode,name,position,rotation,uuid")
        harness.expectTrue("parsed.id === screen.id && parsed.name === screen.name && parsed.uuid === screen.uuid")
        harness.expectTrue("""
            parsed.frame.x === screen.frame.x && parsed.frame.y === screen.frame.y &&
            parsed.frame.w === screen.frame.w && parsed.frame.h === screen.frame.h
            """)
        harness.expectTrue("parsed.fullFrame.w === screen.fullFrame.w && parsed.position.x === screen.position.x")
        harness.expectTrue("parsed.mode.width === screen.mode.width")
        #expect(!harness.hasException)
    }

    @Test("JSON.stringify() of hs.screen.all() lists every screen", .disabled(if: !hasScreens(), "No screens available"))
    func testAllScreensToJSON() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var parsed = JSON.parse(JSON.stringify(hs.screen.all()))")
        harness.expectTrue("parsed.length === hs.screen.all().length")
        harness.expectTrue("parsed.every(function(s) { return typeof s.name === 'string' && typeof s.frame.w === 'number' })")
        #expect(!harness.hasException)
    }

    // MARK: - Gamma

    @Test("getGamma() returns a whitepoint and blackpoint, or null", .disabled(if: !hasScreens(), "No screens available"))
    func testGetGammaShape() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("var g = hs.screen.primary().getGamma();")
        harness.expectTrue("""
            g === null || ['whitepoint', 'blackpoint'].every(function(k) {
                return ['red', 'green', 'blue'].every(function(c) {
                    return typeof g[k][c] === 'number' && g[k][c] >= 0 && g[k][c] <= 1
                })
            })
            """)
        #expect(!harness.hasException)
    }

    @Test("setGamma() throws for a whitepoint that isn't an object", .disabled(if: !hasScreens(), "No screens available"))
    func testSetGammaRejectsBadWhitepoint() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("hs.screen.primary().setGamma('white')")
        harness.expectException()
    }

    @Test("setGamma() throws for a blackpoint with a non-number channel", .disabled(if: !hasScreens(), "No screens available"))
    func testSetGammaRejectsBadBlackpoint() {
        let harness = JSTestHarness()
        harness.loadModule(HSScreenModule.self, as: "screen")

        harness.eval("hs.screen.primary().setGamma({red: 1}, {red: 'dark'})")
        harness.expectException()
    }

    /// These change the display's colours, so they only run in a VM (see `canChangeGamma()`)
    @Suite("hs.screen gamma changes", .serialized, .disabled(if: !canChangeGamma(), "Only changes gamma in a VM"))
    struct HSScreenGammaChangeTests {
        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSScreenModule.self, as: "screen")
            return harness
        }

        @Test("getGamma() reads back what setGamma() applied")
        func testSetGammaRoundTrip() throws {
            let harness = makeHarness()
            defer { harness.eval("hs.screen.restoreGamma()") }

            try #require(harness.evalBool("hs.screen.primary().setGamma({red: 1, green: 0.5, blue: 0.25}, {red: 0.1, green: 0, blue: 0.2})") == true,
                         "The display must accept the transfer table")
            harness.eval("var g = hs.screen.primary().getGamma()")
            #expect(harness.evalDouble("g.whitepoint.green") == 0.5)
            #expect(harness.evalDouble("g.whitepoint.blue") == 0.25)
            #expect(abs((harness.evalDouble("g.blackpoint.red") ?? -1) - 0.1) < 0.001)
            #expect(abs((harness.evalDouble("g.blackpoint.blue") ?? -1) - 0.2) < 0.001)
            #expect(!harness.hasException)
        }

        @Test("setGamma() defaults missing channels and clamps out-of-range ones")
        func testSetGammaDefaultsAndClamps() throws {
            let harness = makeHarness()
            defer { harness.eval("hs.screen.restoreGamma()") }

            try #require(harness.evalBool("hs.screen.primary().setGamma({green: 2, blue: -1})") == true,
                         "The display must accept the transfer table")
            harness.eval("var g = hs.screen.primary().getGamma()")
            #expect(harness.evalDouble("g.whitepoint.red") == 1)
            #expect(harness.evalDouble("g.whitepoint.green") == 1)
            #expect(harness.evalDouble("g.whitepoint.blue") == 0)
            #expect(harness.evalDouble("g.blackpoint.red") == 0)
            #expect(!harness.hasException)
        }

        @Test("restoreGamma() puts back the original colours")
        func testRestoreGamma() throws {
            let harness = makeHarness()
            harness.eval("var before = hs.screen.primary().getGamma()")
            try #require(harness.evalBool("hs.screen.primary().setGamma({red: 0, green: 0, blue: 0}, {red: 0, green: 0, blue: 0})") == true,
                         "The display must accept the transfer table")
            #expect(harness.evalDouble("hs.screen.primary().getGamma().whitepoint.red") == 0)

            harness.eval("hs.screen.restoreGamma()")
            harness.expectTrue("""
                (function() {
                    var after = hs.screen.primary().getGamma();
                    return ['whitepoint', 'blackpoint'].every(function(k) {
                        return ['red', 'green', 'blue'].every(function(c) { return after[k][c] === before[k][c] })
                    })
                })()
                """)
            #expect(!harness.hasException)
        }

        @Test("Shutting the module down (a reload) restores the colours")
        func testShutdownRestoresGamma() throws {
            let displayID = CGMainDisplayID()
            autoreleasepool {
                let harness = makeHarness()
                #expect(harness.evalBool("hs.screen.primary().setGamma({red: 0.3, green: 0.3, blue: 0.3})") == true)
                harness.shutdownForLeakTest()
            }
            let whitepoint = try #require(HSGamma.shared.gamma(for: displayID)?.whitepoint)
            #expect(whitepoint == HSGamma.Point.white)
        }

        // MARK: Displays coming and going

        // These pass made-up lists of online displays to displaysChanged(online:), which is what
        // HSGamma does with the real list after a display configuration change

        private static let halfGrey = HSGamma.Setting(whitepoint: HSGamma.Point(red: 0.5, green: 0.5, blue: 0.5),
                                                      blackpoint: .black)

        private func whiteRed(_ displayID: CGDirectDisplayID) throws -> CGGammaValue {
            try #require(HSGamma.shared.gamma(for: displayID)).whitepoint.red
        }

        @Test("A display that stays connected keeps its gamma, without it compounding")
        func testStayingDisplayKeepsGamma() throws {
            defer { HSGamma.shared.restore(always: true) }
            let displayID = CGMainDisplayID()
            let uuid = try #require(HSGamma.uuid(of: displayID))
            try #require(HSGamma.shared.set(Self.halfGrey, for: displayID))

            let online = [HSGamma.OnlineDisplay(displayID: displayID, uuid: uuid)]
            HSGamma.shared.displaysChanged(online: online)
            HSGamma.shared.displaysChanged(online: online)
            #expect(try whiteRed(displayID) == 0.5)
        }

        @Test("A display that's reconnected gets its gamma again, scaled from its own table")
        func testReconnectedDisplayGetsGammaAgain() throws {
            defer { HSGamma.shared.restore(always: true) }
            let displayID = CGMainDisplayID()
            let uuid = try #require(HSGamma.uuid(of: displayID))
            try #require(HSGamma.shared.set(Self.halfGrey, for: displayID))

            HSGamma.shared.displaysChanged(online: [])  // unplugged
            CGDisplayRestoreColorSyncSettings()          // a reconnected display shows its own table
            HSGamma.shared.displaysChanged(online: [HSGamma.OnlineDisplay(displayID: displayID, uuid: uuid)])
            #expect(try whiteRed(displayID) == 0.5)
        }

        @Test("A display that's reconnected with a different ID gets its gamma again",
              .disabled(if: OnlineDisplays.count < 2, "Needs a second display to stand in for the new ID"))
        func testDisplayWithNewIDGetsGamma() throws {
            defer { HSGamma.shared.restore(always: true) }
            let oldID = CGMainDisplayID()
            let newID = try #require(OnlineDisplays.ids.first { $0 != oldID })
            let uuid = try #require(HSGamma.uuid(of: oldID))
            try #require(HSGamma.shared.set(Self.halfGrey, for: oldID))

            HSGamma.shared.displaysChanged(online: [])
            CGDisplayRestoreColorSyncSettings()
            HSGamma.shared.displaysChanged(online: [HSGamma.OnlineDisplay(displayID: newID, uuid: uuid)])
            #expect(try whiteRed(newID) == 0.5)
        }

        @Test("A different display that reuses a disconnected display's ID doesn't get its gamma")
        func testReusedIDDoesNotGetGamma() throws {
            defer { HSGamma.shared.restore(always: true) }
            let displayID = CGMainDisplayID()
            try #require(HSGamma.shared.set(Self.halfGrey, for: displayID))

            HSGamma.shared.displaysChanged(online: [])
            CGDisplayRestoreColorSyncSettings()
            HSGamma.shared.displaysChanged(online: [HSGamma.OnlineDisplay(displayID: displayID, uuid: "SOME-OTHER-DISPLAY")])
            #expect(try whiteRed(displayID) == 1)
        }

        // Identical displays without serial numbers can share a UUID. These give real displays a
        // made-up shared one

        private static let quarterGrey = HSGamma.Setting(whitepoint: HSGamma.Point(red: 0.25, green: 0.25, blue: 0.25),
                                                         blackpoint: .black)

        @Test("Two displays sharing a UUID each keep their own gamma",
              .disabled(if: OnlineDisplays.count < 2, "Needs two displays"))
        func testSharedUUIDDisplaysKeepOwnGamma() throws {
            defer { HSGamma.shared.restore(always: true) }
            let ids = OnlineDisplays.ids
            try #require(HSGamma.shared.set(Self.halfGrey, for: ids[0], uuid: "TWIN"))
            try #require(HSGamma.shared.set(Self.quarterGrey, for: ids[1], uuid: "TWIN"))

            CGDisplayRestoreColorSyncSettings()  // as after a wake
            HSGamma.shared.displaysChanged(online: [HSGamma.OnlineDisplay(displayID: ids[0], uuid: "TWIN"),
                                                    HSGamma.OnlineDisplay(displayID: ids[1], uuid: "TWIN")])
            #expect(try whiteRed(ids[0]) == 0.5)
            #expect(try whiteRed(ids[1]) == 0.25)
        }

        @Test("Unplugging one of two displays sharing a UUID doesn't move its gamma to the other",
              .disabled(if: OnlineDisplays.count < 2, "Needs two displays"))
        func testSharedUUIDGammaDoesNotMove() throws {
            defer { HSGamma.shared.restore(always: true) }
            let ids = OnlineDisplays.ids
            try #require(HSGamma.shared.set(Self.halfGrey, for: ids[0], uuid: "TWIN"))
            HSGamma.shared.displaysChanged(online: [HSGamma.OnlineDisplay(displayID: ids[0], uuid: "TWIN"),
                                                    HSGamma.OnlineDisplay(displayID: ids[1], uuid: "TWIN")])

            HSGamma.shared.displaysChanged(online: [HSGamma.OnlineDisplay(displayID: ids[1], uuid: "TWIN")])
            #expect(try whiteRed(ids[1]) == 1)
        }

        @Test("A new display can't tell which of two unplugged displays sharing its UUID it is, so gets neither's gamma",
              .disabled(if: OnlineDisplays.count < 3, "Needs three displays"))
        func testAmbiguousReturnGetsNoGamma() throws {
            defer { HSGamma.shared.restore(always: true) }
            let ids = OnlineDisplays.ids
            try #require(HSGamma.shared.set(Self.halfGrey, for: ids[0], uuid: "TWIN"))
            try #require(HSGamma.shared.set(Self.quarterGrey, for: ids[1], uuid: "TWIN"))

            HSGamma.shared.displaysChanged(online: [])
            CGDisplayRestoreColorSyncSettings()
            HSGamma.shared.displaysChanged(online: [HSGamma.OnlineDisplay(displayID: ids[2], uuid: "TWIN")])
            #expect(try whiteRed(ids[2]) == 1)
        }

        @Test("setGamma() on a display that's back with a new ID, before the change is noticed, doesn't save it twice",
              .disabled(if: OnlineDisplays.count < 3, "Needs three displays"))
        func testSetGammaBeforeReconnectIsNoticed() throws {
            let ids = OnlineDisplays.ids
            defer {
                HSGamma.shared.currentDisplays = { HSGamma.onlineDisplays() }
                HSGamma.shared.restore(always: true)
            }
            try #require(HSGamma.shared.set(Self.halfGrey, for: ids[0], uuid: "MONITOR"))
            HSGamma.shared.displaysChanged(online: [HSGamma.OnlineDisplay(displayID: ids[0], uuid: "MONITOR")])

            // The monitor comes back as ids[1], and a `change` watcher sets its gamma before
            // HSGamma hears about it
            HSGamma.shared.currentDisplays = { [HSGamma.OnlineDisplay(displayID: ids[1], uuid: "MONITOR")] }
            try #require(HSGamma.shared.set(Self.quarterGrey, for: ids[1], uuid: "MONITOR"))

            // If that saved a second entry, two would be waiting now, and neither could be applied
            HSGamma.shared.displaysChanged(online: [])
            CGDisplayRestoreColorSyncSettings()
            HSGamma.shared.displaysChanged(online: [HSGamma.OnlineDisplay(displayID: ids[2], uuid: "MONITOR")])
            #expect(try whiteRed(ids[2]) == 0.25)
        }

        @Test("setGamma() on one of two displays sharing a UUID that appear together keeps the unplugged one's gamma",
              .disabled(if: OnlineDisplays.count < 3, "Needs three displays"))
        func testSetGammaWithTwoAppearedKeepsSavedGamma() throws {
            let ids = OnlineDisplays.ids
            defer {
                HSGamma.shared.currentDisplays = { HSGamma.onlineDisplays() }
                HSGamma.shared.restore(always: true)
            }
            try #require(HSGamma.shared.set(Self.halfGrey, for: ids[0], uuid: "MONITOR"))
            HSGamma.shared.displaysChanged(online: [HSGamma.OnlineDisplay(displayID: ids[0], uuid: "MONITOR")])

            // Two displays with the monitor's UUID appear while it's unplugged, and a `change`
            // watcher sets one's gamma before HSGamma hears about them. Neither can be told to be
            // the unplugged monitor, so its setting must be kept
            HSGamma.shared.currentDisplays = {
                [HSGamma.OnlineDisplay(displayID: ids[1], uuid: "MONITOR"), HSGamma.OnlineDisplay(displayID: ids[2], uuid: "MONITOR")]
            }
            try #require(HSGamma.shared.set(Self.quarterGrey, for: ids[1], uuid: "MONITOR"))

            CGDisplayRestoreColorSyncSettings()
            HSGamma.shared.displaysChanged(online: [HSGamma.OnlineDisplay(displayID: ids[0], uuid: "MONITOR"),
                                                    HSGamma.OnlineDisplay(displayID: ids[1], uuid: "MONITOR")])
            #expect(try whiteRed(ids[0]) == 0.5)
            #expect(try whiteRed(ids[1]) == 0.25)
        }

        @Test("A returning display whose table can't be read at first gets its gamma on the next pass",
              .disabled(if: OnlineDisplays.count < 2, "Needs a second display to stand in for the new ID"))
        func testReturningDisplayRetriesUnreadableTable() throws {
            let ids = OnlineDisplays.ids
            defer {
                HSGamma.shared.canReadReturningTable = { _ in true }
                HSGamma.shared.restore(always: true)
            }
            try #require(HSGamma.shared.set(Self.halfGrey, for: ids[0], uuid: "MONITOR"))
            HSGamma.shared.displaysChanged(online: [])
            CGDisplayRestoreColorSyncSettings()

            let returned = [HSGamma.OnlineDisplay(displayID: ids[1], uuid: "MONITOR")]
            HSGamma.shared.canReadReturningTable = { _ in false }
            HSGamma.shared.displaysChanged(online: returned)
            #expect(try whiteRed(ids[1]) == 1)

            HSGamma.shared.canReadReturningTable = { _ in true }
            HSGamma.shared.displaysChanged(online: returned)  // the delayed pass
            #expect(try whiteRed(ids[1]) == 0.5)
        }
    }
}
