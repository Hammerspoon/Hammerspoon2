//
//  HSAXTextTests.swift
//  Hammerspoon 2Tests
//

import Testing
import JavaScriptCore
import AppKit
import AXSwift
@testable import Hammerspoon_2

/// Tests for hs.ax's text support: range-valued attributes (#520) and parameterized attributes.
///
/// The target is a text view in one of the test process's own windows. Accessibility requests to
/// Hammerspoon's own process are answered in-process, so these need no Accessibility permission.
@Suite("hs.ax text ranges and parameterized attributes", .serialized)
@MainActor
struct HSAXTextTests {
    /// A window holding a text view with `text`, and a harness whose `el` is the text view's AX element
    @MainActor
    private final class Fixture {
        let window: NSWindow
        let textView: NSTextView
        let harness: JSTestHarness

        init(text: String) throws {
            let window = NSWindow(contentRect: NSRect(x: 160, y: 160, width: 320, height: 200),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.title = "hs.ax text test"
            let scrollView = NSTextView.scrollableTextView()
            scrollView.frame = window.contentLayoutRect
            // swiftlint:disable:next force_cast
            let textView = scrollView.documentView as! NSTextView
            textView.string = text
            window.contentView = scrollView
            window.orderFrontRegardless()
            window.displayIfNeeded()
            if let container = textView.textContainer {
                textView.layoutManager?.ensureLayout(for: container)
            }
            self.window = window
            self.textView = textView

            let app = UIElement(AXUIElementCreateApplication(getpid()))
            let windows: [UIElement] = try #require(try app.arrayAttribute(.windows))
            let windowElement = try #require(windows.first {
                Int(WindowEnumerator.windowID(of: $0)) == window.windowNumber
            })
            let textArea = try #require(Self.find(role: "AXTextArea", under: windowElement))

            harness = JSTestHarness()
            harness.loadModule(HSAXModule.self, as: "ax")
            harness.context.setObject(HSAXElement(element: textArea), forKeyedSubscript: "el" as NSString)
        }

        isolated deinit {
            window.orderOut(nil)
        }

        private static func find(role: String, under element: UIElement) -> UIElement? {
            if (try? element.role()?.rawValue) == role {
                return element
            }
            let children: [UIElement] = (try? element.arrayAttribute(.children)) ?? []
            for child in children {
                if let found = find(role: role, under: child) {
                    return found
                }
            }
            return nil
        }

        /// Evaluates `call` and returns the `code` of the error it throws, `"no code"` if it has none,
        /// or `"no exception"`
        func thrownErrorCode(_ call: String) -> String? {
            harness.evalString("""
            (function() {
                try { \(call); return 'no exception'; } catch (e) { return e.code === undefined ? 'no code' : e.code; }
            })()
            """)
        }
    }

    // MARK: - Range attributes (#520)

    @Test("AXSelectedTextRange is a plain {location, length} object")
    func testSelectedTextRange() throws {
        let fixture = try Fixture(text: "hello world")
        fixture.textView.setSelectedRange(NSRange(location: 6, length: 3))
        fixture.harness.eval("var range = el.attributeValue('AXSelectedTextRange')")
        fixture.harness.expectEqual("Object.keys(range).sort().join(',')", "length,location")
        fixture.harness.expectEqual("range.location", 6)
        fixture.harness.expectEqual("range.length", 3)
    }

    @Test("AXVisibleCharacterRange is a range object")
    func testVisibleCharacterRange() throws {
        let fixture = try Fixture(text: "hello world")
        fixture.harness.expectEqual("el.attributeValue('AXVisibleCharacterRange').location", 0)
        fixture.harness.expectEqual("el.attributeValue('AXVisibleCharacterRange').length", 11)
    }

    @Test("AXSelectedTextRanges is an array of range objects")
    func testSelectedTextRanges() throws {
        let fixture = try Fixture(text: "hello world")
        fixture.textView.setSelectedRanges([NSValue(range: NSRange(location: 0, length: 2)),
                                            NSValue(range: NSRange(location: 6, length: 5))],
                                           affinity: .downstream, stillSelecting: false)
        fixture.harness.expectEqual("""
            el.attributeValue('AXSelectedTextRanges').map(r => r.location + ':' + r.length).join(',')
            """, "0:2,6:5")
    }

    @Test("setAttributeValue moves the selection when AXSelectedTextRange is given a range")
    func testSetSelectedTextRange() throws {
        let fixture = try Fixture(text: "hello world")
        #expect(fixture.harness.evalBool("el.setAttributeValue('AXSelectedTextRange', {location: 2, length: 4})") == true)
        #expect(!fixture.harness.hasException)
        #expect(fixture.textView.selectedRange() == NSRange(location: 2, length: 4))
    }

    @Test("setAttributeValue sets several selections when AXSelectedTextRanges is given an array of ranges")
    func testSetSelectedTextRanges() throws {
        let fixture = try Fixture(text: "hello world")
        #expect(fixture.harness.evalBool("""
            el.setAttributeValue('AXSelectedTextRanges', [{location: 0, length: 2}, {location: 6, length: 5}])
            """) == true)
        #expect(!fixture.harness.hasException)
        #expect(fixture.textView.selectedRanges.map(\.rangeValue) == [NSRange(location: 0, length: 2),
                                                                     NSRange(location: 6, length: 5)])
    }

    @Test("setAttributeValue throws, naming a range, when AXSelectedTextRange is given something else",
          arguments: ["{location: -1, length: 0}", "{location: 1}", "{location: 1.5, length: 0}",
                      "{location: 0, length: 0, extra: 1}", "{location: true, length: 0}", "'0,5'", "[0, 5]"])
    func testSetSelectedTextRangeRejectsNonRanges(value: String) throws {
        let fixture = try Fixture(text: "hello world")
        let before = fixture.textView.selectedRange()
        fixture.harness.eval("el.setAttributeValue('AXSelectedTextRange', \(value))")
        #expect(fixture.harness.exceptionMessage?.contains("AXSelectedTextRange requires a range") == true)
        #expect(fixture.textView.selectedRange() == before)
    }

    @Test("setAttributeValue throws when AXSelectedTextRanges is given an empty array or a non-range")
    func testSetSelectedTextRangesRejectsNonRanges() throws {
        let fixture = try Fixture(text: "hello world")
        #expect(fixture.thrownErrorCode("el.setAttributeValue('AXSelectedTextRanges', [])") == "no code")
        #expect(fixture.thrownErrorCode("el.setAttributeValue('AXSelectedTextRanges', [{location: 0, length: 1}, 3])") == "no code")
    }

    // MARK: - Parameterized attributes

    @Test("parameterizedAttributeNames lists the text view's parameterized attributes")
    func testParameterizedAttributeNames() throws {
        let fixture = try Fixture(text: "hello world")
        fixture.harness.expectTrue("el.parameterizedAttributeNames().includes('AXStringForRange')")
        fixture.harness.expectTrue("el.parameterizedAttributeNames().includes('AXBoundsForRange')")
    }

    @Test("AXStringForRange gives the text in a range")
    func testStringForRange() throws {
        let fixture = try Fixture(text: "hello world")
        fixture.harness.expectEqual("el.parameterizedAttributeValue('AXStringForRange', {location: 6, length: 5})", "world")
    }

    @Test("AXAttributedStringForRange gives the text in a range as a plain string")
    func testAttributedStringForRange() throws {
        let fixture = try Fixture(text: "hello world")
        fixture.harness.expectEqual("el.parameterizedAttributeValue('AXAttributedStringForRange', {location: 0, length: 5})", "hello")
    }

    @Test("AXBoundsForRange gives an HSRect on screen, and AXRangeForPosition finds the character at a point in it")
    func testBoundsForRangeAndRangeForPosition() throws {
        let fixture = try Fixture(text: "hello world")
        fixture.harness.eval("var bounds = el.parameterizedAttributeValue('AXBoundsForRange', {location: 6, length: 1})")
        #expect(!fixture.harness.hasException)
        fixture.harness.expectEqual("bounds.typeName", "HSRect")
        fixture.harness.expectTrue("bounds.w > 0 && bounds.h > 0")
        fixture.harness.expectEqual("""
            el.parameterizedAttributeValue('AXRangeForPosition', new HSPoint(bounds.x + bounds.w / 2, bounds.y + bounds.h / 2)).location
            """, 6)
    }

    @Test("AXLineForIndex and AXRangeForLine find the line holding a character")
    func testLineForIndexAndRangeForLine() throws {
        let fixture = try Fixture(text: "one\ntwo\nthree")
        fixture.harness.expectEqual("el.parameterizedAttributeValue('AXLineForIndex', 5)", 1)
        fixture.harness.expectEqual("""
            el.parameterizedAttributeValue('AXStringForRange', el.parameterizedAttributeValue('AXRangeForLine', 2))
            """, "three")
    }

    @Test("parameterizedAttributeValue throws, with no code, when a well-known attribute is given the wrong parameter type",
          arguments: [("AXStringForRange", "5", "a range"),
                      ("AXStringForRange", "{x: 0, y: 5}", "a range"),
                      ("AXLineForIndex", "{location: 0, length: 1}", "a non-negative integer"),
                      ("AXLineForIndex", "-1", "a non-negative integer"),
                      ("AXRangeForPosition", "{x: 1, y: 2}", "an HSPoint"),
                      ("AXCellForColumnAndRow", "[1]", "an array of two non-negative integers")])
    func testParameterTypeErrors(attribute: String, parameter: String, expected: String) throws {
        let fixture = try Fixture(text: "hello world")
        let call = "el.parameterizedAttributeValue('\(attribute)', \(parameter))"
        #expect(fixture.thrownErrorCode(call) == "no code")
        fixture.harness.eval(call)
        #expect(fixture.harness.exceptionMessage?.contains("\(attribute) requires \(expected)") == true)
    }

    @Test("parameterizedAttributeValue throws when given null or undefined for an attribute it doesn't know",
          arguments: ["null", "undefined"])
    func testNullParameterThrows(parameter: String) throws {
        let fixture = try Fixture(text: "hello world")
        fixture.harness.eval("el.parameterizedAttributeValue('AXHammerspoonNonexistent', \(parameter))")
        #expect(fixture.harness.exceptionMessage?.contains("can't take \(parameter) as its parameter") == true)
    }

    @Test("parameterizedAttributeValue returns null for a parameterized attribute the element doesn't have")
    func testUnsupportedAttributeIsNull() throws {
        let fixture = try Fixture(text: "hello world")
        fixture.harness.expectTrue("el.parameterizedAttributeValue('AXHammerspoonNonexistent', 1) === null")
        #expect(!fixture.harness.hasException)
    }
}
