//
//  HSUIIntegrationTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
import AVFoundation
import AppKit
import SwiftUI
@testable import Hammerspoon_2

@Suite("hs.ui tests", .serialized)
struct HSUITests {

    // MARK: - Suite 1: API structure

    @Suite("hs.ui API structure tests")
    struct HSUIStructureTests {

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSUIModule.self, as: "ui")
            return harness
        }

        @Test("hs.ui is an object")
        func testModuleIsObject() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.ui") == "object")
        }

        @Test("window is a function")
        func testWindowIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.ui.window") == "function")
        }

        @Test("alert is a function")
        func testAlertIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.ui.alert") == "function")
        }

        @Test("dialog is a function")
        func testDialogIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.ui.dialog") == "function")
        }

        @Test("textPrompt is a function")
        func testTextPromptIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.ui.textPrompt") == "function")
        }

        @Test("filePicker is a function")
        func testFilePickerIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.ui.filePicker") == "function")
        }

        @Test("string is a function")
        func testStringIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.ui.string") == "function")
        }

        @Test("window() returns an object")
        func testWindowReturnsObject() {
            let harness = makeHarness()
            harness.eval("var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})")
            #expect(harness.evalTypeOf("w") == "object")
            #expect(!harness.hasException)
        }

        @Test("HSUIWindow.typeName is HSUIWindow")
        func testWindowTypeName() {
            makeHarness().expectEqual(
                "hs.ui.window({x: 0, y: 0, w: 100, h: 100}).typeName",
                "HSUIWindow"
            )
        }

        @Test("HSUIWindow has show function")
        func testWindowShowIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.ui.window({x:0, y:0, w:100, h:100}).show") == "function")
        }

        @Test("HSUIWindow has destroy function")
        func testWindowDestroyIsFunction() {
            let harness = makeHarness()
            #expect(harness.evalTypeOf("hs.ui.window({x:0, y:0, w:100, h:100}).destroy") == "function")
        }

        @Test("alert() returns an object")
        func testAlertReturnsObject() {
            let harness = makeHarness()
            harness.eval("var a = hs.ui.alert('Test')")
            #expect(harness.evalTypeOf("a") == "object")
            #expect(!harness.hasException)
        }

        @Test("HSUIAlert.typeName is HSUIAlert")
        func testAlertTypeName() {
            makeHarness().expectEqual("hs.ui.alert('Test').typeName", "HSUIAlert")
        }

        @Test("dialog() returns an object")
        func testDialogReturnsObject() {
            let harness = makeHarness()
            harness.eval("var d = hs.ui.dialog('Test')")
            #expect(harness.evalTypeOf("d") == "object")
            #expect(!harness.hasException)
        }
    }

    // MARK: - Suite 2: Builder color argument coercion
    //
    // fill(), stroke(), foregroundColor(), and backgroundColor() accept either a hex
    // color string or an HSColor object via HSColor.fromJSValue(). Regression coverage
    // for a bug where these were typed strictly to HSColor, so passing a plain string
    // (as shown in this file's own docstring examples) raised
    // "TypeError: Argument does not match Objective-C Class".

    @Suite("hs.ui builder color arguments")
    struct HSUIColorArgumentTests {

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSUIModule.self, as: "ui")
            return harness
        }

        @Test("colour strings accept 'clear' as well as hex")
        func testClearColourString() throws {
            let harness = makeHarness()
            let clear = try #require(HSColor.fromJSValue(JSValue(object: "clear", in: harness.context)))
            #expect(clear.nsColor.alphaComponent == 0)
            #expect(HSColor.nsColor(from: JSValue(object: "CLEAR", in: harness.context))?.alphaComponent == 0)
            #expect(HSColor.nsColor(from: JSValue(object: "clearly", in: harness.context)) == nil)
            harness.eval("""
                var reactive = HSColor.hex("#FF0000")
                reactive.set("clear")
                hs.ui.window({x: 0, y: 0, w: 100, h: 100}).rectangle().fill("clear").stroke(reactive)
            """)
            #expect(!harness.hasException)
            #expect(harness.evalDouble("reactive.toJSON().alpha") == 0)
        }

        @Test("fill() accepts a hex color string")
        func testFillAcceptsHexString() {
            let harness = makeHarness()
            harness.eval("""
                hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .rectangle()
                        .fill("#4A90E2")
            """)
            #expect(!harness.hasException)
        }

        @Test("fill() accepts an HSColor object")
        func testFillAcceptsHSColor() {
            let harness = makeHarness()
            harness.eval("""
                hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .rectangle()
                        .fill(HSColor.hex("#4A90E2"))
            """)
            #expect(!harness.hasException)
        }

        @Test("stroke() accepts a hex color string")
        func testStrokeAcceptsHexString() {
            let harness = makeHarness()
            harness.eval("""
                hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .rectangle()
                        .stroke("#000000")
            """)
            #expect(!harness.hasException)
        }

        @Test("foregroundColor() accepts a hex color string")
        func testForegroundColorAcceptsHexString() {
            let harness = makeHarness()
            harness.eval("""
                hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .text("Dashboard")
                        .foregroundColor("#FFFFFF")
            """)
            #expect(!harness.hasException)
        }

        @Test("backgroundColor() accepts a hex color string")
        func testBackgroundColorAcceptsHexString() {
            let harness = makeHarness()
            harness.eval("""
                hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .backgroundColor("#2C3E50")
            """)
            #expect(!harness.hasException)
        }

        @Test("fill() with an invalid argument logs an error but does not throw")
        func testFillInvalidArgumentDoesNotThrow() {
            let harness = makeHarness()
            harness.eval("""
                hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .rectangle()
                        .fill(42)
            """)
            #expect(!harness.hasException)
        }

        @Test("HSUIWindow docstring dashboard example builds without throwing")
        func testDashboardDocstringExample() {
            let harness = makeHarness()
            harness.eval("""
                hs.ui.window({x: 100, y: 100, w: 300, h: 200})
                    .vstack()
                        .spacing(10)
                        .padding(20)
                        .text("Dashboard")
                            .font(HSFont.largeTitle())
                            .foregroundColor("#FFFFFF")
                        .rectangle()
                            .fill("#4A90E2")
                            .cornerRadius(10)
                            .frame({w: "90%", h: 80})
                    .end()
                    .backgroundColor("#2C3E50")
            """)
            #expect(!harness.hasException)
        }
    }

    // MARK: - Suite 2a: container content functions

    @Suite("hs.ui container content functions")
    struct HSUIContainerContentTests {

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSUIModule.self, as: "ui")
            return harness
        }

        /// The shape of `window`'s element tree as a compact string, e.g. "V[T,H[C]]".
        private func shape(of window: String, in harness: JSTestHarness) -> String? {
            guard let uiWindow = harness.evalValue(window)?.toObject() as? HSUIWindow,
                  let root = uiWindow.rootElementForTesting else { return nil }
            return describe(root)
        }

        private func describe(_ element: any HSUIElement) -> String {
            let letter: String = switch element {
            case is UIVStack: "V"
            case is UIHStack: "H"
            case is UIZStack: "Z"
            case is UIText: "T"
            case is UIRectangle: "R"
            case is UICircle: "C"
            case is UISpacer: "S"
            default: "?"
            }
            guard let container = element as? any UIContainer else { return letter }
            return letter + "[" + container.children.map(describe).joined(separator: ",") + "]"
        }

        @Test("content functions nest to arbitrary depth")
        func testNestedContentFunctions() {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .vstack(w => w
                        .text("title")
                        .hstack(w => w
                            .circle()
                            .zstack(w => w
                                .rectangle()
                                .vstack(w => w.text("deep"))
                            )
                            .spacer()
                        )
                        .rectangle()
                    )
            """)
            #expect(!harness.hasException)
            #expect(shape(of: "w", in: harness) == "V[T,H[C,Z[R,V[T]],S],R]")
        }

        @Test("the content function is called with the window")
        func testContentFunctionReceivesWindow() {
            let harness = makeHarness()
            harness.eval("""
                var received = null
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .vstack(inner => { received = inner })
            """)
            #expect(harness.evalBool("received === w") == true)
        }

        @Test("modifiers chained after a content function apply to the container")
        func testModifiersAfterContentApplyToContainer() {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .vstack(w => w
                        .hstack(w => w.text("a").text("b"))
                            .spacing(3)
                            .padding(7)
                        .text("after")
                    )
            """)
            let window = harness.evalValue("w")?.toObject() as? HSUIWindow
            let root = window?.rootElementForTesting as? UIVStack
            let inner = root?.children.first as? UIHStack
            #expect(inner?.elementSpacing == 3)
            #expect(inner?.elementPadding == 7)
            #expect(root?.elementSpacing == 8)
            #expect(root?.elementPadding == 0)
            #expect(shape(of: "w", in: harness) == "V[H[T,T],T]")
        }

        @Test("content functions and end() can be mixed")
        func testMixingContentFunctionsAndEnd() {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .vstack()
                        .hstack(w => w
                            .zstack()
                                .circle()
                            .end()
                            .text("x")
                        )
                        .rectangle()
                    .end()
            """)
            #expect(!harness.hasException)
            #expect(shape(of: "w", in: harness) == "V[H[Z[C],T],R]")
        }

        @Test("an unbalanced end() inside a content function doesn't affect the enclosing containers")
        func testUnbalancedEndInsideContentFunction() {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .vstack(w => w
                        .hstack(w => w.text("a").end().end().end())
                        .zstack(w => w.vstack().text("never closed"))
                        .text("still in the outer vstack")
                    )
            """)
            #expect(!harness.hasException)
            #expect(shape(of: "w", in: harness) == "V[H[T],Z[V[T]],T]")
        }

        @Test("an exception thrown by a content function reaches the caller and still closes the container")
        func testThrowingContentFunction() {
            let harness = makeHarness()
            harness.eval("""
                var caught = null
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                w.vstack()
                try {
                    w.hstack(w => { w.text("before"); throw new Error("boom") })
                } catch (e) {
                    caught = e.message
                }
                w.text("after")
            """)
            #expect(!harness.hasException)
            #expect(harness.evalString("caught") == "boom")
            #expect(shape(of: "w", in: harness) == "V[H[T],T]")
        }

        @Test("destroying the window inside a content function releases the tree")
        func testDestroyInsideContentFunction() {
            let harness = makeHarness()
            weak var weakRoot: AnyObject?
            weak var weakInner: AnyObject?
            harness.registerCallback("grab") { (window: HSUIWindow) in
                let root = window.rootElementForTesting as? UIVStack
                weakRoot = root
                weakInner = root?.children.first as AnyObject?
            }
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                w.vstack(w => w
                    .hstack(w => { w.text("doomed"); grab(w); w.destroy() })
                    .text("added after destroy")
                )
            """)
            #expect(!harness.hasException)
            #expect(weakRoot == nil)
            #expect(weakInner == nil)
            // Anything added after destroy() starts a fresh tree.
            #expect(shape(of: "w", in: harness) == "T")
        }

        @Test("a non-function content argument is ignored, leaving the container open")
        func testNonFunctionContentIsIgnored() {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .vstack(42)
                        .text("inside")
                    .end()
            """)
            #expect(!harness.hasException)
            #expect(shape(of: "w", in: harness) == "V[T]")
        }
    }

    // MARK: - Suite 2b: HSUIWindow lifecycle callbacks

    @Suite("HSUIWindow lifecycle callbacks")
    struct HSUIWindowLifecycleCallbackTests {

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSUIModule.self, as: "ui")
            return harness
        }

        @Test("onShow fires after show()")
        func testOnShowFires() {
            let harness = makeHarness()
            harness.eval("""
                var shown = false
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .text("Test")
                    .onShow(() => { shown = true })
                w.show()
            """)
            #expect(harness.evalBool("shown") == true)
            #expect(!harness.hasException)
            harness.eval("w.destroy()")
        }

        @Test("onHide fires after hide()")
        func testOnHideFires() {
            let harness = makeHarness()
            harness.eval("""
                var hidden = false
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .text("Test")
                    .onHide(() => { hidden = true })
                w.show()
                w.hide()
            """)
            #expect(harness.evalBool("hidden") == true)
            #expect(!harness.hasException)
            harness.eval("w.destroy()")
        }

        @Test("The window is placed with y = 0 at the top of the primary screen, like hs.screen")
        func testWindowUsesTopDownScreenCoordinates() throws {
            let primaryHeight = try #require(NSScreen.screens.first?.frame.height)
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 10, y: 200, w: 100, h: 50}).text("Test")
                var r = hs.ui.window(new HSRect(30, 0, 120, 60)).titled(false).text("Test")
                w.show()
                r.show()
                void 0
            """)
            #expect(!harness.hasException)
            let win = try #require(harness.evalValue("w")?.toObjectOf(HSUIWindow.self) as? HSUIWindow)
            let rectWin = try #require(harness.evalValue("r")?.toObjectOf(HSUIWindow.self) as? HSUIWindow)
            let nsWindow = try #require(NSApp.windows.first { ($0.delegate as AnyObject?) === win })
            let rectNSWindow = try #require(NSApp.windows.first { ($0.delegate as AnyObject?) === rectWin })
            // A titled window's rect is the whole window, title bar included, like hs.window's frame
            #expect(nsWindow.frame == CGRect(x: 10, y: primaryHeight - 250, width: 100, height: 50))
            #expect(nsWindow.contentRect(forFrameRect: nsWindow.frame).height < 50)
            // A borderless window at y = 0 covers the menu bar: AppKit mustn't push it down below it
            #expect(rectNSWindow.frame == CGRect(x: 30, y: primaryHeight - 60, width: 120, height: 60))
            harness.eval("w.destroy(); r.destroy()")
        }

        /// `color`'s sRGB components as resolved in the named appearance, so dynamic system
        /// colors can be compared in both light and dark mode
        private func components(of color: NSColor, in appearanceName: NSAppearance.Name) -> [CGFloat] {
            var result: [CGFloat] = []
            NSAppearance(named: appearanceName)?.performAsCurrentDrawingAppearance {
                guard let rgb = color.usingColorSpace(.sRGB) else { return }
                result = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent, rgb.alphaComponent]
            }
            return result
        }

        @Test("a window's background defaults to the system window background in both appearances")
        func testDefaultBackgroundIsWindowBackground() throws {
            let harness = makeHarness()
            harness.eval("var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100}).text('Test'); w.show(); void 0")
            let win = try #require(harness.evalValue("w")?.toObjectOf(HSUIWindow.self) as? HSUIWindow)
            let nsWindow = try #require(NSApp.windows.first { ($0.delegate as AnyObject?) === win })
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let actual = components(of: nsWindow.backgroundColor, in: appearance)
                #expect(!actual.isEmpty)
                #expect(actual == components(of: .windowBackgroundColor, in: appearance))
            }
            // Dynamic, not a snapshot of whichever appearance was current when the window was made
            #expect(components(of: nsWindow.backgroundColor, in: .aqua)
                != components(of: nsWindow.backgroundColor, in: .darkAqua))
            harness.eval("w.destroy()")
        }

        @Test("backgroundColor('clear') makes the window transparent")
        func testClearBackground() throws {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .backgroundColor(" Clear ")
                    .text("Test")
                w.show()
                void 0
            """)
            #expect(!harness.hasException)
            let win = try #require(harness.evalValue("w")?.toObjectOf(HSUIWindow.self) as? HSUIWindow)
            let nsWindow = try #require(NSApp.windows.first { ($0.delegate as AnyObject?) === win })
            #expect(nsWindow.backgroundColor.alphaComponent == 0)
            #expect(!nsWindow.isOpaque)
            harness.eval("w.destroy()")
        }

        /// Shows the window built by `script` (which must assign it to `w`), and returns its
        /// NSWindow and the background its canvas draws
        private func shownBackground(_ script: String) throws -> (NSWindow, UICanvasBackground, JSTestHarness) {
            let harness = makeHarness()
            harness.eval(script + "\nw.show(); void 0")
            #expect(!harness.hasException)
            let win = try #require(harness.evalValue("w")?.toObjectOf(HSUIWindow.self) as? HSUIWindow)
            let nsWindow = try #require(NSApp.windows.first { ($0.delegate as AnyObject?) === win })
            let hosting = try #require(nsWindow.contentView as? NSHostingView<UICanvasView>)
            return (nsWindow, hosting.rootView.background, harness)
        }

        private func glass(of background: UICanvasBackground) -> UIGlassBackground? {
            guard case .glass(let glass) = background else { return nil }
            return glass
        }

        private func glassCornerRadius(of background: UICanvasBackground) -> CGFloat? {
            glass(of: background)?.cornerRadius
        }

        @Test("backgroundGlass() puts the content on glass in a transparent window with a shadow")
        func testGlassBackground() throws {
            let (nsWindow, background, harness) = try shownBackground("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100}).titled(false).backgroundGlass().text("Test")
            """)
            let options = try #require(glass(of: background))
            #expect(options == UIGlassBackground())
            #expect(options.cornerRadius == UIGlassBackground.defaultCornerRadius)
            #expect(options.style == .regular)
            #expect(options.tint == nil)
            #expect(nsWindow.backgroundColor.alphaComponent == 0)
            #expect(!nsWindow.isOpaque)
            #expect(nsWindow.hasShadow)
            harness.eval("w.destroy()")
        }

        @Test("backgroundGlass() takes a corner radius, style and tint")
        func testGlassOptions() throws {
            let (_, background, harness) = try shownBackground("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .titled(false)
                    .backgroundGlass({cornerRadius: 8, style: "clear", tint: HSColor.hex("#0A84FF40")})
                    .text("Test")
            """)
            let options = try #require(glass(of: background))
            #expect(options.cornerRadius == 8)
            #expect(options.style == .clear)
            let tint = try #require(options.tint?.usingColorSpace(.sRGB))
            #expect(abs(tint.redComponent - 0x0A / 255.0) < 0.01)
            #expect(abs(tint.greenComponent - 0x84 / 255.0) < 0.01)
            #expect(abs(tint.blueComponent - 1) < 0.01)
            #expect(abs(tint.alphaComponent - 0x40 / 255.0) < 0.01)
            harness.eval("w.destroy()")
        }

        @Test("backgroundGlass() leaves a titled window's background alone")
        func testGlassTitledWindow() throws {
            let (nsWindow, background, harness) = try shownBackground("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100}).backgroundGlass({}).text("Test")
            """)
            #expect(glassCornerRadius(of: background) == nil)
            #expect(nsWindow.backgroundColor.usingColorSpace(.sRGB)?.alphaComponent == 1)
            harness.eval("w.destroy()")
        }

        @Test("backgroundColor() and backgroundGlass() replace each other, the last one winning")
        func testGlassAndColorReplaceEachOther() throws {
            let (colorWindow, colorBackground, colorHarness) = try shownBackground("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .titled(false).backgroundGlass().backgroundColor("#FF0000").text("Test")
            """)
            #expect(glassCornerRadius(of: colorBackground) == nil)
            #expect(colorWindow.backgroundColor.alphaComponent == 1)
            colorHarness.eval("w.destroy()")

            let (_, glassBackground, glassHarness) = try shownBackground("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .titled(false).backgroundColor("#FF0000").backgroundGlass().text("Test")
            """)
            #expect(glassCornerRadius(of: glassBackground) == UIGlassBackground.defaultCornerRadius)
            glassHarness.eval("w.destroy()")
        }

        @Test("an invalid backgroundGlass() tint keeps the glass set before it")
        func testGlassInvalidTintKeepsEarlierGlass() throws {
            let (_, background, harness) = try shownBackground("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .titled(false)
                    .backgroundGlass({cornerRadius: 8})
                    .backgroundGlass({tint: "#GGGGGG"})
                    .text("Test")
            """)
            #expect(glass(of: background) == UIGlassBackground(cornerRadius: 8))
            harness.eval("w.destroy()")
        }

        @Test("backgroundGlass() with invalid options logs an error, doesn't throw, and leaves the background alone",
              arguments: [
                  "'big'",
                  "{style: 'frosted'}",
                  "{tint: 42}",
                  "{tint: '#GGGGGG'}",
                  "{cornerRadius: 'round'}",
              ])
        func testGlassInvalidOptions(options: String) throws {
            let (nsWindow, background, harness) = try shownBackground("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100}).titled(false).backgroundGlass(\(options)).text("Test")
            """)
            #expect(glassCornerRadius(of: background) == nil)
            #expect(nsWindow.backgroundColor.usingColorSpace(.sRGB)?.alphaComponent == 1)
            harness.eval("w.destroy()")
        }

        @Test("onHide does not fire if the window was never shown")
        func testOnHideDoesNotFireWithoutShow() {
            let harness = makeHarness()
            harness.eval("""
                var hidden = false
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .text("Test")
                    .onHide(() => { hidden = true })
                w.hide()
            """)
            #expect(harness.evalBool("hidden") == false)
            #expect(!harness.hasException)
        }

        @Test("Clicking the close button (windowWillClose) fires onHide, not onDestroy")
        func testCloseButtonFiresOnHideNotOnDestroy() async {
            let harness = makeHarness()
            harness.eval("""
                var hideCount = 0
                var destroyCount = 0
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .text("Test")
                    .onHide(() => { hideCount++ })
                    .onDestroy(() => { destroyCount++ })
                w.show()
            """)
            guard let win = harness.evalValue("w")?.toObjectOf(HSUIWindow.self) as? HSUIWindow else {
                Issue.record("Could not resolve HSUIWindow from JS value")
                return
            }
            // Simulates AppKit notifying the delegate that the user clicked the
            // traffic-light close button. Clicking that button only hides the window
            // from Hammerspoon's perspective, so it should fire onHide, not onDestroy.
            // windowWillClose defers to a MainActor Task, so this needs an async wait
            // rather than firing synchronously.
            let nsWindow = NSApp.windows.first { ($0.delegate as AnyObject?) === win }
            #expect(nsWindow != nil)
            win.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: nsWindow))
            let fired = await harness.waitForAsync { harness.evalInt("hideCount") == 1 }
            #expect(fired)
            #expect(harness.evalInt("destroyCount") == 0)
            harness.eval("w.destroy()")
        }

        @Test("onDestroy fires after destroy()")
        func testOnDestroyFires() {
            let harness = makeHarness()
            harness.eval("""
                var destroyed = false
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .text("Test")
                    .onDestroy(() => { destroyed = true })
                w.show()
                w.destroy()
            """)
            #expect(harness.evalBool("destroyed") == true)
            #expect(!harness.hasException)
        }

        @Test("onDestroy does not fire on hide()")
        func testOnDestroyDoesNotFireOnHide() {
            let harness = makeHarness()
            harness.eval("""
                var destroyed = false
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .text("Test")
                    .onDestroy(() => { destroyed = true })
                w.show()
                w.hide()
            """)
            #expect(harness.evalBool("destroyed") == false)
            #expect(!harness.hasException)
            harness.eval("w.destroy()")
        }

        @Test("show() restores a minimized window")
        func testShowRestoresMinimizedWindow() async throws {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 100, y: 100, w: 200, h: 200})
                    .text("Test")
                w.show()
                void 0
            """)
            let win = try #require(harness.evalValue("w")?.toObjectOf(HSUIWindow.self) as? HSUIWindow)
            let nsWindow = try #require(NSApp.windows.first { ($0.delegate as AnyObject?) === win })

            // Minimizing and restoring animate, so wait for each to finish
            nsWindow.miniaturize(nil)
            #expect(await harness.waitForAsync(timeout: 5) { nsWindow.isMiniaturized })

            harness.eval("w.show(); void 0")
            #expect(await harness.waitForAsync(timeout: 5) { !nsWindow.isMiniaturized && nsWindow.isVisible })
            #expect(!harness.hasException)
            harness.eval("w.destroy()")
        }

        @Test("onShow/onHide/onDestroy return the window for chaining")
        func testLifecycleCallbacksReturnWindow() {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .text("Test")
                var chained = w.onShow(() => {}).onHide(() => {}).onDestroy(() => {})
            """)
            #expect(harness.evalTypeOf("chained") == "object")
            #expect(!harness.hasException)
            harness.eval("chained.destroy()")
        }
    }

    @Suite("HSUIWindow behavior(), behaviorList() and live setters")
    struct HSUIWindowBehaviorTests {

        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSUIModule.self, as: "ui")
            return harness
        }

        private func nsWindow(_ harness: JSTestHarness) throws -> NSWindow {
            let win = try #require(harness.evalValue("w")?.toObjectOf(HSUIWindow.self) as? HSUIWindow)
            return try #require(NSApp.windows.first { ($0.delegate as AnyObject?) === win })
        }

        @Test("allowKeyboardFocus() decides whether the window can become key",
              arguments: [true, false], [true, false])
        func testAllowKeyboardFocus(titled: Bool, enable: Bool) throws {
            let harness = makeHarness()

            // Without the modifier, AppKit lets only titled windows become key
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .titled(\(titled))
                    .text("Test")
                    .show()
                void 0
            """)
            #expect(!harness.hasException)
            #expect(try nsWindow(harness).canBecomeKey == titled)
            harness.eval("w.destroy()")

            // Set before show(), and chainable
            harness.eval("""
                w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .titled(\(titled))
                    .text("Test")
                var chained = w.allowKeyboardFocus(\(enable))
                w.show()
                void 0
            """)
            defer { harness.eval("w.destroy()") }
            #expect(!harness.hasException)
            #expect(harness.evalBool("chained === w") == true)
            let window = try nsWindow(harness)
            #expect(window.canBecomeKey == enable)

            // Changed after show(), on the live window
            harness.eval("w.allowKeyboardFocus(\(!enable)); void 0")
            #expect(!harness.hasException)
            #expect(window.canBecomeKey == !enable)
        }

        @Test("setFrame() moves and resizes the window, keeping any keys left out",
              arguments: [true, false])
        func testSetFrame(titled: Bool) throws {
            let primaryHeight = try #require(NSScreen.screens.first?.frame.height)
            let harness = makeHarness()

            // Before show(): the window opens with the new frame, and the call chains
            harness.eval("""
                var w = hs.ui.window({x: 100, y: 200, w: 200, h: 150})
                    .titled(\(titled))
                    .text("Test")
                var chained = w.setFrame({w: 260})
                w.show()
                void 0
            """)
            defer { harness.eval("w.destroy()") }
            #expect(!harness.hasException)
            #expect(harness.evalBool("chained === w") == true)
            let window = try nsWindow(harness)
            #expect(window.frame == CGRect(x: 100, y: primaryHeight - 350, width: 260, height: 150))

            // After show(), on the live window, whether or not it's resizable by the user
            harness.eval("w.setFrame({x: 50, h: 300}); void 0")
            #expect(!harness.hasException)
            #expect(window.frame == CGRect(x: 50, y: primaryHeight - 500, width: 260, height: 300))

            // An HSRect replaces the whole frame
            harness.eval("w.setFrame(new HSRect(120, 220, 180, 90)); void 0")
            #expect(!harness.hasException)
            #expect(window.frame == CGRect(x: 120, y: primaryHeight - 310, width: 180, height: 90))
        }

        @Test("acceptFirstClick() sets whether the window passes its first click on", arguments: [true, false])
        func testAcceptFirstClickSetting(enable: Bool) throws {
            let harness = makeHarness()

            // Off by default
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100}).text("Test").show()
                void 0
            """)
            #expect(!harness.hasException)
            #expect(try #require(nsWindow(harness) as? HSUIWindowNSWindow).acceptsFirstClick == false)
            harness.eval("w.destroy()")

            // Set before show(), and chainable
            harness.eval("""
                w = hs.ui.window({x: 0, y: 0, w: 100, h: 100}).text("Test")
                var chained = w.acceptFirstClick(\(enable))
                w.show()
                void 0
            """)
            defer { harness.eval("w.destroy()") }
            #expect(!harness.hasException)
            #expect(harness.evalBool("chained === w") == true)
            let window = try #require(nsWindow(harness) as? HSUIWindowNSWindow)
            #expect(window.acceptsFirstClick == enable)

            // Changed after show(), on the live window
            harness.eval("w.acceptFirstClick(\(!enable)); void 0")
            #expect(!harness.hasException)
            #expect(window.acceptsFirstClick == !enable)
        }

        /// Records the mouse events it gets, and like most views, doesn't accept first mouse
        private final class MouseRecordingView: NSView {
            var events: [NSEvent.EventType] = []
            override func mouseDown(with event: NSEvent) { events.append(event.type) }
            override func mouseDragged(with event: NSEvent) { events.append(event.type) }
            override func mouseUp(with event: NSEvent) { events.append(event.type) }
        }

        /// Sends synthetic left-button events to the window, at a point in its content
        private func send(_ types: [NSEvent.EventType], at point: NSPoint = NSPoint(x: 50, y: 50),
                          to window: NSWindow) throws {
            for type in types {
                let event = try #require(NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                ))
                window.sendEvent(event)
            }
        }

        /// Makes another window key, so the next click on an hs.ui window is a first click
        private func focusAnotherWindow() -> NSWindow {
            let other = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 100, height: 100),
                                 styleMask: [.titled], backing: .buffered, defer: false)
            other.isReleasedWhenClosed = false
            other.makeKeyAndOrderFront(nil)
            return other
        }

        @Test("With acceptFirstClick(), the click that focuses the window reaches its content, once",
              arguments: [true, false])
        func testAcceptFirstClickDelivery(enable: Bool) throws {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .acceptFirstClick(\(enable))
                    .text("Test")
                    .show()
                void 0
            """)
            defer { harness.eval("w.destroy()") }
            #expect(!harness.hasException)
            let window = try nsWindow(harness)

            let other = focusAnotherWindow()
            defer { other.close() }
            #expect(window.canBecomeKey)
            #expect(!window.isKeyWindow)

            let view = MouseRecordingView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
            let original = window.contentView
            window.contentView = view
            defer { window.contentView = original }

            // The drags and mouse-up follow the mouse-down to the same view, even off it
            try send([.leftMouseDown], to: window)
            try send([.leftMouseDragged], at: NSPoint(x: 60, y: 60), to: window)
            try send([.leftMouseDragged, .leftMouseUp], at: NSPoint(x: 150, y: 150), to: window)
            #expect(view.events == (enable ? [.leftMouseDown, .leftMouseDragged, .leftMouseDragged, .leftMouseUp] : []))
        }

        @Test("acceptFirstClick() doesn't repeat a click AppKit already passed on")
        func testAcceptFirstClickNoDuplicates() throws {
            let harness = makeHarness()
            // Borderless, so the window can't become key, and AppKit passes every click on
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .titled(false)
                    .acceptFirstClick(true)
                    .text("Test")
                    .show()
                void 0
            """)
            defer { harness.eval("w.destroy()") }
            #expect(!harness.hasException)
            let window = try nsWindow(harness)

            let view = MouseRecordingView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
            let original = window.contentView
            window.contentView = view
            defer { window.contentView = original }

            try send([.leftMouseDown, .leftMouseDragged, .leftMouseUp], to: window)
            #expect(view.events == [.leftMouseDown, .leftMouseDragged, .leftMouseUp])
        }

        @Test("acceptFirstClick() doesn't send a later click's events to a view that missed its mouse-up")
        func testAcceptFirstClickStaleTarget() throws {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .acceptFirstClick(true)
                    .text("Test")
                    .show()
                void 0
            """)
            defer { harness.eval("w.destroy()") }
            #expect(!harness.hasException)
            let window = try #require(try nsWindow(harness) as? HSUIWindowNSWindow)

            let other = focusAnotherWindow()
            defer { other.close() }

            let left = MouseRecordingView(frame: NSRect(x: 0, y: 0, width: 50, height: 100))
            let right = MouseRecordingView(frame: NSRect(x: 50, y: 0, width: 50, height: 100))
            let container = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
            container.addSubview(left)
            container.addSubview(right)
            let original = window.contentView
            window.contentView = container
            defer { window.contentView = original }

            // A first click on the left view whose mouse-up never arrives
            try send([.leftMouseDown], at: NSPoint(x: 25, y: 50), to: window)
            #expect(left.events == [.leftMouseDown])

            // The next click is one AppKit delivers itself, so the window doesn't hand it on.
            // Its drags and mouse-up must go to the right view, not the left view's stale target.
            window.canBecomeKeyOverride = false
            defer { window.canBecomeKeyOverride = nil }
            try send([.leftMouseDown, .leftMouseDragged, .leftMouseUp], at: NSPoint(x: 75, y: 50), to: window)
            #expect(left.events == [.leftMouseDown])
            #expect(right.events == [.leftMouseDown, .leftMouseDragged, .leftMouseUp])
        }

        @Test("behaviorList() set before show() is applied to the window")
        func testBehaviorListBeforeShow() throws {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    .behaviorList(["canJoinAllSpaces", "fullScreenAuxiliary"])
                    .text("Test")
                w.show()
                void 0
            """)
            #expect(try nsWindow(harness).collectionBehavior == [.canJoinAllSpaces, .fullScreenAuxiliary])
            #expect(!harness.hasException)
            harness.eval("w.destroy()")
        }

        @Test("behaviorList() called after show() updates the window")
        func testBehaviorListAfterShow() throws {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100}).text("Test")
                w.show()
                w.behaviorList(["stationary", "ignoresCycle"])
                void 0
            """)
            #expect(try nsWindow(harness).collectionBehavior == [.stationary, .ignoresCycle])
            #expect(!harness.hasException)
            harness.eval("w.destroy()")
        }

        @Test("behaviorList() ignores unknown names and chains")
        func testBehaviorListIgnoresUnknownNames() throws {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                var chained = w.behaviorList(["nonsense", "transient"]).text("Test")
                w.show()
                void 0
            """)
            #expect(harness.evalTypeOf("chained") == "object")
            #expect(try nsWindow(harness).collectionBehavior == [.transient])
            #expect(!harness.hasException)
            harness.eval("w.destroy()")
        }

        @Test("behavior() replaces the behavior with a single name, and ignores unknown names")
        func testBehaviorSingleName() throws {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100}).text("Test")
                w.show()
                w.behaviorList(["stationary", "ignoresCycle"])
                var chained = w.behavior("canJoinAllSpaces").behavior("nonsense")
                void 0
            """)
            #expect(harness.evalTypeOf("chained") == "object")
            #expect(try nsWindow(harness).collectionBehavior == [.canJoinAllSpaces])
            harness.eval("w.behavior('default')")
            #expect(try nsWindow(harness).collectionBehavior == [])
            #expect(!harness.hasException)
            harness.eval("w.destroy()")
        }

        // canJoinAllSpaces + moveToActiveSpace makes AppKit raise an uncaught
        // NSInternalInconsistencyException, so without the check this test would crash the runner
        @Test("behaviorList() throws for mutually exclusive behaviors and keeps the old one",
              arguments: [
                ["canJoinAllSpaces", "moveToActiveSpace"],
                ["managed", "stationary"],
                ["participatesInCycle", "ignoresCycle"],
                ["fullScreenPrimary", "fullScreenAuxiliary"],
                ["fullScreenAllowsTiling", "fullScreenDisallowsTiling"],
              ])
        func testConflictingBehaviorsThrow(names: [String]) throws {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100}).text("Test").behavior("transient")
                var beforeShowError = null
                try { w.behaviorList(\(names)) } catch (e) { beforeShowError = e.message }
                w.show()
                var afterShowError = null
                try { w.behaviorList(\(names)) } catch (e) { afterShowError = e.message }
                void 0
            """)
            #expect(!harness.hasException)
            #expect(harness.evalString("beforeShowError")?.contains("cannot be combined") == true)
            #expect(harness.evalString("afterShowError")?.contains("cannot be combined") == true)
            #expect(try nsWindow(harness).collectionBehavior == [.transient])
            harness.eval("w.destroy()")
        }

        @Test("level() and windowTitle() called after show() update the window")
        func testLevelAndTitleAfterShow() throws {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100}).text("Test")
                w.show()
                w.level("screenSaver").windowTitle("Updated")
                void 0
            """)
            let window = try nsWindow(harness)
            #expect(window.level == .screenSaver)
            #expect(window.title == "Updated")
            #expect(!harness.hasException)
            harness.eval("w.destroy()")
        }
    }

    // MARK: - Layout: fixed sizes, percentages and the window's size

    @Suite("hs.ui layout and window sizing")
    struct HSUILayoutTests {
        private func makeHarness() -> JSTestHarness {
            let harness = JSTestHarness()
            harness.loadModule(HSUIModule.self, as: "ui")
            return harness
        }

        /// An element that records the size it's laid out at. With a `fixedSize` it stands in for
        /// content with a size of its own (text, an image); without one it fills, like a shape.
        final class SizeProbe: FrameModifiable {
            var elementFrame: UIFrame?
            let fixedSize: CGSize?
            var size: CGSize = .zero

            init(_ frame: UIFrame? = nil, fixedSize: CGSize? = nil) {
                self.elementFrame = frame
                self.fixedSize = fixedSize
            }

            func toSwiftUI() -> AnyView {
                let content = fixedSize.map { AnyView(Color.red.frame(width: $0.width, height: $0.height)) }
                    ?? AnyView(Rectangle())
                return AnyView(
                    content
                        .uiFrame(elementFrame)
                        .onGeometryChange(for: CGSize.self, of: { $0.size }, action: { [weak self] in self?.size = $0 })
                )
            }
        }

        /// A borderless window showing `root` the way HSUIWindow does, with a content area of `size`
        private func host(_ root: any HSUIElement, size: CGSize) -> NSWindow {
            let window = NSWindow(contentRect: NSRect(origin: CGPoint(x: 100, y: 100), size: size),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: UICanvasView(element: root, background: .color(.clear)))
            window.orderFrontRegardless()
            settle(window)
            return window
        }

        private func settle(_ window: NSWindow) {
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        }

        private func resize(_ window: NSWindow, to size: CGSize) {
            window.setContentSize(size)
            settle(window)
        }

        private func stack(_ stack: some UIContainer & SpacingModifiable, _ children: [any HSUIElement]) -> some UIContainer {
            stack.elementSpacing = 0
            children.forEach(stack.addChild)
            return stack
        }

        @Test("A percentage in a vstack is a share of the stack, and follows the window as it resizes")
        func testVStackPercentageFollowsWindow() {
            let half = SizeProbe(UIFrame(height: .percentage(0.5)))
            let fixed = SizeProbe(fixedSize: CGSize(width: 50, height: 40))
            let window = host(stack(UIVStack(), [half, fixed]), size: CGSize(width: 200, height: 200))
            defer { window.close() }

            #expect(half.size == CGSize(width: 200, height: 100))
            #expect(fixed.size == CGSize(width: 50, height: 40))

            resize(window, to: CGSize(width: 400, height: 300))
            #expect(half.size == CGSize(width: 400, height: 150))
            #expect(fixed.size == CGSize(width: 50, height: 40))
        }

        @Test("A percentage in an hstack is a share of the stack's width")
        func testHStackPercentage() {
            let quarter = SizeProbe(UIFrame(width: .percentage(0.25)))
            let fixed = SizeProbe(fixedSize: CGSize(width: 50, height: 40))
            let window = host(stack(UIHStack(), [quarter, fixed]), size: CGSize(width: 200, height: 100))
            defer { window.close() }

            #expect(quarter.size == CGSize(width: 50, height: 100))
            resize(window, to: CGSize(width: 400, height: 100))
            #expect(quarter.size == CGSize(width: 100, height: 100))
        }

        @Test("Elements that fill share what the fixed-size ones leave, as the window resizes")
        func testFillSharesRemainingSpace() {
            let fixed = SizeProbe(fixedSize: CGSize(width: 50, height: 40))
            let first = SizeProbe(UIFrame(height: .fill))
            let second = SizeProbe()
            let window = host(stack(UIVStack(), [fixed, first, second]), size: CGSize(width: 200, height: 200))
            defer { window.close() }

            #expect(first.size.height == 80)
            #expect(second.size.height == 80)
            resize(window, to: CGSize(width: 200, height: 400))
            #expect(first.size.height == 180)
            #expect(second.size.height == 180)
            #expect(fixed.size == CGSize(width: 50, height: 40))
        }

        @Test("An element that fills leaves room for a later one's minimum, rather than pushing it out of the stack")
        func testFillLeavesRoomForLaterMinimum() {
            let first = SizeProbe()
            let fixed = SizeProbe(fixedSize: CGSize(width: 50, height: 160))
            let filling = SizeProbe()
            let zstack = UIZStack()
            zstack.addChild(filling)
            zstack.addChild(fixed)
            let window = host(stack(UIVStack(), [first, zstack]), size: CGSize(width: 200, height: 200))
            defer { window.close() }

            #expect(first.size.height + filling.size.height == 200)
            #expect(filling.size.height >= 160)
            #expect(fixed.size == CGSize(width: 50, height: 160))
        }

        @Test("Percentages along a stack are shares of the space left after its spacing, so 50% + 50% fills it")
        func testPercentagesAllowForSpacing() {
            let first = SizeProbe(UIFrame(height: .percentage(0.5)))
            let second = SizeProbe(UIFrame(height: .percentage(0.5)))
            let vstack = UIVStack()
            vstack.elementSpacing = 10
            vstack.addChild(first)
            vstack.addChild(second)
            let window = host(vstack, size: CGSize(width: 200, height: 210))
            defer { window.close() }

            #expect(first.size.height == 100)
            #expect(second.size.height == 100)
        }

        @Test("A percentage on the window's outermost element is a share of the window")
        func testRootPercentageIsShareOfWindow() {
            let probe = SizeProbe(UIFrame(width: .percentage(0.5), height: .percentage(0.25)))
            let window = host(probe, size: CGSize(width: 200, height: 200))
            defer { window.close() }

            #expect(probe.size == CGSize(width: 100, height: 50))
            resize(window, to: CGSize(width: 400, height: 400))
            #expect(probe.size == CGSize(width: 200, height: 100))
        }

        @Test("A percentage of a zstack is a share of the zstack, which is as big as its largest child")
        func testZStackPercentage() {
            let fixed = SizeProbe(fixedSize: CGSize(width: 120, height: 60))
            let half = SizeProbe(UIFrame(width: .percentage(0.5), height: .percentage(0.5)))
            let zstack = UIZStack()
            zstack.addChild(fixed)
            zstack.addChild(half)
            // The zstack is the window's outermost element, so it's offered the whole window
            let window = host(zstack, size: CGSize(width: 200, height: 200))
            defer { window.close() }

            #expect(half.size == CGSize(width: 100, height: 100))
            #expect(fixed.size == CGSize(width: 120, height: 60))
        }

        @Test("The window can't be made smaller than its fixed-size content, and getFrame() says where it stopped",
              arguments: [true, false])
        func testFixedContentSetsMinimumSize(titled: Bool) throws {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 100, y: 100, w: 300, h: 300})
                    .titled(\(titled))
                    .vstack(w => w
                        .rectangle().fill("#ff0000").frame({w: 200, h: 150})
                        .rectangle().fill("#00ff00").frame({w: "50%", h: "fill"})
                    )
                    .spacing(0)
                    .show()
                void 0
            """)
            defer { harness.eval("w.destroy()") }
            #expect(!harness.hasException)
            let window = try #require(harness.evalValue("w")?.toObjectOf(HSUIWindow.self) as? HSUIWindow)
            let nsWindow = try #require(NSApp.windows.first { ($0.delegate as AnyObject?) === window })
            let minimum = NSWindow.frameRect(forContentRect: CGRect(x: 0, y: 0, width: 200, height: 150),
                                             styleMask: nsWindow.styleMask).size

            harness.eval("w.setFrame({w: 100, h: 100}); void 0")
            let frame = try #require(harness.evalValue("w.getFrame()")?.toObjectOf(HSRect.self) as? HSRect)
            #expect(frame.x == 100 && frame.y == 100)
            // Only the fixed-size rectangle holds the window open; the filling one can shrink to nothing
            #expect(abs(frame.w - minimum.width) < 0.5)
            #expect(abs(frame.h - minimum.height) < 0.5)
        }

        @Test("Content without a fixed size lets the window shrink, and growing and shrinking back restores it")
        func testRelativeContentLetsWindowShrink() throws {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 100, y: 100, w: 300, h: 200})
                    .titled(false)
                    .rectangle().fill("#ff0000").frame({w: "50%", h: "100%"})
                    .show()
                void 0
            """)
            defer { harness.eval("w.destroy()") }
            #expect(!harness.hasException)

            harness.eval("w.setFrame({w: 100, h: 80}); void 0")
            #expect(harness.evalDouble("w.getFrame().w") == 100)
            #expect(harness.evalDouble("w.getFrame().h") == 80)

            harness.eval("w.setFrame({w: 600, h: 400}); w.setFrame({w: 300, h: 200}); void 0")
            #expect(harness.evalDouble("w.getFrame().w") == 300)
            #expect(harness.evalDouble("w.getFrame().h") == 200)
        }

        @Test("Text keeps the size it needs: the window grows to fit it, and won't shrink below it")
        func testTextKeepsItsSize() throws {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 100, y: 100, w: 20, h: 10})
                    .titled(false)
                    .text("This line of text is far wider than twenty points")
                    .show()
                void 0
            """)
            defer { harness.eval("w.destroy()") }
            #expect(!harness.hasException)

            let shown = try #require(harness.evalDouble("w.getFrame().w"))
            #expect(shown > 100)
            harness.eval("w.setFrame({w: 20}); void 0")
            #expect(harness.evalDouble("w.getFrame().w") == shown)
        }

        @Test("getFrame() before show() is the frame the window will be shown with")
        func testGetFrameBeforeShow() {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 10, y: 20, w: 300, h: 200}).text("Hi")
                w.setFrame({h: 250})
                var f = w.getFrame()
            """)
            defer { harness.eval("w.destroy()") }
            #expect(!harness.hasException)
            #expect(harness.evalBool("f instanceof HSRect") == true)
            #expect(harness.evalString("[f.x, f.y, f.w, f.h].join(',')") == "10,20,300,250")
        }

        @Test("frame() ignores x and y, rather than taking them as a position")
        func testFrameIgnoresPosition() {
            let harness = makeHarness()
            harness.eval("""
                var w = hs.ui.window({x: 100, y: 100, w: 200, h: 200}).rectangle().frame({x: 10, y: 20, w: 50, h: 60})
            """)
            defer { harness.eval("w.destroy()") }
            #expect(!harness.hasException)
            let window = harness.evalValue("w")?.toObjectOf(HSUIWindow.self) as? HSUIWindow
            let frame = (window?.rootElementForTesting as? any FrameModifiable)?.elementFrame
            #expect(frame?.width == .absolute(50))
            #expect(frame?.height == .absolute(60))
        }
    }

    // MARK: - Suite 3: HSVideo loop() queue management
    //
    // Regression coverage for a bug where loop(false) unconditionally reset the
    // AVQueuePlayer's queue down to just the first item — correct cleanup for the
    // single-URL case where AVPlayerLooper had actually been enabled, but destructive
    // for a multi-URL playlist (where looping is not supported at all), silently
    // discarding every item but the first.

    @Suite("HSVideo loop() tests")
    struct HSVideoLoopTests {

        @Test("loop(false) on a multi-URL playlist preserves all queued items")
        func testLoopFalsePreservesMultiItemQueue() {
            let harness = JSTestHarness()
            harness.eval("""
                var v = HSVideo.fromURLs([
                    "https://example.com/one.mp4",
                    "https://example.com/two.mp4",
                    "https://example.com/three.mp4"
                ])
                v.loop(false)
            """)
            #expect(!harness.hasException)
            guard let video = harness.evalValue("v")?.toObjectOf(HSVideo.self) as? HSVideo else {
                Issue.record("Could not extract HSVideo from JS value")
                return
            }
            #expect(video.player.items().count == 3)
        }

        @Test("loop(false) on a single-URL playlist that never enabled looping is a no-op")
        func testLoopFalseNeverEnabledIsNoOp() {
            let harness = JSTestHarness()
            harness.eval("""
                var v = HSVideo.fromURLs(["https://example.com/one.mp4"])
                v.loop(false)
            """)
            #expect(!harness.hasException)
            guard let video = harness.evalValue("v")?.toObjectOf(HSVideo.self) as? HSVideo else {
                Issue.record("Could not extract HSVideo from JS value")
                return
            }
            #expect(video.player.items().count == 1)
        }

        @Test("loop(true) then loop(false) on a single-URL playlist ends with exactly one item")
        func testLoopToggleOnSingleItemPlaylistEndsWithOneItem() {
            let harness = JSTestHarness()
            harness.eval("""
                var v = HSVideo.fromURLs(["https://example.com/one.mp4"])
                v.loop(true)
                v.loop(false)
            """)
            #expect(!harness.hasException)
            guard let video = harness.evalValue("v")?.toObjectOf(HSVideo.self) as? HSVideo else {
                Issue.record("Could not extract HSVideo from JS value")
                return
            }
            #expect(video.player.items().count == 1)
        }

        @Test("loop(true) is a no-op with a warning for a multi-URL playlist")
        func testLoopTrueOnMultiItemPlaylistIsRejected() {
            let harness = JSTestHarness()
            harness.eval("""
                var v = HSVideo.fromURLs([
                    "https://example.com/one.mp4",
                    "https://example.com/two.mp4"
                ])
                v.loop(true)
            """)
            #expect(!harness.hasException)
            guard let video = harness.evalValue("v")?.toObjectOf(HSVideo.self) as? HSVideo else {
                Issue.record("Could not extract HSVideo from JS value")
                return
            }
            #expect(video.player.items().count == 2)
        }
    }

    // MARK: - Garbage collection (issue #267)

    @Test("A shown window the caller didn't keep stays alive with its callbacks, and is collected once hidden")
    func testShownWindowLifetime() {
        let harness = JSTestHarness()
        harness.loadModule(HSUIModule.self, as: "ui")

        weak var window: HSUIWindow?
        autoreleasepool {
            harness.eval("""
                var hidden = false
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100}).text("Test").onHide(() => { hidden = true })
                w.show()
                void 0
            """)
            window = harness.evalValue("w")?.toObjectOf(HSUIWindow.self) as? HSUIWindow
            harness.eval("w = null; void 0")
        }
        harness.collectGarbage()
        #expect(window != nil, "A shown window must not be collected")

        autoreleasepool { window?.hide() }
        #expect(harness.evalBool("hidden") == true, "An unreferenced shown window must keep its callbacks")
        // Let AppKit release the ordered-out window's views before collecting
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.5))
        harness.collectGarbage()
        #expect(window == nil, "A hidden window nobody references must not be kept alive")
    }

    @Test("A window shown again straight after the user closes it stays active")
    func testWindowReshownAfterCloseStaysActive() async throws {
        let harness = JSTestHarness()
        harness.loadModule(HSUIModule.self, as: "ui")

        harness.eval("""
            var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100}).titled(true).closable(true).text("Test")
            w.show()
            void 0
            """)
        let window = try #require(harness.evalValue("w")?.toObjectOf(HSUIWindow.self) as? HSUIWindow)
        let firstWindow = try #require(NSApp.windows.first { ($0.delegate as AnyObject?) === window })

        // The user closes it, and the config shows it again before the close is handled
        firstWindow.close()
        harness.eval("w.show(); void 0")
        try await Task.sleep(for: .milliseconds(100))

        #expect(HSActiveObjects.wrappers(in: harness.context).count == 1,
                "Handling the earlier close must not un-pin the window shown since")
        harness.eval("w.hide(); void 0")
    }

    @Test("A hidden window whose element callbacks reference it is still collected")
    func testHiddenWindowWithSelfReferencingCallbackIsCollected() {
        let harness = JSTestHarness()
        harness.loadModule(HSUIModule.self, as: "ui")

        // The onClick callback closes over a local binding to the window. Captured strongly by
        // the element, that would be a Swift/JS cycle the GC can't collect.
        weak var window: HSUIWindow?
        autoreleasepool {
            harness.eval("""
                (function() {
                    var win = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                    win.text("Test").onClick(() => { win.hide() })
                    win.show()
                    win.hide()
                    globalThis.wRef = win
                })()
                void 0
            """)
            window = harness.evalValue("wRef")?.toObjectOf(HSUIWindow.self) as? HSUIWindow
            harness.eval("wRef = null; void 0")
        }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.5))
        harness.collectGarbage()
        #expect(window == nil, "A hidden window nobody references must not be kept alive by its own callbacks")
    }

    @Test("Replacing an element's callback releases the old one while the window lives on")
    func testReplacedElementCallbackIsReleased() {
        let harness = JSTestHarness()
        harness.loadModule(HSUIModule.self, as: "ui")

        // The first callback closes over a native object, which is released only when JS
        // collects that callback. It's made in its own scope: the second callback would
        // otherwise share the scope holding the object, and keep it alive itself.
        weak var probe: NSObject?
        autoreleasepool {
            let object = NSObject()
            probe = object
            harness.context.setObject(object, forKeyedSubscript: "__probe" as NSString)
            harness.eval("""
                var clicks = 0
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                function makeFirst() { var captured = __probe; return () => { captured } }
                w.text("Test").onClick(makeFirst()).onClick(() => { clicks++ })
                __probe = undefined
                void 0
                """)
        }
        harness.collectGarbage()
        #expect(probe == nil, "A replaced callback must not be kept alive by the window")
        harness.expectTrue("w !== null")
    }

    @Test("A web view's callbacks live as long as the window it's in, not its own wrapper")
    func testWebViewCallbacksOwnedByWindow() throws {
        let harness = JSTestHarness()
        harness.loadModule(HSUIModule.self, as: "ui")

        // The window stays referenced from JS; the web view element doesn't, which is how a
        // builder chain is usually written. The Swift reference below keeps the element
        // itself alive without pinning its JS wrapper.
        var webView: UIWebView?
        autoreleasepool {
            harness.eval("""
                var wv = hs.ui.webview().onNavigationDecision(() => true)
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100}).webview(wv)
                void 0
            """)
            webView = harness.evalValue("wv")?.toObjectOf(UIWebView.self) as? UIWebView
            harness.eval("wv = null; void 0")
        }
        let element = try #require(webView)
        harness.collectGarbage()

        #expect(element.navigationDecisionCallback?.value != nil,
                "A web view's callbacks must survive while its window is referenced")
        harness.eval("w.destroy()")
        #expect(!harness.hasException)
    }

    @Test("A showing dialog the caller didn't keep stays alive with its callback, and is collected once closed")
    func testShowingDialogLifetime() async {
        let harness = JSTestHarness()
        harness.loadModule(HSUIModule.self, as: "ui")

        weak var dialog: HSUIDialog?
        autoreleasepool {
            harness.eval("var pressed = -1; var d = hs.ui.dialog('GC test').onButton((i) => { pressed = i }); d.show(); void 0")
            dialog = harness.evalValue("d")?.toObjectOf(HSUIDialog.self) as? HSUIDialog
            harness.eval("d = null; void 0")
        }
        harness.collectGarbage()
        #expect(dialog != nil, "A showing dialog must not be collected")

        dialog?.handleButtonPress(buttonIndex: 0)
        let pressed = await harness.waitForAsync(timeout: 2.0) { harness.evalInt("pressed") == 0 }
        #expect(pressed, "An unreferenced showing dialog must keep its callback")

        autoreleasepool { dialog?.close() }
        // Let AppKit release the closed window's views before collecting
        try? await Task.sleep(for: .milliseconds(500))
        harness.collectGarbage()
        #expect(dialog == nil, "A closed dialog must not be kept alive")
    }

    // MARK: - Memory Leak Tests
    //
    // Shown HSUIWindow, HSUIAlert, and HSUIDialog objects are active in HSUIModule's
    // trackers, so they stay alive until shutdown() explicitly tears them down (destroy()
    // for windows, close() for alerts/dialogs) and calls removeAllObjects().

    @Test("Shown HSUIWindow is released after shutdown")
    func testWindowDoesNotLeakAfterReload() {
        let tracker = WeakLeakTracker()
        // autoreleasepool {} (not do {}) ensures JSValues returned by harness.eval()
        // are drained here rather than in the outer test-runner pool. JSValue holds a
        // strong reference to its JSContext, so unreleased JSValues from eval() calls
        // would keep the JSContext alive after the harness goes out of scope, preventing
        // the JSC bridge from releasing HSUIWindow.
        autoreleasepool {
            let harness = JSTestHarness()
            harness.loadModule(HSUIModule.self, as: "ui")
            // show() makes the window active in HSUIModule's tracker, which keeps it alive
            // even after the JS reference is dropped. shutdown() calls destroy() on each
            // window and then removeAllObjects(), releasing it.
            // Content is required — show() guards on rootElement being set.
            harness.eval("""
                var w = hs.ui.window({x: 0, y: 0, w: 100, h: 100})
                w.text("HS2 Leak Test").show()
            """)
            if let obj = harness.evalValue("w")?.toObjectOf(HSUIWindow.self) as? HSUIWindow {
                tracker.track(obj)
            }
            harness.eval("w = null")
            harness.shutdownForLeakTest()
        }
        tracker.assertNoLeaks(timeout: 1.0)
    }

    @Test("Shown HSUIAlert is released after shutdown")
    func testAlertDoesNotLeakAfterReload() {
        let tracker = WeakLeakTracker()
        // See testWindowDoesNotLeakAfterReload for why autoreleasepool {} is used here.
        autoreleasepool {
            let harness = JSTestHarness()
            harness.loadModule(HSUIModule.self, as: "ui")
            // A 60-second duration prevents auto-dismiss from racing with the shutdown.
            // show() makes the alert active in HSUIModule's tracker; shutdown() calls close()
            // and removeAllObjects().
            harness.eval("""
                var a = hs.ui.alert('HS2 Leak Test')
                a.duration(60).show()
            """)
            if let obj = harness.evalValue("a")?.toObjectOf(HSUIAlert.self) as? HSUIAlert {
                tracker.track(obj)
            }
            harness.eval("a = null")
            harness.shutdownForLeakTest()
        }
        tracker.assertNoLeaks(timeout: 1.0)
    }

    @Test("Shown HSUIDialog is released after shutdown")
    func testDialogDoesNotLeakAfterReload() {
        let tracker = WeakLeakTracker()
        // See testWindowDoesNotLeakAfterReload for why autoreleasepool {} is used here.
        autoreleasepool {
            let harness = JSTestHarness()
            harness.loadModule(HSUIModule.self, as: "ui")
            // show() creates a non-modal NSWindow and makes the dialog active in HSUIModule's
            // tracker; shutdown() calls close() and removeAllObjects().
            harness.eval("""
                var d = hs.ui.dialog('HS2 Leak Test')
                d.show()
            """)
            if let obj = harness.evalValue("d")?.toObjectOf(HSUIDialog.self) as? HSUIDialog {
                tracker.track(obj)
            }
            harness.eval("d = null")
            harness.shutdownForLeakTest()
        }
        tracker.assertNoLeaks(timeout: 1.0)
    }
}
