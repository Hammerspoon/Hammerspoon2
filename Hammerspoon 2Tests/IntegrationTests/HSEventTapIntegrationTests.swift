//
//  HSEventTapIntegrationTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
import ApplicationServices
import Carbon
import AppKit
@testable import Hammerspoon_2

@Suite("hs.eventtap tests")
struct HSEventTapTests {

    // MARK: - Suite 1: API structure

    @Suite("hs.eventtap API structure tests")
    struct HSEventTapStructureTests {

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSEventTapModule.self, as: "eventtap")
            return harness
        }

        // MARK: Constants

        @Test("eventTypes is an object")
        func testEventTypesIsObject() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.eventTypes") == "object")
        }

        @Test("eventTypes.keyDown is a number")
        func testEventTypesKeyDownIsNumber() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.eventTypes.keyDown") == "number")
        }

        @Test("eventTypes.keyUp is a number")
        func testEventTypesKeyUpIsNumber() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.eventTypes.keyUp") == "number")
        }

        @Test("eventTypes.leftMouseDown is a number")
        func testEventTypesLeftMouseDownIsNumber() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.eventTypes.leftMouseDown") == "number")
        }

        @Test("eventTypes.scrollWheel is a number")
        func testEventTypesScrollWheelIsNumber() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.eventTypes.scrollWheel") == "number")
        }

        @Test("modifierFlags is an object")
        func testModifierFlagsIsObject() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.modifierFlags") == "object")
        }

        @Test("modifierFlags.cmd is a number")
        func testModifierFlagsCmdIsNumber() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.modifierFlags.cmd") == "number")
        }

        @Test("modifierFlags.shift is a number")
        func testModifierFlagsShiftIsNumber() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.modifierFlags.shift") == "number")
        }

        @Test("modifierFlags.leftCmd is a number")
        func testModifierFlagsLeftCmdIsNumber() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.modifierFlags.leftCmd") == "number")
        }

        @Test("modifierFlags.rightCmd is a number")
        func testModifierFlagsRightCmdIsNumber() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.modifierFlags.rightCmd") == "number")
        }

        @Test("modifierFlags.leftAlt is a number")
        func testModifierFlagsLeftAltIsNumber() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.modifierFlags.leftAlt") == "number")
        }

        @Test("modifierFlags.rightAlt is a number")
        func testModifierFlagsRightAltIsNumber() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.modifierFlags.rightAlt") == "number")
        }

        @Test("modifierFlags.leftCtrl is a number")
        func testModifierFlagsLeftCtrlIsNumber() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.modifierFlags.leftCtrl") == "number")
        }

        @Test("modifierFlags.rightCtrl is a number")
        func testModifierFlagsRightCtrlIsNumber() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.modifierFlags.rightCtrl") == "number")
        }

        @Test("consume is a boolean")
        func testConsumeIsBoolean() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.consume") == "boolean")
        }

        @Test("emit is a boolean")
        func testEmitIsBoolean() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.emit") == "boolean")
        }

        // MARK: Watcher management

        @Test("addWatcher is a function")
        func testAddWatcherIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.addWatcher") == "function")
        }

        @Test("removeWatcher is a function")
        func testRemoveWatcherIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.removeWatcher") == "function")
        }

        // MARK: Event constructors

        @Test("makeKeyEvent is a function")
        func testMakeKeyEventIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.makeKeyEvent") == "function")
        }

        @Test("makeKeyEventWithCode is a function")
        func testMakeKeyEventWithCodeIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.makeKeyEventWithCode") == "function")
        }

        @Test("makeMouseEvent is a function")
        func testMakeMouseEventIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.makeMouseEvent") == "function")
        }

        @Test("makeScrollWheelEvent is a function")
        func testMakeScrollWheelEventIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.makeScrollWheelEvent") == "function")
        }

        // MARK: Convenience senders

        @Test("keyStroke is a function")
        func testKeyStrokeIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.keyStroke") == "function")
        }

        @Test("keyStrokes is a function")
        func testKeyStrokesIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.keyStrokes") == "function")
        }

        @Test("keyStrokesAsync is a function")
        func testKeyStrokesAsyncIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.keyStrokesAsync") == "function")
        }

        @Test("leftClick is a function")
        func testLeftClickIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.leftClick") == "function")
        }

        @Test("rightClick is a function")
        func testRightClickIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.rightClick") == "function")
        }

        @Test("doubleLeftClick is a function")
        func testDoubleLeftClickIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.doubleLeftClick") == "function")
        }

        @Test("middleClick is a function")
        func testMiddleClickIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.middleClick") == "function")
        }

        @Test("scrollWheel is a function")
        func testScrollWheelIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.scrollWheel") == "function")
        }

        // MARK: System state

        @Test("currentModifiers is a function")
        func testCurrentModifiersIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.currentModifiers") == "function")
        }

        @Test("checkMouseButtons is a function")
        func testCheckMouseButtonsIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.checkMouseButtons") == "function")
        }

        @Test("mouseLocation is a function")
        func testMouseLocationIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.mouseLocation") == "function")
        }

        @Test("doubleClickInterval is a function")
        func testDoubleClickIntervalIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.doubleClickInterval") == "function")
        }

        @Test("keyRepeatDelay is a function")
        func testKeyRepeatDelayIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.keyRepeatDelay") == "function")
        }

        @Test("keyRepeatInterval is a function")
        func testKeyRepeatIntervalIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.keyRepeatInterval") == "function")
        }

        @Test("isSecureInputEnabled is a function")
        func testIsSecureInputEnabledIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.isSecureInputEnabled") == "function")
        }

        @Test("secureInputPID is a function")
        func testSecureInputPIDIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.secureInputPID") == "function")
        }

        @Test("makeSystemKeyEvent is a function")
        func testMakeSystemKeyEventIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.makeSystemKeyEvent") == "function")
        }

        @Test("systemKeyStroke is a function")
        func testSystemKeyStrokeIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.systemKeyStroke") == "function")
        }

        @Test("systemKeys is an object")
        func testSystemKeysIsObject() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.systemKeys") == "object")
        }

        @Test("eventTypes.systemDefined is the NX_SYSDEFINED type")
        func testEventTypesSystemDefined() {
            #expect(makeHarness().evalInt("hs.eventtap.eventTypes.systemDefined") == 14)
        }

        // MARK: Event object API

        @Test("event.post is a function")
        func testEventPostIsFunction() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('a', true)")
            #expect(harness.evalTypeOf("evt.post") == "function")
            #expect(!harness.hasException)
        }
    }

    // MARK: - Suite 2: Behaviour / pure calculations

    @Suite("hs.eventtap behaviour tests")
    struct HSEventTapBehaviourTests {

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSEventTapModule.self, as: "eventtap")
            return harness
        }

        // MARK: Consume / emit constants

        @Test("consume equals false")
        func testConsumeEqualsFalse() {
            #expect(makeHarness().evalBool("hs.eventtap.consume") == false)
        }

        @Test("emit equals true")
        func testEmitEqualsTrue() {
            #expect(makeHarness().evalBool("hs.eventtap.emit") == true)
        }

        @Test("consume and emit are different values")
        func testConsumeAndEmitDiffer() {
            makeHarness().expectTrue("hs.eventtap.consume !== hs.eventtap.emit")
        }

        // MARK: Event type constants

        @Test("keyDown and keyUp have different values")
        func testKeyDownKeyUpDiffer() {
            makeHarness().expectTrue(
                "hs.eventtap.eventTypes.keyDown !== hs.eventtap.eventTypes.keyUp"
            )
        }

        @Test("leftMouseDown and rightMouseDown have different values")
        func testMouseDownsDiffer() {
            makeHarness().expectTrue(
                "hs.eventtap.eventTypes.leftMouseDown !== hs.eventtap.eventTypes.rightMouseDown"
            )
        }

        @Test("modifierFlags cmd and shift have different values")
        func testModifierFlagsDiffer() {
            makeHarness().expectTrue(
                "hs.eventtap.modifierFlags.cmd !== hs.eventtap.modifierFlags.shift"
            )
        }

        @Test("leftCmd and rightCmd have different values")
        func testLeftCmdRightCmdDiffer() {
            makeHarness().expectTrue(
                "hs.eventtap.modifierFlags.leftCmd !== hs.eventtap.modifierFlags.rightCmd"
            )
        }

        @Test("leftAlt and rightAlt have different values")
        func testLeftAltRightAltDiffer() {
            makeHarness().expectTrue(
                "hs.eventtap.modifierFlags.leftAlt !== hs.eventtap.modifierFlags.rightAlt"
            )
        }

        @Test("leftCtrl and rightCtrl have different values")
        func testLeftCtrlRightCtrlDiffer() {
            makeHarness().expectTrue(
                "hs.eventtap.modifierFlags.leftCtrl !== hs.eventtap.modifierFlags.rightCtrl"
            )
        }

        // MARK: makeKeyEvent

        @Test("makeKeyEvent returns an object for a valid key")
        func testMakeKeyEventReturnsObject() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('a', true)")
            harness.expectTrue("typeof evt === 'object' && evt !== null")
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent sets the correct event type for keyDown")
        func testMakeKeyEventTypeIsKeyDown() throws {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('a', true)")
            let eventType = try #require(harness.evalInt("evt.code"))
            let keyDownType = try #require(harness.evalInt("hs.eventtap.eventTypes.keyDown"))
            #expect(eventType == keyDownType)
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent sets the correct event type for keyUp")
        func testMakeKeyEventTypeIsKeyUp() throws {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('a', false)")
            let eventType = try #require(harness.evalInt("evt.code"))
            let keyUpType = try #require(harness.evalInt("hs.eventtap.eventTypes.keyUp"))
            #expect(eventType == keyUpType)
            #expect(!harness.hasException)
        }

        @Test("name gives the eventTypes name of the event's code")
        func testEventNameMatchesEventTypes() {
            let harness = makeHarness()
            harness.eval("var down = hs.eventtap.makeKeyEvent('a', true)")
            harness.eval("var up = hs.eventtap.makeKeyEvent('a', false)")
            harness.eval("var click = hs.eventtap.makeMouseEvent(hs.eventtap.eventTypes.leftMouseDown, 400, 300, 0)")
            #expect(harness.evalString("down.name") == "keyDown")
            #expect(harness.evalString("up.name") == "keyUp")
            #expect(harness.evalString("click.name") == "leftMouseDown")
            harness.expectTrue("hs.eventtap.eventTypes[down.name] === down.code")
            harness.expectTrue("down.type === undefined")
            #expect(!harness.hasException)
        }

        @Test("sourcePID of an event made by Hammerspoon is Hammerspoon's own PID")
        func testSourcePIDOfConstructedEvent() {
            let harness = makeHarness()
            harness.eval("var key = hs.eventtap.makeKeyEvent('a', true)")
            harness.eval("var click = hs.eventtap.makeMouseEvent(hs.eventtap.eventTypes.leftMouseDown, 400, 300, 0)")
            let ownPID = Int(ProcessInfo.processInfo.processIdentifier)
            #expect(harness.evalInt("key.sourcePID") == ownPID)
            #expect(harness.evalInt("click.sourcePID") == ownPID)
            #expect(harness.evalInt("key.duplicate().sourcePID") == ownPID)
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent sets a non-zero keyCode for 'a'")
        func testMakeKeyEventKeyCodeForA() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('a', true)")
            #expect(harness.evalTypeOf("evt.keyCode") == "number")
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent returns null for unknown key")
        func testMakeKeyEventUnknownKeyReturnsNull() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('xyzzy_nonexistent_key', true)")
            harness.expectTrue("evt === null || evt === undefined")
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent with 'space' returns an object")
        func testMakeKeyEventSpace() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('space', true)")
            harness.expectTrue("evt !== null && evt !== undefined")
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent with 'return' returns an object")
        func testMakeKeyEventReturn() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('return', true)")
            harness.expectTrue("evt !== null && evt !== undefined")
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent with symbol word alias 'minus' returns an object")
        func testMakeKeyEventMinus() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('minus', true)")
            harness.expectTrue("evt !== null && evt !== undefined")
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent 'minus' and '-' produce the same keyCode")
        func testMakeKeyEventMinusAliasMatchesChar() throws {
            let harness = makeHarness()
            harness.eval("""
                var evt1 = hs.eventtap.makeKeyEvent('minus', true)
                var evt2 = hs.eventtap.makeKeyEvent('-', true)
            """)
            let keyCode1 = try #require(harness.evalInt("evt1.keyCode"))
            let keyCode2 = try #require(harness.evalInt("evt2.keyCode"))
            #expect(keyCode1 == keyCode2)
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent accepts a numeric key code, including 0-9 (issue #270)")
        func testMakeKeyEventNumericKeyCode() {
            let harness = makeHarness()
            harness.eval("var evt0 = hs.eventtap.makeKeyEvent(0, true); var evt13 = hs.eventtap.makeKeyEvent(13, true)")
            #expect(harness.evalInt("evt0.keyCode") == 0)
            #expect(harness.evalInt("evt13.keyCode") == 13)
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent treats a digit string as a character, not a key code")
        func testMakeKeyEventDigitString() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('0', true)")
            #expect(harness.evalInt("evt.keyCode") == KeyboardLayout.shared.keyCodes.keyCode(forName: "0"))
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent resolves characters through the current layout")
        func testMakeKeyEventFollowsLayout() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('w', true)")
            #expect(harness.evalInt("evt.keyCode") == KeyboardLayout.shared.keyCodes.keyCode(forName: "w"))
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent returns null for a key that is neither a name nor a key code")
        func testMakeKeyEventRejectsBoolean() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent(true, true)")
            harness.expectTrue("evt === null || evt === undefined")
            #expect(!harness.hasException)
        }

        // MARK: makeKeyEventWithCode

        @Test("makeKeyEventWithCode returns an object")
        func testMakeKeyEventWithCodeReturnsObject() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEventWithCode(0, true)")
            harness.expectTrue("typeof evt === 'object' && evt !== null")
            #expect(!harness.hasException)
        }

        @Test("makeKeyEventWithCode sets the keyCode correctly")
        func testMakeKeyEventWithCodeSetsKeyCode() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEventWithCode(36, true)")
            #expect(harness.evalInt("evt.keyCode") == 36)
            #expect(!harness.hasException)
        }

        // MARK: Event properties

        @Test("event keyCode can be read and written")
        func testEventKeyCodeGetSet() {
            let harness = makeHarness()
            harness.eval("""
                var evt = hs.eventtap.makeKeyEvent('a', true)
                evt.keyCode = 42
            """)
            #expect(harness.evalInt("evt.keyCode") == 42)
            #expect(!harness.hasException)
        }

        @Test("event rawFlags can be read and written")
        func testEventRawFlagsGetSet() throws {
            let harness = makeHarness()
            harness.eval("""
                var evt = hs.eventtap.makeKeyEvent('a', true)
                evt.rawFlags = hs.eventtap.modifierFlags.cmd
            """)
            let rawFlags = try #require(harness.evalInt("evt.rawFlags"))
            let cmdFlag = try #require(harness.evalInt("hs.eventtap.modifierFlags.cmd"))
            #expect(rawFlags == cmdFlag)
            #expect(!harness.hasException)
        }

        @Test("event flags returns an array")
        func testEventFlagsReturnsArray() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('a', true)")
            harness.expectTrue("Array.isArray(evt.flags)")
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent applies the modifiers it's given")
        func testMakeKeyEventWithModifiers() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('a', true, ['cmd', 'shift'])")
            harness.expectTrue("evt.flags.includes('cmd') && evt.flags.includes('shift')")
            harness.expectTrue("!evt.flags.includes('alt') && !evt.flags.includes('ctrl')")
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent with an empty modifier list has no modifiers")
        func testMakeKeyEventWithNoModifiers() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('a', true, [])")
            #expect(harness.evalInt("evt.flags.length") == 0)
            #expect(!harness.hasException)
        }

        @Test("makeKeyEvent still works without a modifier list")
        func testMakeKeyEventWithoutModifierList() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('a', true)")
            harness.expectTrue("evt !== null && Array.isArray(evt.flags)")
            #expect(!harness.hasException)
        }

        @Test("makeKeyEventWithCode applies the modifiers it's given")
        func testMakeKeyEventWithCodeWithModifiers() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEventWithCode(15, false, ['rightCmd'])")
            #expect(harness.evalInt("evt.keyCode") == 15)
            harness.expectTrue("evt.flags.includes('cmd') && evt.flags.includes('rightCmd')")
            harness.expectTrue("!evt.flags.includes('leftCmd')")
            #expect(!harness.hasException)
        }

        @Test("event flags can be set from modifier names")
        func testEventFlagsSettable() {
            let harness = makeHarness()
            harness.eval("""
                var evt = hs.eventtap.makeKeyEvent('a', true, [])
                evt.flags = ['cmd', 'alt']
            """)
            harness.expectTrue("evt.flags.includes('cmd') && evt.flags.includes('alt')")
            #expect(harness.evalInt("evt.rawFlags & hs.eventtap.modifierFlags.cmd") != 0)

            harness.eval("evt.flags = []")
            #expect(harness.evalInt("evt.flags.length") == 0)
            #expect(!harness.hasException)
        }

        @Test("setting event flags replaces the modifiers but keeps other flag bits")
        func testEventFlagsSetterKeepsOtherBits() throws {
            let harness = makeHarness()
            let nonCoalesced = Int(CGEventFlags.maskNonCoalesced.rawValue)
            harness.eval("""
                var evt = hs.eventtap.makeKeyEvent('a', true, [])
                evt.rawFlags = \(nonCoalesced) | hs.eventtap.modifierFlags.leftCmd
                evt.flags = ['shift']
            """)
            let rawFlags = try #require(harness.evalInt("evt.rawFlags"))
            let shift = try #require(harness.evalInt("hs.eventtap.modifierFlags.shift"))
            #expect(rawFlags == nonCoalesced | shift)
            #expect(!harness.hasException)
        }

        @Test("keyStroke with an unknown key and an app does nothing without throwing")
        func testKeyStrokeToAppWithUnknownKey() {
            let harness = makeHarness()
            harness.context.setObject(HSApplication(runningApplication: .current),
                                      forKeyedSubscript: "selfApp" as NSString)
            harness.eval("hs.eventtap.keyStroke(['cmd'], 'notakey', selfApp)")
            #expect(!harness.hasException)
        }

        @Test("event location returns object with x and y")
        func testEventLocationHasXAndY() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeMouseEvent(hs.eventtap.eventTypes.leftMouseDown, 100, 200, 0)")
            #expect(harness.evalTypeOf("evt.location") == "object")
            #expect(harness.evalTypeOf("evt.location.x") == "number")
            #expect(harness.evalTypeOf("evt.location.y") == "number")
            #expect(!harness.hasException)
        }

        @Test("event location can be modified")
        func testEventLocationCanBeModified() {
            let harness = makeHarness()
            harness.eval("""
                var evt = hs.eventtap.makeMouseEvent(hs.eventtap.eventTypes.mouseMoved, 0, 0, 0)
                evt.location = {x: 150, y: 250}
            """)
            #expect(harness.evalInt("evt.location.x") == 150)
            #expect(harness.evalInt("evt.location.y") == 250)
            #expect(!harness.hasException)
        }

        // MARK: makeMouseEvent

        @Test("makeMouseEvent returns an object for leftMouseDown")
        func testMakeMouseEventReturnsObject() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeMouseEvent(hs.eventtap.eventTypes.leftMouseDown, 400, 300, 0)")
            harness.expectTrue("typeof evt === 'object' && evt !== null")
            #expect(!harness.hasException)
        }

        @Test("makeMouseEvent sets the correct event type")
        func testMakeMouseEventType() throws {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeMouseEvent(hs.eventtap.eventTypes.leftMouseDown, 400, 300, 0)")
            let eventType = try #require(harness.evalInt("evt.code"))
            let leftMouseDownType = try #require(harness.evalInt("hs.eventtap.eventTypes.leftMouseDown"))
            #expect(eventType == leftMouseDownType)
            #expect(!harness.hasException)
        }

        @Test("makeMouseEvent preserves Hammerspoon coordinates in location")
        func testMakeMouseEventCoordinates() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeMouseEvent(hs.eventtap.eventTypes.leftMouseDown, 123, 456, 0)")
            #expect(harness.evalInt("evt.location.x") == 123)
            #expect(harness.evalInt("evt.location.y") == 456)
            #expect(!harness.hasException)
        }

        // MARK: makeScrollWheelEvent

        @Test("makeScrollWheelEvent returns an object")
        func testMakeScrollWheelEventReturnsObject() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeScrollWheelEvent(0, 3, 500, 400)")
            harness.expectTrue("typeof evt === 'object' && evt !== null")
            #expect(!harness.hasException)
        }

        @Test("makeScrollWheelEvent has scroll event type")
        func testMakeScrollWheelEventType() throws {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeScrollWheelEvent(0, 3, 500, 400)")
            let eventType = try #require(harness.evalInt("evt.code"))
            let scrollWheelType = try #require(harness.evalInt("hs.eventtap.eventTypes.scrollWheel"))
            #expect(eventType == scrollWheelType)
            #expect(!harness.hasException)
        }

        @Test("isContinuousScroll is false for a line-based scroll wheel event")
        func testMakeScrollWheelEventIsNotContinuous() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeScrollWheelEvent(0, 3, 500, 400)")
            #expect(harness.evalBool("evt.isContinuousScroll") == false)
            #expect(!harness.hasException)
        }

        @Test("isContinuousScroll is true for a scroll wheel event from a continuous device")
        func testIsContinuousScrollForContinuousEvent() throws {
            let harness = makeHarness()
            let cgEvent = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                               wheelCount: 1, wheel1: 10, wheel2: 0, wheel3: 0))
            // Set the field explicitly, as a trackpad would, rather than relying on how
            // CoreGraphics fills it in for synthesised pixel events.
            cgEvent.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            harness.context.setObject(HSEventTapEvent(cgEvent: cgEvent), forKeyedSubscript: "evt" as NSString)
            #expect(harness.evalBool("evt.isContinuousScroll") == true)
            #expect(harness.evalBool("evt.duplicate().isContinuousScroll") == true)
            #expect(!harness.hasException)
        }

        @Test("isContinuousScroll is false for events that aren't scroll wheel events")
        func testIsContinuousScrollForNonScrollEvent() {
            let harness = makeHarness()
            harness.eval("var key = hs.eventtap.makeKeyEvent('a', true)")
            harness.eval("var click = hs.eventtap.makeMouseEvent(hs.eventtap.eventTypes.leftMouseDown, 400, 300, 0)")
            #expect(harness.evalBool("key.isContinuousScroll") == false)
            #expect(harness.evalBool("click.isContinuousScroll") == false)
            #expect(!harness.hasException)
        }

        // MARK: isRepeat

        @Test("isRepeat is false for a new key press")
        func testIsRepeatFalseForNewKeyPress() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('a', true)")
            #expect(harness.evalBool("evt.isRepeat") == false)
            #expect(!harness.hasException)
        }

        @Test("isRepeat is true for an auto-repeated key down")
        func testIsRepeatTrueForAutorepeat() throws {
            let harness = makeHarness()
            let cgEvent = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true))
            // Set the field as macOS does for the key downs it repeats while a key is held.
            cgEvent.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
            harness.context.setObject(HSEventTapEvent(cgEvent: cgEvent), forKeyedSubscript: "evt" as NSString)
            #expect(harness.evalBool("evt.isRepeat") == true)
            #expect(harness.evalBool("evt.duplicate().isRepeat") == true)
            #expect(!harness.hasException)
        }

        @Test("isRepeat is false for events that aren't key down events")
        func testIsRepeatFalseForNonKeyDownEvent() {
            let harness = makeHarness()
            harness.eval("var up = hs.eventtap.makeKeyEvent('a', false)")
            harness.eval("var click = hs.eventtap.makeMouseEvent(hs.eventtap.eventTypes.leftMouseDown, 400, 300, 0)")
            #expect(harness.evalBool("up.isRepeat") == false)
            #expect(harness.evalBool("click.isRepeat") == false)
            #expect(!harness.hasException)
        }

        // MARK: Scroll deltas and phases

        @Test("scrollingDeltaX and scrollingDeltaY report a scroll event's line deltas")
        func testScrollingDeltasFromMadeEvent() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeScrollWheelEvent(2, 3, 500, 400)")
            #expect(harness.evalDouble("evt.scrollingDeltaX") == 2)
            #expect(harness.evalDouble("evt.scrollingDeltaY") == 3)
            #expect(!harness.hasException)
        }

        @Test("Negating scrollingDeltaY negates the pixel delta too")
        func testNegatingScrollingDeltaYScalesPixelDelta() throws {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeScrollWheelEvent(0, 3, 500, 400)")
            let pixels = try #require(harness.evalDouble("evt.scrollingPixelDeltaY"))
            #expect(pixels != 0)
            harness.eval("evt.scrollingDeltaY = -evt.scrollingDeltaY")
            #expect(harness.evalDouble("evt.scrollingDeltaY") == -3)
            #expect(harness.evalDouble("evt.scrollingPixelDeltaY") == -pixels)
            #expect(!harness.hasException)
        }

        @Test("Negating scrollingDeltaX negates the pixel delta too")
        func testNegatingScrollingDeltaXScalesPixelDelta() throws {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeScrollWheelEvent(2, 0, 500, 400)")
            let pixels = try #require(harness.evalDouble("evt.scrollingPixelDeltaX"))
            #expect(pixels != 0)
            harness.eval("evt.scrollingDeltaX = -evt.scrollingDeltaX")
            #expect(harness.evalDouble("evt.scrollingDeltaX") == -2)
            #expect(harness.evalDouble("evt.scrollingPixelDeltaX") == -pixels)
            #expect(!harness.hasException)
        }

        @Test("scrollingDeltaY accepts fractional lines, rounding the whole-line field and scaling pixels")
        func testScrollingDeltaYFractional() throws {
            let harness = makeHarness()
            let cgEvent = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line,
                                               wheelCount: 1, wheel1: 2, wheel2: 0, wheel3: 0))
            let pixels = cgEvent.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
            #expect(pixels != 0)
            harness.context.setObject(HSEventTapEvent(cgEvent: cgEvent), forKeyedSubscript: "evt" as NSString)
            harness.eval("evt.scrollingDeltaY = 1.5")
            #expect(harness.evalDouble("evt.scrollingDeltaY") == 1.5)
            // Applications that only read whole lines see the value rounded
            #expect(cgEvent.getIntegerValueField(.scrollWheelEventDeltaAxis1) == 2)
            #expect(cgEvent.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1) == 1.5)
            #expect(cgEvent.getDoubleValueField(.scrollWheelEventPointDeltaAxis1) == (pixels * 0.75).rounded())
            #expect(!harness.hasException)
        }

        @Test("Setting a scroll axis that started at zero gives it line and pixel deltas")
        func testScrollingDeltaFromZeroAxis() throws {
            let harness = makeHarness()
            let cgEvent = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line,
                                               wheelCount: 2, wheel1: 3, wheel2: 0, wheel3: 0))
            harness.context.setObject(HSEventTapEvent(cgEvent: cgEvent), forKeyedSubscript: "evt" as NSString)
            harness.eval("evt.scrollingDeltaX = -2")
            #expect(harness.evalDouble("evt.scrollingDeltaX") == -2)
            #expect(cgEvent.getIntegerValueField(.scrollWheelEventDeltaAxis2) == -2)
            #expect(cgEvent.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2) == -2)
            // There is no old pixel delta to scale, so it's the one CoreGraphics computes for
            // the new line delta, which scrolls the same way
            #expect(cgEvent.getDoubleValueField(.scrollWheelEventPointDeltaAxis2) < 0)
            #expect(!harness.hasException)
        }

        @Test("Non-finite scroll deltas are ignored")
        func testScrollingDeltaNonFinite() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeScrollWheelEvent(0, 3, 500, 400)")
            harness.eval("evt.scrollingDeltaY = NaN; evt.scrollingDeltaY = Infinity")
            #expect(harness.evalDouble("evt.scrollingDeltaY") == 3)
            #expect(!harness.hasException)
        }

        @Test("Setting the scroll pixel deltas changes only the pixel deltas")
        func testSetScrollingPixelDeltas() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeScrollWheelEvent(2, 3, 500, 400)")
            harness.eval("evt.scrollingPixelDeltaX = -12; evt.scrollingPixelDeltaY = 40")
            #expect(harness.evalDouble("evt.scrollingPixelDeltaX") == -12)
            #expect(harness.evalDouble("evt.scrollingPixelDeltaY") == 40)
            #expect(harness.evalDouble("evt.scrollingDeltaX") == 2)
            #expect(harness.evalDouble("evt.scrollingDeltaY") == 3)
            #expect(!harness.hasException)
        }

        @Test("scrollPhase and momentumPhase are null outside a gesture")
        func testScrollPhasesNullOutsideGesture() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeScrollWheelEvent(0, 3, 500, 400)")
            harness.eval("var key = hs.eventtap.makeKeyEvent('a', true)")
            harness.expectTrue("evt.scrollPhase === null && evt.momentumPhase === null")
            harness.expectTrue("key.scrollPhase === null && key.momentumPhase === null")
            #expect(!harness.hasException)
        }

        @Test("scrollPhase names each phase of a scrolling gesture",
              arguments: [(CGScrollPhase.mayBegin, "mayBegin"), (.began, "began"), (.changed, "changed"),
                          (.ended, "ended"), (.cancelled, "cancelled")])
        func testScrollPhaseNames(phase: CGScrollPhase, name: String) throws {
            let harness = makeHarness()
            let cgEvent = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                               wheelCount: 1, wheel1: 10, wheel2: 0, wheel3: 0))
            cgEvent.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
            harness.context.setObject(HSEventTapEvent(cgEvent: cgEvent), forKeyedSubscript: "evt" as NSString)
            #expect(harness.evalString("evt.scrollPhase") == name)
            harness.expectTrue("evt.momentumPhase === null")
            #expect(!harness.hasException)
        }

        @Test("momentumPhase names each phase of momentum scrolling",
              arguments: [(CGMomentumScrollPhase.begin, "began"), (.continuous, "changed"), (.end, "ended")])
        func testMomentumPhaseNames(phase: CGMomentumScrollPhase, name: String) throws {
            let harness = makeHarness()
            let cgEvent = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                               wheelCount: 1, wheel1: 10, wheel2: 0, wheel3: 0))
            cgEvent.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(phase.rawValue))
            harness.context.setObject(HSEventTapEvent(cgEvent: cgEvent), forKeyedSubscript: "evt" as NSString)
            #expect(harness.evalString("evt.momentumPhase") == name)
            harness.expectTrue("evt.scrollPhase === null")
            #expect(!harness.hasException)
        }

        // MARK: Other event fields

        @Test("clickCount reports and sets a mouse event's click count")
        func testClickCount() {
            let harness = makeHarness()
            harness.eval("var click = hs.eventtap.makeMouseEvent(hs.eventtap.eventTypes.leftMouseDown, 400, 300, 0)")
            #expect(harness.evalInt("click.clickCount") == 1)
            harness.eval("click.clickCount = 2")
            #expect(harness.evalInt("click.clickCount") == 2)
            #expect(harness.evalInt("click.duplicate().clickCount") == 2)
            #expect(!harness.hasException)
        }

        @Test("Mouse-only fields are 0 for keyboard events")
        func testMouseFieldsZeroForKeyEvents() {
            let harness = makeHarness()
            harness.eval("var key = hs.eventtap.makeKeyEvent('a', true)")
            #expect(harness.evalInt("key.clickCount") == 0)
            #expect(harness.evalDouble("key.mouseDeltaX") == 0)
            #expect(harness.evalDouble("key.mouseDeltaY") == 0)
            #expect(harness.evalDouble("key.pressure") == 0)
            #expect(!harness.hasException)
        }

        @Test("mouseDeltaX and mouseDeltaY report a mouse event's movement")
        func testMouseDeltas() throws {
            let harness = makeHarness()
            let cgEvent = try #require(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                                               mouseCursorPosition: CGPoint(x: 100, y: 100), mouseButton: .left))
            cgEvent.setIntegerValueField(.mouseEventDeltaX, value: 7)
            cgEvent.setIntegerValueField(.mouseEventDeltaY, value: -4)
            harness.context.setObject(HSEventTapEvent(cgEvent: cgEvent), forKeyedSubscript: "evt" as NSString)
            #expect(harness.evalDouble("evt.mouseDeltaX") == 7)
            #expect(harness.evalDouble("evt.mouseDeltaY") == -4)
            #expect(!harness.hasException)
        }

        @Test("pressure reports a mouse event's pressure")
        func testPressure() throws {
            let harness = makeHarness()
            let cgEvent = try #require(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged,
                                               mouseCursorPosition: CGPoint(x: 100, y: 100), mouseButton: .left))
            cgEvent.setDoubleValueField(.mouseEventPressure, value: 0.25)
            harness.context.setObject(HSEventTapEvent(cgEvent: cgEvent), forKeyedSubscript: "evt" as NSString)
            // CoreGraphics stores pressure in 8 bits, so 0.25 reads back as 63/255.
            let pressure = try #require(harness.evalDouble("evt.pressure"))
            #expect(abs(pressure - 0.25) < 0.01)
            #expect(!harness.hasException)
        }

        @Test("keyboardType is set for keyboard events and 0 for others")
        func testKeyboardType() throws {
            let harness = makeHarness()
            let cgEvent = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true))
            cgEvent.setIntegerValueField(.keyboardEventKeyboardType, value: 40)
            harness.context.setObject(HSEventTapEvent(cgEvent: cgEvent), forKeyedSubscript: "evt" as NSString)
            harness.eval("var click = hs.eventtap.makeMouseEvent(hs.eventtap.eventTypes.leftMouseDown, 400, 300, 0)")
            #expect(harness.evalInt("evt.keyboardType") == 40)
            #expect(harness.evalInt("click.keyboardType") == 0)
            #expect(!harness.hasException)
        }

        @Test("userData defaults to 0 and can be set")
        func testUserData() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeKeyEvent('a', true)")
            #expect(harness.evalInt("evt.userData") == 0)
            harness.eval("evt.userData = 4242")
            #expect(harness.evalInt("evt.userData") == 4242)
            #expect(harness.evalInt("evt.duplicate().userData") == 4242)
            #expect(!harness.hasException)
        }

        @Test("targetPID reports the process an event is addressed to")
        func testTargetPID() throws {
            let harness = makeHarness()
            let cgEvent = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true))
            cgEvent.setIntegerValueField(.eventTargetUnixProcessID, value: 321)
            harness.context.setObject(HSEventTapEvent(cgEvent: cgEvent), forKeyedSubscript: "evt" as NSString)
            #expect(harness.evalInt("evt.targetPID") == 321)
            #expect(!harness.hasException)
        }

        @Test("timestamp reports when an event occurred, in nanoseconds since boot")
        func testTimestamp() throws {
            let harness = makeHarness()
            let cgEvent = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true))
            cgEvent.timestamp = 123_456_789
            harness.context.setObject(HSEventTapEvent(cgEvent: cgEvent), forKeyedSubscript: "evt" as NSString)
            #expect(harness.evalInt("evt.timestamp") == 123_456_789)
            #expect(!harness.hasException)
        }

        // MARK: System keys
        //
        // These only build and decode events - posting them would play/pause media or change the
        // volume on the machine running the tests.

        @Test("systemKeys maps v1 key names to their NX_KEYTYPE codes")
        func testSystemKeysCodes() {
            let harness = makeHarness()
            #expect(harness.evalInt("hs.eventtap.systemKeys.SOUND_UP") == 0)
            #expect(harness.evalInt("hs.eventtap.systemKeys.MUTE") == 7)
            #expect(harness.evalInt("hs.eventtap.systemKeys.PLAY") == 16)
            #expect(harness.evalInt("hs.eventtap.systemKeys.NEXT") == 17)
            #expect(harness.evalInt("hs.eventtap.systemKeys.PREVIOUS") == 18)
            #expect(harness.evalInt("Object.keys(hs.eventtap.systemKeys).length") == 22)
        }

        @Test("makeSystemKeyEvent creates a systemDefined event", arguments: [true, false])
        func testMakeSystemKeyEventType(isDown: Bool) {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeSystemKeyEvent('PLAY', \(isDown))")
            #expect(harness.evalInt("evt.code") == harness.evalInt("hs.eventtap.eventTypes.systemDefined"))
            #expect(!harness.hasException)
        }

        @Test("systemKey decodes every key built by makeSystemKeyEvent",
              arguments: SystemKey.codes.keys.sorted(), [true, false])
        func testSystemKeyRoundTrip(key: String, isDown: Bool) {
            let harness = makeHarness()
            harness.eval("var sk = hs.eventtap.makeSystemKeyEvent('\(key)', \(isDown)).systemKey")
            #expect(harness.evalString("sk.key") == key)
            #expect(harness.evalInt("sk.keyCode") == SystemKey.codes[key])
            #expect(harness.evalBool("sk.isDown") == isDown)
            #expect(harness.evalBool("sk.isRepeat") == false)
            #expect(!harness.hasException)
        }

        @Test("makeSystemKeyEvent ignores the case of the key name")
        func testMakeSystemKeyEventCaseInsensitive() {
            let harness = makeHarness()
            #expect(harness.evalString("hs.eventtap.makeSystemKeyEvent('sound_down', true).systemKey.key") == "SOUND_DOWN")
            #expect(!harness.hasException)
        }

        @Test("makeSystemKeyEvent returns null for an unknown key")
        func testMakeSystemKeyEventUnknownKey() {
            let harness = makeHarness()
            harness.eval("var evt = hs.eventtap.makeSystemKeyEvent('NOT_A_KEY', true)")
            harness.expectTrue("evt === null || evt === undefined")
            #expect(!harness.hasException)
        }

        @Test("systemKeyStroke with an unknown key does nothing without throwing")
        func testSystemKeyStrokeUnknownKey() {
            let harness = makeHarness()
            harness.eval("hs.eventtap.systemKeyStroke('NOT_A_KEY')")
            #expect(!harness.hasException)
        }

        @Test("systemKey is null for ordinary events")
        func testSystemKeyNullForOtherEvents() {
            let harness = makeHarness()
            harness.expectTrue("hs.eventtap.makeKeyEvent('a', true).systemKey === null")
            harness.expectTrue("hs.eventtap.makeScrollWheelEvent(0, 3, 500, 400).systemKey === null")
            #expect(!harness.hasException)
        }

        @Test("duplicate preserves a system key event")
        func testDuplicateSystemKeyEvent() {
            let harness = makeHarness()
            harness.eval("var copy = hs.eventtap.makeSystemKeyEvent('NEXT', false).duplicate()")
            #expect(harness.evalString("copy.systemKey.key") == "NEXT")
            #expect(harness.evalBool("copy.systemKey.isDown") == false)
            #expect(!harness.hasException)
        }

        /// Exposes a hand-built systemDefined event to JS as `evt`, without going through
        /// SystemKey, so the decoder is checked against fixed data1 values rather than its builder.
        private func makeHarness(systemDefinedSubtype subtype: Int16, data1: Int) throws -> JSTestHarness {
            let harness = makeHarness()
            let nsEvent = try #require(NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                                          modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                          context: nil, subtype: subtype,
                                                          data1: data1, data2: -1))
            let cgEvent = try #require(nsEvent.cgEvent)
            harness.context.setObject(HSEventTapEvent(cgEvent: cgEvent), forKeyedSubscript: "evt" as NSString)
            return harness
        }

        @Test("systemKey decodes a hand-built key down event")
        func testSystemKeyDecodesFixtureKeyDown() throws {
            // NX_KEYTYPE_NEXT (17) in the high word, 0xA (down) in bits 8-15
            let harness = try makeHarness(systemDefinedSubtype: 8, data1: 0x0011_0A00)
            #expect(harness.evalString("evt.systemKey.key") == "NEXT")
            #expect(harness.evalInt("evt.systemKey.keyCode") == 17)
            #expect(harness.evalBool("evt.systemKey.isDown") == true)
            #expect(harness.evalBool("evt.systemKey.isRepeat") == false)
            #expect(!harness.hasException)
        }

        @Test("systemKey reports auto-repeat")
        func testSystemKeyDecodesRepeat() throws {
            // NX_KEYTYPE_SOUND_UP (0), key down, with the repeat bit set
            let harness = try makeHarness(systemDefinedSubtype: 8, data1: 0x0000_0A01)
            #expect(harness.evalString("evt.systemKey.key") == "SOUND_UP")
            #expect(harness.evalBool("evt.systemKey.isDown") == true)
            #expect(harness.evalBool("evt.systemKey.isRepeat") == true)
            #expect(!harness.hasException)
        }

        @Test("systemKey names an unrecognised key code 'unknown'")
        func testSystemKeyDecodesUnknownCode() throws {
            // Key code 0x7F, key up (0xB)
            let harness = try makeHarness(systemDefinedSubtype: 8, data1: 0x007F_0B00)
            #expect(harness.evalString("evt.systemKey.key") == "unknown")
            #expect(harness.evalInt("evt.systemKey.keyCode") == 0x7F)
            #expect(harness.evalBool("evt.systemKey.isDown") == false)
            #expect(!harness.hasException)
        }

        @Test("systemKey is null for systemDefined events of other subtypes")
        func testSystemKeyNullForOtherSubtypes() throws {
            // Same data1 as a PLAY key down, but not the aux control buttons subtype (8)
            let harness = try makeHarness(systemDefinedSubtype: 7, data1: 0x0010_0A00)
            #expect(harness.evalInt("evt.code") == harness.evalInt("hs.eventtap.eventTypes.systemDefined"))
            harness.expectTrue("evt.systemKey === null")
            #expect(!harness.hasException)
        }

        // MARK: duplicate

        @Test("duplicate returns a new event object")
        func testDuplicateReturnsNewObject() {
            let harness = makeHarness()
            harness.eval("""
                var evt = hs.eventtap.makeKeyEvent('a', true)
                var copy = evt.duplicate()
            """)
            harness.expectTrue("copy !== null && copy !== undefined")
            harness.expectTrue("copy !== evt")
            #expect(!harness.hasException)
        }

        @Test("duplicate creates an independent copy")
        func testDuplicateIsIndependent() {
            let harness = makeHarness()
            harness.eval("""
                var evt = hs.eventtap.makeKeyEvent('a', true)
                var copy = evt.duplicate()
                copy.keyCode = 99
            """)
            harness.expectTrue("evt.keyCode !== 99")
            #expect(harness.evalInt("copy.keyCode") == 99)
            #expect(!harness.hasException)
        }

        // MARK: addWatcher returns watcher object

        @Test("addWatcher returns an object with identifier")
        func testAddWatcherReturnsObjectWithIdentifier() {
            let harness = makeHarness()
            harness.eval("""
                var tap = hs.eventtap.addWatcher(
                    [hs.eventtap.eventTypes.keyDown],
                    function(evt) {}
                )
            """)
            harness.expectTrue("tap !== null && tap !== undefined")
            #expect(harness.evalTypeOf("tap.identifier") == "string")
            harness.expectTrue("tap.identifier.length > 0")
            #expect(!harness.hasException)
        }

        @Test("two taps have different identifiers")
        func testTapIdentifiersAreUnique() {
            let harness = makeHarness()
            harness.expectTrue("""
                (function() {
                    var a = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], function() {})
                    var b = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], function() {})
                    return a.identifier !== b.identifier
                })()
            """)
        }

        @Test("tap isEnabled returns false before start")
        func testTapIsDisabledBeforeStart() {
            let harness = makeHarness()
            harness.eval("""
                var tap = hs.eventtap.addWatcher(
                    [hs.eventtap.eventTypes.keyDown],
                    function(evt) {}
                )
            """)
            harness.expectTrue("tap.isEnabled() === false")
            #expect(!harness.hasException)
        }

        @Test("listenOnly defaults to false")
        func testListenOnlyDefaultsFalse() {
            let harness = makeHarness()
            harness.eval("var tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], function(evt) {})")
            #expect(harness.evalBool("tap.listenOnly") == false)
            #expect(!harness.hasException)
        }

        @Test("addWatcher with listenOnly true sets listenOnly property")
        func testAddWatcherListenOnly() {
            let harness = makeHarness()
            harness.eval("var tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], function(evt) {}, true)")
            #expect(harness.evalBool("tap.listenOnly") == true)
            #expect(!harness.hasException)
        }

        @Test("addWatcher with listenOnly false sets listenOnly property to false")
        func testAddWatcherExplicitModify() {
            let harness = makeHarness()
            harness.eval("var tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], function(evt) {}, false)")
            #expect(harness.evalBool("tap.listenOnly") == false)
            #expect(!harness.hasException)
        }

        @Test("addWatcher with empty types returns null")
        func testAddWatcherEmptyTypes() {
            let harness = makeHarness()
            harness.eval("var tap = hs.eventtap.addWatcher([], function() {})")
            harness.expectTrue("tap === null || tap === undefined")
            #expect(!harness.hasException)
        }

        // MARK: keyStrokesAsync

        @Test("keyStrokesAsync returns a Promise")
        func testKeyStrokesAsyncReturnsPromise() {
            let harness = makeHarness()
            harness.eval("var p = hs.eventtap.keyStrokesAsync('a')")
            harness.expectTrue("p !== null && p !== undefined && typeof p.then === 'function'")
            #expect(!harness.hasException)
        }

        // keyStrokesAsync() posts events from a @concurrent background task, then hops back
        // to the main actor to resolve the Promise. waitForAsync() cooperatively yields the
        // main actor so that continuation can run and the .then handler fires.
        @Test("keyStrokesAsync resolves after posting all characters")
        @MainActor
        func testKeyStrokesAsyncResolves() async {
            let harness = makeHarness()
            harness.eval("""
                var __keyStrokesAsyncDone = false;
                hs.eventtap.keyStrokesAsync('ab').then(function() {
                    __keyStrokesAsyncDone = true;
                });
            """)
            let ok = await harness.waitForAsync(timeout: 5.0) {
                harness.evalValue("__keyStrokesAsyncDone")?.toBool() == true
            }
            #expect(ok, "keyStrokesAsync() did not resolve within timeout")
            #expect(!harness.hasException)
        }

        // MARK: System state queries

        @Test("currentModifiers returns an array")
        func testCurrentModifiersReturnsArray() {
            let harness = makeHarness()
            harness.eval("var mods = hs.eventtap.currentModifiers()")
            harness.expectTrue("Array.isArray(mods)")
            #expect(!harness.hasException)
        }

        @Test("checkMouseButtons returns an object with left/right/middle")
        func testCheckMouseButtonsReturnsObject() {
            let harness = makeHarness()
            harness.eval("var buttons = hs.eventtap.checkMouseButtons()")
            #expect(harness.evalTypeOf("buttons") == "object")
            #expect(harness.evalTypeOf("buttons.left") == "boolean")
            #expect(harness.evalTypeOf("buttons.right") == "boolean")
            #expect(harness.evalTypeOf("buttons.middle") == "boolean")
            #expect(!harness.hasException)
        }

        @Test("mouseLocation returns object with numeric x and y")
        func testMouseLocationReturnsObject() {
            let harness = makeHarness()
            harness.eval("var loc = hs.eventtap.mouseLocation()")
            #expect(harness.evalTypeOf("loc") == "object")
            #expect(harness.evalTypeOf("loc.x") == "number")
            #expect(harness.evalTypeOf("loc.y") == "number")
            #expect(!harness.hasException)
        }

        @Test("doubleClickInterval returns a positive number")
        func testDoubleClickIntervalIsPositive() {
            let harness = makeHarness()
            harness.eval("var interval = hs.eventtap.doubleClickInterval()")
            harness.expectTrue("typeof interval === 'number' && interval > 0")
            #expect(!harness.hasException)
        }

        @Test("keyRepeatDelay returns a positive number")
        func testKeyRepeatDelayIsPositive() {
            let harness = makeHarness()
            harness.eval("var delay = hs.eventtap.keyRepeatDelay()")
            harness.expectTrue("typeof delay === 'number' && delay > 0")
            #expect(!harness.hasException)
        }

        @Test("keyRepeatInterval returns a positive number")
        func testKeyRepeatIntervalIsPositive() {
            let harness = makeHarness()
            harness.eval("var interval = hs.eventtap.keyRepeatInterval()")
            harness.expectTrue("typeof interval === 'number' && interval > 0")
            #expect(!harness.hasException)
        }

        // These can't turn Secure Input on to check the "on" case: while it's on, other suites'
        // keyboard event taps running in parallel would stop seeing keystrokes.
        @Test("isSecureInputEnabled matches the system's Secure Input state")
        func testIsSecureInputEnabledMatchesSystem() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.eventtap.isSecureInputEnabled()") == "boolean")
            #expect(harness.evalBool("hs.eventtap.isSecureInputEnabled()") == IsSecureEventInputEnabled())
            #expect(!harness.hasException)
        }

        @Test("secureInputPID is null when Secure Input is off, otherwise a PID or null")
        func testSecureInputPIDMatchesState() {
            let harness = makeHarness()
            harness.eval("var enabled = hs.eventtap.isSecureInputEnabled(); var pid = hs.eventtap.secureInputPID()")
            harness.expectTrue("enabled ? (pid === null || (Number.isInteger(pid) && pid > 0)) : pid === null")
            #expect(!harness.hasException)
        }
    }

    // MARK: - Suite 2b: Callback return values

    @Suite("hs.eventtap callback return value tests")
    @MainActor
    struct HSEventTapCallbackResultTests {

        private func decision(for script: String) -> HSEventTap.CallbackDecision {
            let harness = JSTestHarness()
            harness.loadModule(HSEventTapModule.self, as: "eventtap")
            return HSEventTap.interpretCallbackResult(harness.evalValue(script), tapIdentifier: "test")
        }

        @Test("A boolean decides whether the event passes through", arguments: [true, false])
        func testBoolean(_ value: Bool) {
            let result = decision(for: "\(value)")
            #expect(result.passThrough == value)
            #expect(result.isExplicit)
            #expect(result.eventsToPost.isEmpty)
        }

        @Test("A value that isn't a boolean or an array passes the event through, and isn't explicit",
              arguments: ["undefined", "null", "0", "'consume'", "({})"])
        func testOtherValues(_ script: String) {
            let result = decision(for: script)
            #expect(result.passThrough)
            #expect(!result.isExplicit)
            #expect(result.eventsToPost.isEmpty)
        }

        @Test("[decision, events] returns the decision and the events, in order")
        func testDecisionAndEvents() {
            let result = decision(for: """
                [hs.eventtap.consume, [hs.eventtap.makeKeyEventWithCode(1, true), hs.eventtap.makeKeyEventWithCode(2, false)]]
            """)
            #expect(!result.passThrough)
            #expect(result.isExplicit)
            #expect(result.eventsToPost.map(\.keyCode) == [1, 2])
        }

        @Test("[decision] alone, or with null or undefined events, posts nothing",
              arguments: ["[false]", "[false, null]", "[false, undefined]", "[false, []]"])
        func testDecisionWithoutEvents(_ script: String) {
            let result = decision(for: script)
            #expect(!result.passThrough)
            #expect(result.isExplicit)
            #expect(result.eventsToPost.isEmpty)
        }

        @Test("Entries in the events array that aren't events are skipped")
        func testInvalidEventsSkipped() {
            let result = decision(for: "[true, [1, hs.eventtap.makeKeyEventWithCode(3, true), 'x', null, {}]]")
            #expect(result.passThrough)
            #expect(result.eventsToPost.map(\.keyCode) == [3])
        }

        @Test("An events value that isn't an array is ignored")
        func testEventsNotArray() {
            let result = decision(for: "[false, hs.eventtap.makeKeyEventWithCode(3, true)]")
            #expect(!result.passThrough)
            #expect(result.eventsToPost.isEmpty)
        }

        @Test("An events array longer than the limit is ignored, however sparse",
              arguments: ["new Array(2 ** 31)", "new Array(2 ** 32 - 1)", "new Array(\(HSEventTap.maxEventsToPost + 1))"])
        func testOversizedEventsIgnored(_ events: String) {
            let result = decision(for: "[false, \(events)]")
            #expect(!result.passThrough)
            #expect(result.isExplicit)
            #expect(result.eventsToPost.isEmpty)
        }

        @Test("A sparse events array within the limit posts only its events")
        func testSparseEventsArray() {
            let result = decision(for: "(() => { const a = new Array(10); a[7] = hs.eventtap.makeKeyEventWithCode(5, true); return [true, a] })()")
            #expect(result.eventsToPost.map(\.keyCode) == [5])
        }

        @Test("An array without a boolean first element passes through, but still posts its events")
        func testArrayWithoutDecision() {
            let result = decision(for: "[undefined, [hs.eventtap.makeKeyEventWithCode(4, true)]]")
            #expect(result.passThrough)
            #expect(!result.isExplicit)
            #expect(result.eventsToPost.map(\.keyCode) == [4])
        }
    }

    // MARK: - Suite 3: Accessibility-gated tests

    private nonisolated func isAccessibilityEnabled() -> Bool {
        AXIsProcessTrusted()
    }

    @Suite("hs.eventtap accessibility-gated tests",
           .serialized,
           .disabled(if: !AXIsProcessTrusted(), "Accessibility permission not granted"))
    struct HSEventTapAccessibilityTests {

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSEventTapModule.self, as: "eventtap")
            return harness
        }

        @Test("addWatcher start/stop lifecycle works with accessibility")
        func testWatcherStartStop() {
            let harness = makeHarness()
            harness.eval("""
                var tap = hs.eventtap.addWatcher(
                    [hs.eventtap.eventTypes.keyDown],
                    function(evt) { return hs.eventtap.emit }
                )
                tap.start()
            """)
            harness.expectTrue("tap.isEnabled() === true")
            harness.eval("tap.stop()")
            harness.expectTrue("tap.isEnabled() === false")
            #expect(!harness.hasException)
        }


        @Test("A started tap the caller didn't keep survives garbage collection, and is collected once stopped")
        func testStartedTapLifetime() {
            let harness = makeHarness()
            weak var tap: HSEventTap?
            autoreleasepool {
                harness.eval("var tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], function(e) { return true }, true); tap.start(); void 0")
                tap = harness.evalValue("tap")?.toObjectOf(HSEventTap.self) as? HSEventTap
                harness.eval("tap = null; void 0")
            }
            harness.collectGarbage()
            #expect(tap?.isEnabled() == true, "A started tap must not be collected")

            tap?.stop()
            harness.collectGarbage()
            #expect(tap == nil, "A stopped tap must not be kept alive")
        }

        @Test("listen-only tap start/stop lifecycle works")
        func testListenOnlyWatcherStartStop() {
            let harness = makeHarness()
            harness.eval("""
                var tap = hs.eventtap.addWatcher(
                    [hs.eventtap.eventTypes.keyDown],
                    function(evt) {},
                    true
                )
                tap.start()
            """)
            harness.expectTrue("tap.isEnabled() === true")
            #expect(harness.evalBool("tap.listenOnly") == true)
            harness.eval("tap.stop()")
            harness.expectTrue("tap.isEnabled() === false")
            #expect(!harness.hasException)
        }

        @Test("listen-only tap callback fires when synthetic event is posted")
        func testListenOnlyTapCallbackFires() {
            let harness = makeHarness()
            var fired = false
            harness.registerCallback("onKeyDown") { fired = true }

            harness.eval("""
                var tap = hs.eventtap.addWatcher(
                    [hs.eventtap.eventTypes.keyDown],
                    function(evt) { __test_callback('onKeyDown') },
                    true
                )
                tap.start()
            """)
            harness.eval("hs.eventtap.keyStroke([], 'a')")

            let ok = harness.waitFor(timeout: 1.0) { fired }

            harness.eval("tap.stop()")
            #expect(ok, "Listen-only tap callback should have fired")
            #expect(!harness.hasException)
        }

        @Test("keyStroke with an app delivers the modifier keys and the key to that app")
        func testKeyStrokeToApp() {
            let harness = makeHarness()
            harness.context.setObject(HSApplication(runningApplication: .current),
                                      forKeyedSubscript: "selfApp" as NSString)

            let watched: Set<UInt16> = [UInt16(kVK_Command), UInt16(kVK_Shift), UInt16(kVK_ANSI_R)]
            let mask: NSEvent.EventTypeMask = [.keyDown, .keyUp, .flagsChanged]
            // Drop anything already queued for these keys, so only this keystroke is seen.
            while let stale = NSApp.nextEvent(matching: mask, until: .now, inMode: .default, dequeue: true) {
                _ = stale
            }

            // A numeric key code, so the test doesn't depend on the keyboard layout.
            harness.eval("hs.eventtap.keyStroke(['cmd', 'shift'], \(kVK_ANSI_R), selfApp)")

            var received: [NSEvent] = []
            let deadline = Date().addingTimeInterval(2.0)
            while received.count < 6, Date() < deadline {
                guard let event = NSApp.nextEvent(matching: mask, until: Date().addingTimeInterval(0.05),
                                                  inMode: .default, dequeue: true) else { continue }
                if watched.contains(event.keyCode) { received.append(event) }
            }

            let both: NSEvent.ModifierFlags = [.command, .shift]
            #expect(received.map(\.type) == [.flagsChanged, .flagsChanged, .keyDown, .keyUp, .flagsChanged, .flagsChanged])
            #expect(received.map(\.keyCode) == [kVK_Command, kVK_Shift, kVK_ANSI_R, kVK_ANSI_R, kVK_Shift, kVK_Command].map(UInt16.init))
            #expect(received.map { $0.modifierFlags.intersection(both) } == [.command, both, both, both, .command, []])
            #expect(!harness.hasException)
        }

        // F19 and F18, so nothing is typed into whatever app has focus.
        // A modify tap's events arrive ahead of the handled event. A listen-only tap doesn't hold
        // the event while its callback runs, so its events arrive just after it.
        @Test("Events a callback returns skip its tap, ahead of the handled event for a modify tap and after it for a listen-only one",
              arguments: [false, true])
        func testCallbackPostsEvents(posterIsListenOnly: Bool) {
            let harness = makeHarness()
            var posterSaw: [Int] = []
            var downstreamSaw: [Int] = []
            harness.registerCallback("sawAtPoster") { (code: Int) in posterSaw.append(code) }
            harness.registerCallback("sawDownstream") { (code: Int) in downstreamSaw.append(code) }

            // Taps are inserted at the head of the session's taps, so the one started last sees
            // events first: the poster runs ahead of the downstream tap.
            harness.eval("""
                var downstream = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], function(evt) {
                    if (evt.keyCode !== \(kVK_F19) && evt.keyCode !== \(kVK_F18)) return hs.eventtap.emit
                    sawDownstream(evt.keyCode)
                    return hs.eventtap.consume
                })
                downstream.start()
                var poster = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], function(evt) {
                    if (evt.keyCode !== \(kVK_F19) && evt.keyCode !== \(kVK_F18)) return hs.eventtap.emit
                    sawAtPoster(evt.keyCode)
                    if (evt.keyCode !== \(kVK_F19)) return hs.eventtap.emit
                    return [hs.eventtap.emit, [hs.eventtap.makeKeyEventWithCode(\(kVK_F18), true)]]
                }, \(posterIsListenOnly))
                poster.start()
            """)
            harness.eval("hs.eventtap.keyStroke([], \(kVK_F19))")

            let ok = harness.waitFor(timeout: 1.0) { downstreamSaw.count >= 2 }
            harness.eval("poster.stop(); downstream.stop()")

            #expect(ok, "The downstream tap should have seen both events")
            #expect(posterSaw == [kVK_F19], "The posted event must not pass through the tap that posted it")
            let expected = posterIsListenOnly ? [kVK_F19, kVK_F18] : [kVK_F18, kVK_F19]
            #expect(downstreamSaw == expected, "The posted event arrived in the wrong order")
            #expect(!harness.hasException)
        }

        @Test("event tap callback fires when synthetic event is posted")
        func testTapCallbackFires() {
            let harness = makeHarness()
            var fired = false
            harness.registerCallback("onKeyDown") { fired = true }

            // Start the tap first; stop it only after the callback window.
            harness.eval("""
                var tap = hs.eventtap.addWatcher(
                    [hs.eventtap.eventTypes.keyDown],
                    function(evt) {
                        __test_callback('onKeyDown')
                        return hs.eventtap.consume
                    }
                )
                tap.start()
            """)
            // Post a synthetic key event while the tap is active.
            harness.eval("hs.eventtap.keyStroke([], 'a')")

            // waitFor runs the RunLoop so the tap callback can be delivered.
            let ok = harness.waitFor(timeout: 1.0) { fired }

            harness.eval("tap.stop()")
            #expect(ok, "Tap callback should have fired")
            #expect(!harness.hasException)
        }
    }

    // MARK: - Keystrokes with modifiers (Swift-level)

    @Suite("Keystroke modifier key sequence tests")
    struct HSEventTapModifierSequenceTests {
        private let rKey = CGKeyCode(kVK_ANSI_R)

        private func describe(_ events: [CGEvent]) -> [String] {
            events.map { event in
                let type = event.type == .flagsChanged ? "flags" : (event.type == .keyDown ? "down" : "up")
                let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
                let names = CGEventFlags.modifierNames(from: event.flags).joined(separator: "+")
                return "\(type) \(keyCode) [\(names)]"
            }
        }

        @Test("modifier keys go down before the key and come up after it, in reverse order")
        func testSequenceOrder() {
            let events = ModifierKey.keyStrokeEvents(keyCode: rKey, modifierNames: ["cmd", "shift"], source: nil)
            #expect(describe(events) == [
                "flags \(kVK_Command) [cmd+leftCmd]",
                "flags \(kVK_Shift) [cmd+leftCmd+shift+leftShift]",
                "down \(kVK_ANSI_R) [cmd+leftCmd+shift+leftShift]",
                "up \(kVK_ANSI_R) [cmd+leftCmd+shift+leftShift]",
                "flags \(kVK_Shift) [cmd+leftCmd]",
                "flags \(kVK_Command) []",
            ])
        }

        @Test("a keystroke without modifiers is just the key down and up")
        func testSequenceWithoutModifiers() {
            let events = ModifierKey.keyStrokeEvents(keyCode: rKey, modifierNames: [], source: nil)
            #expect(describe(events) == ["down \(kVK_ANSI_R) []", "up \(kVK_ANSI_R) []"])
        }

        @Test("side-specific modifiers press that side's key")
        func testSequenceRightSideModifier() {
            let events = ModifierKey.keyStrokeEvents(keyCode: rKey, modifierNames: ["rightAlt"], source: nil)
            #expect(describe(events).first == "flags \(kVK_RightOption) [alt+rightAlt]")
            #expect(describe(events).last == "flags \(kVK_RightOption) []")
        }

        @Test("both sides of one modifier keep its mask until the last one is released")
        func testSequenceBothSides() {
            let events = ModifierKey.keyStrokeEvents(keyCode: rKey, modifierNames: ["leftCmd", "rightCmd"], source: nil)
            #expect(describe(events) == [
                "flags \(kVK_Command) [cmd+leftCmd]",
                "flags \(kVK_RightCommand) [cmd+leftCmd+rightCmd]",
                "down \(kVK_ANSI_R) [cmd+leftCmd+rightCmd]",
                "up \(kVK_ANSI_R) [cmd+leftCmd+rightCmd]",
                "flags \(kVK_RightCommand) [cmd+leftCmd]",
                "flags \(kVK_Command) []",
            ])
        }

        @Test("duplicate and unknown modifier names are ignored, capslock is a flag without a key press")
        func testSequenceDuplicatesUnknownAndCapsLock() {
            let events = ModifierKey.keyStrokeEvents(keyCode: rKey,
                                                     modifierNames: ["cmd", "⌘", "bogus", "capslock"],
                                                     source: nil)
            #expect(describe(events) == [
                "flags \(kVK_Command) [cmd+leftCmd+capslock]",
                "down \(kVK_ANSI_R) [cmd+leftCmd+capslock]",
                "up \(kVK_ANSI_R) [cmd+leftCmd+capslock]",
                "flags \(kVK_Command) [capslock]",
            ])
        }
    }

    // MARK: - keyStrokes() text splitting (Swift-level)

    @Suite("keyStrokes text splitting tests")
    struct HSEventTapTypedCharactersTests {

        @Test("each visible character is one key press", arguments: [
            ("", []),
            ("aé日", ["a", "é", "日"]),
            ("A👍🦕B", ["A", "👍", "🦕", "B"]),
            // Skin tone modifier, zero-width-joined family, tag-sequence flag
            ("👍🏽👨‍👩‍👧‍👦🏴󠁧󠁢󠁳󠁣󠁴󠁿", ["👍🏽", "👨‍👩‍👧‍👦", "🏴󠁧󠁢󠁳󠁣󠁴󠁿"]),
            ("a\r\nb\nc", ["a", "\r", "\n", "b", "\n", "c"]),
        ] as [(String, [String])])
        func testTypedCharacters(text: String, expected: [String]) {
            #expect(Array(HSEventTapModule.typedCharacters(in: text)) == expected.map { Array($0.utf16) })
        }
    }

    // MARK: - Suite 4: HSEventTapHotkey matching (Swift-level)

    @Suite("HSEventTapHotkey matching tests")
    struct HSEventTapHotkeyMatchingTests {

        @MainActor
        @Test("matches returns true for exact key and modifier")
        func testMatchesExactKeyAndModifier() {
            let coordinator = MockEventTapHotkeyCoordinator()
            let hotkey = HSEventTapHotkey(
                keyCode: 0x04,  // h
                requiredFlags: [.maskCommand],
                requiredDeviceBits: 0,
                coordinator: coordinator
            )
            withExtendedLifetime(coordinator) { _ = hotkey.enable() }

            let source = CGEventSource(stateID: .hidSystemState)
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0x04, keyDown: true) else {
                Issue.record("Could not create CGEvent")
                return
            }
            event.flags = .maskCommand

            #expect(hotkey.matches(event: event, type: .keyDown))
        }

        @MainActor
        @Test("matches returns false when extra modifier is present")
        func testMatchesReturnsFalseForExtraModifier() {
            let coordinator = MockEventTapHotkeyCoordinator()
            let hotkey = HSEventTapHotkey(
                keyCode: 0x04,
                requiredFlags: [.maskCommand],
                requiredDeviceBits: 0,
                coordinator: coordinator
            )
            withExtendedLifetime(coordinator) { _ = hotkey.enable() }

            let source = CGEventSource(stateID: .hidSystemState)
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0x04, keyDown: true) else {
                Issue.record("Could not create CGEvent")
                return
            }
            event.flags = [.maskCommand, .maskShift]  // extra shift

            #expect(!hotkey.matches(event: event, type: .keyDown))
        }

        @MainActor
        @Test("matches returns false for wrong key code")
        func testMatchesReturnsFalseForWrongKey() {
            let coordinator = MockEventTapHotkeyCoordinator()
            let hotkey = HSEventTapHotkey(
                keyCode: 0x04,  // h
                requiredFlags: [.maskCommand],
                requiredDeviceBits: 0,
                coordinator: coordinator
            )
            withExtendedLifetime(coordinator) { _ = hotkey.enable() }

            let source = CGEventSource(stateID: .hidSystemState)
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0x00, keyDown: true) else {
                Issue.record("Could not create CGEvent")
                return
            }
            event.flags = .maskCommand

            #expect(!hotkey.matches(event: event, type: .keyDown))
        }

        @MainActor
        @Test("matches returns false when hotkey is disabled")
        func testMatchesReturnsFalseWhenDisabled() {
            let coordinator = MockEventTapHotkeyCoordinator()
            let hotkey = HSEventTapHotkey(
                keyCode: 0x04,
                requiredFlags: [.maskCommand],
                requiredDeviceBits: 0,
                coordinator: coordinator
            )
            // Do NOT enable

            let source = CGEventSource(stateID: .hidSystemState)
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0x04, keyDown: true) else {
                Issue.record("Could not create CGEvent")
                return
            }
            event.flags = .maskCommand

            #expect(!hotkey.matches(event: event, type: .keyDown))
        }
    }

    // MARK: - bindHotkey and keyboard layouts (issue #270)

    /// These replace the process-wide key code table to simulate a layout switch, so they're
    /// serialized and synchronous (nothing else on the main actor can run mid-test), and always
    /// restore the real table afterwards.
    @Suite("hs.eventtap.bindHotkey keyboard layout tests", .serialized)
    struct HSEventTapBindHotkeyLayoutTests {

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSEventTapModule.self, as: "eventtap")
            return harness
        }

        private func layoutTable(_ sourceID: String) throws -> KeyCodeTable {
            try #require(KeyCodeTable.forInputSource(id: sourceID), "\(sourceID) should be installed")
        }

        /// Runs `body` with `table` as the current layout, then restores the real one.
        private func withLayout(_ table: KeyCodeTable, _ body: () throws -> Void) rethrows {
            let original = KeyboardLayout.shared.keyCodes
            KeyboardLayout.shared.replace(with: table)
            defer { KeyboardLayout.shared.replace(with: original) }
            try body()
        }

        @Test("followsKeyboardLayout defaults to true")
        func testFollowsKeyboardLayoutDefault() {
            #expect(makeHarness().evalBool("hs.eventtap.followsKeyboardLayout") == true)
        }

        @Test("bindHotkey reports the key it was bound with and its key code")
        func testKeyAndKeyCode() {
            let harness = makeHarness()
            harness.eval("""
                var named = hs.eventtap.bindHotkey(['cmd','alt','ctrl','shift'], 'f1', () => {}, null)
                var coded = hs.eventtap.bindHotkey(['cmd','alt','ctrl','shift'], 13, () => {}, null)
            """)
            #expect(harness.evalString("named.key") == "f1")
            #expect(harness.evalInt("named.keyCode") == 122)
            #expect(harness.evalTypeOf("coded.key") == "number")
            #expect(harness.evalInt("coded.keyCode") == 13)
            harness.eval("hs.eventtap.removeHotkey(named); hs.eventtap.removeHotkey(coded)")
            #expect(!harness.hasException)
        }

        @Test("a layout change moves hotkeys bound by name, but not by key code")
        func testLayoutChangeMovesNamedHotkeys() throws {
            let us = try layoutTable("com.apple.keylayout.US")
            let dvorak = try layoutTable("com.apple.keylayout.Dvorak")
            let harness = makeHarness()
            withLayout(us) {
                harness.eval("""
                    var named = hs.eventtap.bindHotkey(['cmd','alt','ctrl','shift'], 'w', () => {}, null)
                    var coded = hs.eventtap.bindHotkey(['cmd','alt','ctrl','shift'], 13, () => {}, null)
                """)
                #expect(harness.evalInt("named.keyCode") == 13)

                KeyboardLayout.shared.replace(with: dvorak)
                #expect(harness.evalInt("named.keyCode") == 43)
                #expect(harness.evalBool("named.isEnabled()") == true)
                #expect(harness.evalInt("coded.keyCode") == 13)

                harness.eval("hs.eventtap.removeHotkey(named); hs.eventtap.removeHotkey(coded)")
            }
            #expect(!harness.hasException)
        }

        @Test("a moved hotkey matches events from its new key")
        func testMovedHotkeyMatchesNewKey() throws {
            let us = try layoutTable("com.apple.keylayout.US")
            let dvorak = try layoutTable("com.apple.keylayout.Dvorak")
            let harness = makeHarness()
            try withLayout(us) {
                harness.eval("var hk = hs.eventtap.bindHotkey(['cmd'], 'w', () => {}, null)")
                KeyboardLayout.shared.replace(with: dvorak)
                let hotkey = try #require(harness.evalValue("hk")?.toObjectOf(HSEventTapHotkey.self) as? HSEventTapHotkey)

                let source = CGEventSource(stateID: .privateState)
                let oldKey = try #require(CGEvent(keyboardEventSource: source, virtualKey: 13, keyDown: true))
                let newKey = try #require(CGEvent(keyboardEventSource: source, virtualKey: 43, keyDown: true))
                oldKey.flags = .maskCommand
                newKey.flags = .maskCommand
                #expect(!hotkey.matches(event: oldKey, type: .keyDown))
                #expect(hotkey.matches(event: newKey, type: .keyDown))

                harness.eval("hs.eventtap.removeHotkey(hk)")
            }
            #expect(!harness.hasException)
        }

        /// Sends a synthetic key event through the module's hotkey dispatcher, returning true if
        /// a hotkey consumed it.
        private func dispatch(_ module: HSEventTapModule, _ type: CGEventType, keyCode: CGKeyCode,
                              flags: CGEventFlags, isRepeat: Bool = false) throws -> Bool {
            let source = CGEventSource(stateID: .privateState)
            let event = try #require(CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: type == .keyDown))
            // Keep the flags macOS gives the key itself (e.g. fn on the arrow keys)
            event.flags.formUnion(flags)
            if isRepeat {
                event.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
            }
            return module.dispatchKeyEvent(type: type, event: event) == nil
        }

        @Test("letting go of a modifier while the key repeats releases the hotkey and hands the key to the app")
        func testRepeatAfterModifierLetGo() throws {
            let harness = makeHarness()
            let module = try #require(harness.evalValue("hs.eventtap")?.toObjectOf(HSEventTapModule.self) as? HSEventTapModule)
            harness.eval("""
                var pressed = 0, released = 0
                var hk = hs.eventtap.bindHotkey(['ctrl'], 'right', () => pressed++, () => released++)
            """)
            let right = CGKeyCode(kVK_RightArrow)

            // Ctrl-Right pressed and repeating: all the hotkey's
            #expect(try dispatch(module, .keyDown, keyCode: right, flags: .maskControl))
            #expect(try dispatch(module, .keyDown, keyCode: right, flags: .maskControl, isRepeat: true))
            #expect(harness.evalInt("pressed") == 2)

            // Ctrl let go while Right keeps repeating: the hotkey is released, and the repeats and
            // the final release all pass through, so the app sees them together
            #expect(try dispatch(module, .keyDown, keyCode: right, flags: [], isRepeat: true) == false)
            #expect(harness.evalInt("released") == 1)
            #expect(try dispatch(module, .keyDown, keyCode: right, flags: [], isRepeat: true) == false)
            #expect(try dispatch(module, .keyUp, keyCode: right, flags: []) == false)
            #expect(harness.evalInt("pressed") == 2)
            #expect(harness.evalInt("released") == 1)

            harness.eval("hs.eventtap.removeHotkey(hk)")
            #expect(!harness.hasException)
        }


        @Test("A bound hotkey the caller didn't keep still fires after garbage collection")
        func testUnreferencedBoundHotkeySurvivesGC() throws {
            let harness = makeHarness()
            let module = try #require(harness.evalValue("hs.eventtap")?.toObjectOf(HSEventTapModule.self) as? HSEventTapModule)
            // `void` so the script's completion value doesn't pin the hotkey's wrapper
            autoreleasepool {
                _ = harness.eval("var pressed = 0; void hs.eventtap.bindHotkey(['ctrl', 'alt'], 'f5', () => pressed++, null)")
            }
            harness.collectGarbage()

            let f5 = CGKeyCode(kVK_F5)
            #expect(try dispatch(module, .keyDown, keyCode: f5, flags: [.maskControl, .maskAlternate]))
            #expect(harness.evalInt("pressed") == 1, "An unreferenced bound hotkey must keep its callback")
            _ = try dispatch(module, .keyUp, keyCode: f5, flags: [.maskControl, .maskAlternate])
            #expect(!harness.hasException)
        }

        @Test("A removed hotkey the caller didn't keep is garbage collected")
        func testRemovedHotkeyIsCollected() {
            let harness = makeHarness()
            weak var hotkey: HSEventTapHotkey?
            autoreleasepool {
                harness.eval("var hk = hs.eventtap.bindHotkey(['ctrl', 'alt'], 'f6', () => {}, null); void 0")
                hotkey = harness.evalValue("hk")?.toObjectOf(HSEventTapHotkey.self) as? HSEventTapHotkey
                harness.eval("hs.eventtap.removeHotkey(hk); hk = null; void 0")
            }
            #expect(hotkey != nil)
            harness.collectGarbage()
            #expect(hotkey == nil, "A disabled hotkey must not be kept alive")
        }

        @Test("keys that always report fn match hotkeys with or without fn")
        func testImplicitFn() throws {
            let harness = makeHarness()
            let module = try #require(harness.evalValue("hs.eventtap")?.toObjectOf(HSEventTapModule.self) as? HSEventTapModule)
            harness.eval("""
                var right = 0, f1 = 0, fnA = 0
                var hk1 = hs.eventtap.bindHotkey(['ctrl', 'alt', 'shift'], 'right', () => right++, null)
                var hk2 = hs.eventtap.bindHotkey(['fn'], 'f1', () => f1++, null)
                var hk3 = hs.eventtap.bindHotkey(['fn'], 'a', () => fnA++, null)
            """)

            // Arrow keys carry fn whether or not it's held
            #expect(try dispatch(module, .keyDown, keyCode: CGKeyCode(kVK_RightArrow), flags: [.maskControl, .maskAlternate, .maskShift]))
            #expect(try dispatch(module, .keyUp, keyCode: CGKeyCode(kVK_RightArrow), flags: [.maskControl, .maskAlternate, .maskShift]))
            #expect(harness.evalInt("right") == 1)

            // A hotkey that asks for fn on such a key still matches
            #expect(try dispatch(module, .keyDown, keyCode: CGKeyCode(kVK_F1), flags: .maskSecondaryFn))
            #expect(try dispatch(module, .keyUp, keyCode: CGKeyCode(kVK_F1), flags: .maskSecondaryFn))
            #expect(harness.evalInt("f1") == 1)

            // ...but on other keys fn has to be held
            #expect(try dispatch(module, .keyDown, keyCode: CGKeyCode(kVK_ANSI_A), flags: []) == false)
            #expect(try dispatch(module, .keyUp, keyCode: CGKeyCode(kVK_ANSI_A), flags: []) == false)
            #expect(try dispatch(module, .keyDown, keyCode: CGKeyCode(kVK_ANSI_A), flags: .maskSecondaryFn))
            #expect(harness.evalInt("fnA") == 1)

            harness.eval("[hk1, hk2, hk3].forEach(h => hs.eventtap.removeHotkey(h))")
            #expect(!harness.hasException)
        }

        @Test("a repeat can't start a hotkey, even if the combination is held again")
        func testRepeatDoesNotStartHotkey() throws {
            let harness = makeHarness()
            let module = try #require(harness.evalValue("hs.eventtap")?.toObjectOf(HSEventTapModule.self) as? HSEventTapModule)
            harness.eval("""
                var pressed = 0, released = 0
                var hk = hs.eventtap.bindHotkey(['ctrl'], 'right', () => pressed++, () => released++)
            """)
            let right = CGKeyCode(kVK_RightArrow)

            // Right was pressed alone (the app has it), then Ctrl went down while it repeats
            #expect(try dispatch(module, .keyDown, keyCode: right, flags: []) == false)
            #expect(try dispatch(module, .keyDown, keyCode: right, flags: .maskControl, isRepeat: true) == false)
            #expect(try dispatch(module, .keyUp, keyCode: right, flags: .maskControl) == false)
            #expect(harness.evalInt("pressed") == 0)
            #expect(harness.evalInt("released") == 0)

            harness.eval("hs.eventtap.removeHotkey(hk)")
            #expect(!harness.hasException)
        }

        @Test("a hotkey that moves while its key is held still gets that key's release")
        func testReleaseAfterMoveWhileHeld() throws {
            let us = try layoutTable("com.apple.keylayout.US")
            let dvorak = try layoutTable("com.apple.keylayout.Dvorak")
            let harness = makeHarness()
            let module = try #require(harness.evalValue("hs.eventtap")?.toObjectOf(HSEventTapModule.self) as? HSEventTapModule)
            try withLayout(us) { () throws in
                // "," moves onto the key "w" leaves (code 13), so it must not get w's release
                harness.eval("""
                    var wPressed = 0, wReleased = 0, commaReleased = 0
                    var w = hs.eventtap.bindHotkey(['cmd'], 'w', () => wPressed++, () => wReleased++)
                    var comma = hs.eventtap.bindHotkey(['cmd'], ',', null, () => commaReleased++)
                """)

                #expect(try dispatch(module, .keyDown, keyCode: 13, flags: .maskCommand))
                KeyboardLayout.shared.replace(with: dvorak)
                #expect(try dispatch(module, .keyUp, keyCode: 13, flags: .maskCommand))

                #expect(harness.evalInt("wPressed") == 1)
                #expect(harness.evalInt("wReleased") == 1)
                #expect(harness.evalInt("commaReleased") == 0)

                harness.eval("hs.eventtap.removeHotkey(w); hs.eventtap.removeHotkey(comma)")
            }
            #expect(!harness.hasException)
        }

        @Test("a held hotkey gets its release even if a modifier was let go first")
        func testReleaseAfterModifierLetGo() throws {
            let harness = makeHarness()
            let module = try #require(harness.evalValue("hs.eventtap")?.toObjectOf(HSEventTapModule.self) as? HSEventTapModule)
            harness.eval("""
                var released = 0
                var hk = hs.eventtap.bindHotkey(['cmd'], 'f13', null, () => released++)
            """)

            #expect(try dispatch(module, .keyDown, keyCode: CGKeyCode(kVK_F13), flags: .maskCommand))
            #expect(try dispatch(module, .keyUp, keyCode: CGKeyCode(kVK_F13), flags: []))
            #expect(harness.evalInt("released") == 1)

            // Once released, the same key-up no longer belongs to the hotkey
            #expect(try dispatch(module, .keyUp, keyCode: CGKeyCode(kVK_F13), flags: []) == false)

            harness.eval("hs.eventtap.removeHotkey(hk)")
            #expect(!harness.hasException)
        }

        @Test("a hotkey disabled while its key is held lets the release through")
        func testReleaseAfterDisableWhileHeld() throws {
            let harness = makeHarness()
            let module = try #require(harness.evalValue("hs.eventtap")?.toObjectOf(HSEventTapModule.self) as? HSEventTapModule)
            harness.eval("""
                var released = 0
                var hk = hs.eventtap.bindHotkey(['cmd'], 'f13', null, () => released++)
            """)

            #expect(try dispatch(module, .keyDown, keyCode: CGKeyCode(kVK_F13), flags: .maskCommand))
            harness.eval("hk.disable()")
            #expect(try dispatch(module, .keyUp, keyCode: CGKeyCode(kVK_F13), flags: .maskCommand) == false)
            #expect(harness.evalInt("released") == 0)

            harness.eval("hs.eventtap.removeHotkey(hk)")
            #expect(!harness.hasException)
        }

        @Test("followsKeyboardLayout = false keeps hotkeys in place until it's turned back on")
        func testFollowsKeyboardLayoutFalse() throws {
            let us = try layoutTable("com.apple.keylayout.US")
            let dvorak = try layoutTable("com.apple.keylayout.Dvorak")
            let harness = makeHarness()
            withLayout(us) {
                harness.eval("""
                    hs.eventtap.followsKeyboardLayout = false
                    var hk = hs.eventtap.bindHotkey(['cmd','alt','ctrl','shift'], 'w', () => {}, null)
                """)
                KeyboardLayout.shared.replace(with: dvorak)
                #expect(harness.evalInt("hk.keyCode") == 13)

                harness.eval("hs.eventtap.followsKeyboardLayout = true")
                #expect(harness.evalInt("hk.keyCode") == 43)

                harness.eval("hs.eventtap.removeHotkey(hk)")
            }
            #expect(!harness.hasException)
        }
    }

    // MARK: - Suite 5: bindHotkey API structure

    @Suite("hs.eventtap.bindHotkey API structure tests")
    struct HSEventTapBindHotkeyStructureTests {

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSEventTapModule.self, as: "eventtap")
            return harness
        }

        @Test("bindHotkey is a function")
        func testBindHotkeyIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.bindHotkey") == "function")
        }

        @Test("removeHotkey is a function")
        func testRemoveHotkeyIsFunction() {
            #expect(makeHarness().evalTypeOf("hs.eventtap.removeHotkey") == "function")
        }

        @Test("bindHotkey with valid args returns an object")
        func testBindHotkeyReturnsObject() {
            let harness = makeHarness()
            harness.eval("var hk = hs.eventtap.bindHotkey(['cmd'], 'h', () => {}, () => {})")
            harness.expectTrue("typeof hk === 'object' && hk !== null")
            #expect(harness.evalTypeOf("hk.enable") == "function")
            #expect(harness.evalTypeOf("hk.disable") == "function")
            #expect(harness.evalTypeOf("hk.isEnabled") == "function")
            #expect(!harness.hasException)
        }

        @Test("bindHotkey with fn modifier returns an object")
        func testBindHotkeyFnModifier() {
            let harness = makeHarness()
            harness.eval("var hk = hs.eventtap.bindHotkey(['fn'], 'f1', () => {}, () => {})")
            harness.expectTrue("typeof hk === 'object' && hk !== null")
            #expect(!harness.hasException)
        }

        @Test("bindHotkey with side-specific modifier returns an object")
        func testBindHotkeySideSpecificModifier() {
            let harness = makeHarness()
            for mod in ["leftCmd", "rightCmd", "leftAlt", "rightAlt", "leftCtrl", "rightCtrl", "leftShift", "rightShift"] {
                harness.eval("var hk = hs.eventtap.bindHotkey(['\(mod)'], 'a', () => {}, () => {})")
                harness.expectTrue("typeof hk === 'object' && hk !== null")
                #expect(!harness.hasException, "bindHotkey with '\(mod)' should succeed")
            }
        }

        @Test("bindHotkey with unknown key returns null")
        func testBindHotkeyUnknownKeyReturnsNull() {
            let harness = makeHarness()
            harness.eval("var hk = hs.eventtap.bindHotkey(['cmd'], 'notakey', () => {}, () => {})")
            harness.expectTrue("hk === null || hk === undefined")
            #expect(!harness.hasException)
        }

        @Test("bindHotkey with unknown modifier returns null")
        func testBindHotkeyUnknownModifierReturnsNull() {
            let harness = makeHarness()
            harness.eval("var hk = hs.eventtap.bindHotkey(['supermod'], 'h', () => {}, () => {})")
            harness.expectTrue("hk === null || hk === undefined")
            #expect(!harness.hasException)
        }

        @Test("bindHotkey auto-enables the hotkey")
        func testBindHotkeyAutoEnables() {
            let harness = makeHarness()
            harness.eval("var hk = hs.eventtap.bindHotkey(['cmd'], 'h', () => {}, () => {})")
            harness.expectTrue("hk.isEnabled() === true")
            #expect(!harness.hasException)
        }

        @Test("disable makes isEnabled return false")
        func testBindHotkeyDisable() {
            let harness = makeHarness()
            harness.eval("var hk = hs.eventtap.bindHotkey(['cmd'], 'h', () => {}, () => {})")
            harness.eval("hk.disable()")
            harness.expectTrue("hk.isEnabled() === false")
            #expect(!harness.hasException)
        }

        @Test("onPressed is settable after bindHotkey")
        func testBindHotkeyCallbackSettable() {
            let harness = makeHarness()
            harness.eval("var hk = hs.eventtap.bindHotkey(['cmd'], 'h', () => {}, () => {})")
            harness.eval("hk.onPressed = () => {}")
            #expect(!harness.hasException)
        }

        // MARK: - Memory Leak Tests

        @Test("Active HSEventTap is released after shutdown")
        func testEventTapDoesNotLeakAfterReload() {
            let tracker = WeakLeakTracker()
            autoreleasepool {
                let harness = JSTestHarness()
                harness.loadModule(HSEventTapModule.self, as: "eventtap")
                // Create and start the tap. start() makes it active in the module's tracker (if
                // Accessibility is granted, creating a real CGEventTap) or leaves it inactive (if
                // not). Either way, shutdown() → destroy() → stop() and removeAllObjects() release
                // it, regardless of whether it actually captured events.
                harness.eval("var tap = hs.eventtap.addWatcher([hs.eventtap.eventTypes.keyDown], function(e) { return true }, true)")
                harness.eval("tap.start()")
                if let obj = harness.evalValue("tap")?.toObjectOf(HSEventTap.self) as? HSEventTap {
                    tracker.track(obj)
                }
                harness.eval("tap = null")
                harness.shutdownForLeakTest()
            }
            tracker.assertNoLeaks()
        }
    }
}
