//
//  ConsoleLogTextControllerTests.swift
//  Hammerspoon 2Tests
//

import AppKit
import Testing
@testable import Hammerspoon_2

/// The Console log's text view is edited incrementally (deleting the lines of entries that are no
/// longer displayed and appending new ones), with the selection moved to match, all by UTF-16
/// offsets. These check the text and the selected text after each kind of change.
@Suite("Console log text view")
@MainActor
struct ConsoleLogTextControllerTests {
    private let format = ConsoleLogFormat(
        locale: Locale(identifier: "en_US_POSIX"),
        timeZone: TimeZone(identifier: "UTC")!, // swiftlint:disable:this force_unwrapping
        calendar: Calendar(identifier: .gregorian)
    )
    private let controller = ConsoleLogTextController()

    private func entry(_ sequence: UInt64, _ msg: String) -> HammerspoonLogEntry {
        HammerspoonLogEntry(sequence: sequence, logType: .Info, msg: msg)
    }

    private func show(_ entries: [HammerspoonLogEntry]) {
        controller.update(entries: entries, format: format)
        controller.render()
    }

    private func expectedText(_ entries: [HammerspoonLogEntry]) -> String {
        entries.map { format.line(for: $0) + "\n" }.joined()
    }

    private var text: String { controller.logTextView.string }

    private var selectedText: String {
        (text as NSString).substring(with: controller.logTextView.selectedRange())
    }

    /// Selects from `start` in `first`'s line to the end of `end` in `last`'s line
    private func select(from start: String, in first: HammerspoonLogEntry, to end: String, in last: HammerspoonLogEntry) throws {
        let string = text as NSString
        let firstLine = string.range(of: format.line(for: first))
        let lastLine = string.range(of: format.line(for: last))
        try #require(firstLine.location != NSNotFound && lastLine.location != NSNotFound)
        let startRange = string.range(of: start, range: firstLine)
        let endRange = string.range(of: end, range: lastLine)
        try #require(startRange.location != NSNotFound && endRange.location != NSNotFound)
        controller.logTextView.setSelectedRange(NSRange(location: startRange.location,
                                                        length: NSMaxRange(endRange) - startRange.location))
    }

    @Test("New entries are appended, keeping the selection")
    func appendKeepsSelection() throws {
        let a = entry(1, "alpha"), b = entry(2, "bravo"), c = entry(3, "charlie")
        show([a, b])
        try select(from: "pha", in: a, to: "bra", in: b)
        let before = selectedText

        show([a, b, c])

        #expect(text == expectedText([a, b, c]))
        #expect(selectedText == before)
    }

    @Test("Removing an entry from the middle keeps a selection after it")
    func middleRemovalKeepsLaterSelection() throws {
        let a = entry(1, "alpha"), b = entry(2, "bravo"), c = entry(3, "charlie"), d = entry(4, "delta")
        show([a, b, c, d])
        try select(from: "arl", in: c, to: "elt", in: d)
        let before = selectedText

        show([a, c, d])

        #expect(text == expectedText([a, c, d]))
        #expect(selectedText == before)
    }

    @Test("A selection spanning a removed entry loses only that entry's text")
    func selectionSpanningRemovedEntry() throws {
        let a = entry(1, "alpha"), b = entry(2, "bravo"), c = entry(3, "charlie")
        show([a, b, c])
        try select(from: "pha", in: a, to: "char", in: c)

        show([a, c])

        #expect(text == expectedText([a, c]))
        #expect(selectedText == "pha\n" + format.line(for: c).components(separatedBy: "char")[0] + "char")
    }

    @Test("Removing old entries and appending new ones in one update")
    func removeAndAppendTogether() throws {
        let a = entry(1, "alpha"), b = entry(2, "bravo"), c = entry(3, "charlie"), d = entry(4, "delta")
        show([a, b, c])
        try select(from: "rav", in: b, to: "harl", in: c)
        let before = selectedText

        show([b, c, d])

        #expect(text == expectedText([b, c, d]))
        #expect(selectedText == before)
    }

    @Test("Offsets account for emoji and multi-line messages")
    func emojiAndMultilineMessages() throws {
        let a = entry(1, "😀 grin 👩‍👩‍👧‍👦 family")
        let b = entry(2, "first\nsecond\nthird")
        let c = entry(3, "ünïcödé 🇬🇧 flag")
        let d = entry(4, "delta")
        let e = entry(5, "echo 🎉")
        show([a, b, c, d])
        try select(from: "🇬🇧", in: c, to: "lt", in: d)
        let before = selectedText

        show([c, d, e])

        #expect(text == expectedText([c, d, e]))
        #expect(selectedText == before)
    }

    @Test("Showing an entry that wasn't displayed before rebuilds the text")
    func wideningRebuilds() {
        let a = entry(1, "alpha"), b = entry(2, "bravo"), c = entry(3, "charlie")
        show([a, c])

        show([a, b, c])

        #expect(text == expectedText([a, b, c]))
    }

    @Test("Clearing every entry empties the text")
    func clearing() {
        let a = entry(1, "alpha"), b = entry(2, "bravo")
        show([a, b])

        show([])

        #expect(text.isEmpty)
    }
}
