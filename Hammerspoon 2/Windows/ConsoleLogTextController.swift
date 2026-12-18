//
//  ConsoleLogTextController.swift
//  Hammerspoon 2
//
//  Created by Claude on 01/12/2026.
//

import AppKit

/// Owns the Console's log `NSTextView` and keeps its text in step with the displayed entries.
///
/// - New entries are appended and entries that are no longer displayed are deleted, rather than
///   the whole text being replaced, so the selection survives new log messages.
/// - If the log is scrolled to the bottom, it stays there as new entries arrive and as the view is
///   resized; otherwise the line at the top stays put, even as old entries are removed above it
///   or the text re-wraps for a new width.
/// - Nothing is laid out while the window is closed or hidden, and closing the window empties the
///   text, as SwiftUI keeps the Console's window (and so this view) alive after it's closed.
@_documentation(visibility: private)
final class ConsoleLogTextController: NSObject {
    var scrollView: NSScrollView { logScrollView }
    /// The text view showing the log, for tests
    var logTextView: NSTextView { textView }
    private let logScrollView = ConsoleLogScrollView()
    private let textView = ConsoleLogNSTextView(usingTextLayoutManager: false)

    /// A line of the text view's text, i.e. one entry and its trailing newline, plus its thumbnail
    /// (and another newline) if it has one
    private struct RenderedLine {
        let sequence: UInt64
        /// In UTF-16 code units, as NSString ranges count
        let length: Int
    }

    /// What the text view currently shows, oldest first
    private var rendered: [RenderedLine] = []
    /// The format `rendered` was drawn with, or nil if the text needs rebuilding from scratch
    private var renderedFormat: ConsoleLogFormat?

    /// What the text view should show, applied once its window is visible
    private var entries: [HammerspoonLogEntry] = []
    private var format: ConsoleLogFormat?

    private weak var observedWindow: NSWindow?

    override init() {
        super.init()

        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        textView.isEditable = false
        textView.isSelectable = true
        textView.allowsUndo = false
        textView.drawsBackground = false
        textView.font = ConsoleLogFormat.font
        textView.textContainerInset = NSSize(width: 16, height: 16)
        unsafe textView.textContainer?.lineFragmentPadding = 0
        unsafe textView.textContainer?.widthTracksTextView = true
        unsafe textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.setAccessibilityLabel("Console log")
        textView.windowDidChange = { [weak self] window in
            self?.observe(window)
        }
        let preservingScrollPosition: (() -> Void) -> Void = { [weak self] change in
            guard let self else { return change() }
            self.preservingScrollPosition(change)
        }
        logScrollView.preservingScrollPosition = preservingScrollPosition
        textView.preservingScrollPosition = preservingScrollPosition

        scrollView.documentView = textView
    }

    /// Sets what the text view should show; it's shown now, or when the window is next visible
    /// - Parameters:
    ///   - entries: The entries to show, oldest first
    ///   - format: How to format them
    func update(entries: [HammerspoonLogEntry], format: ConsoleLogFormat) {
        self.entries = entries
        self.format = format
        refreshIfVisible()
    }

    // MARK: - Window

    private func observe(_ window: NSWindow?) {
        guard window !== observedWindow else { return }
        let center = NotificationCenter.default
        if let observedWindow {
            center.removeObserver(self, name: NSWindow.willCloseNotification, object: observedWindow)
            center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: observedWindow)
        }
        observedWindow = window
        if let window {
            center.addObserver(self, selector: #selector(windowWillClose(_:)),
                               name: NSWindow.willCloseNotification, object: window)
            center.addObserver(self, selector: #selector(windowDidChangeOcclusionState(_:)),
                               name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        refreshIfVisible()
    }

    @objc private func windowWillClose(_ notification: Notification) {
        // SwiftUI keeps a closed Window scene's window, so free the text and its layout now
        // rather than holding them until the Console is next opened.
        unsafe textView.textStorage?.setAttributedString(NSAttributedString())
        rendered = []
        renderedFormat = nil
    }

    @objc private func windowDidChangeOcclusionState(_ notification: Notification) {
        refreshIfVisible()
    }

    private func refreshIfVisible() {
        guard let window = unsafe textView.window, window.isVisible, window.occlusionState.contains(.visible) else {
            return
        }
        render()
    }

    // MARK: - Rendering

    /// Brings the text up to date now, whether or not the window is visible (`update` only does
    /// this when it is); internal so tests can drive rendering without a window
    func render() {
        guard let format, let storage = unsafe textView.textStorage else { return }
        if renderedFormat != format || !renderIncrementally(storage: storage, format: format) {
            renderFromScratch(storage: storage, format: format)
        }
    }

    private func renderFromScratch(storage: NSTextStorage, format: ConsoleLogFormat) {
        let (text, lines) = attributedLines(for: entries[...], format: format)
        storage.setAttributedString(text)
        rendered = lines
        renderedFormat = format
        scrollToBottom()
    }

    /// Brings the text up to date by deleting the lines of entries that are no longer displayed,
    /// and appending new entries.
    /// - Returns: false, without changing anything, if `entries` isn't the rendered entries less
    ///   some removals plus some newer ones (e.g. the search was widened), so the text needs
    ///   rebuilding from scratch
    private func renderIncrementally(storage: NSTextStorage, format: ConsoleLogFormat) -> Bool {
        let lastRenderedSequence = rendered.last?.sequence ?? 0
        let firstNewIndex = entries.firstIndex { $0.sequence > lastRenderedSequence } ?? entries.endIndex
        let renderedSequences = Set(rendered.map(\.sequence))
        guard entries[..<firstNewIndex].allSatisfy({ renderedSequences.contains($0.sequence) }) else {
            return false
        }

        let keptSequences = Set(entries[..<firstNewIndex].map(\.sequence))
        var deletions: [NSRange] = []
        var location = 0
        for line in rendered {
            if !keptSequences.contains(line.sequence) {
                if let last = deletions.last, NSMaxRange(last) == location {
                    deletions[deletions.count - 1].length += line.length
                } else {
                    deletions.append(NSRange(location: location, length: line.length))
                }
            }
            location += line.length
        }
        let newEntries = entries[firstNewIndex...]
        guard !deletions.isEmpty || !newEntries.isEmpty else { return true }

        let selection = textView.selectedRanges.map(\.rangeValue)
        let (appended, appendedLines) = attributedLines(for: newEntries, format: format)

        preservingScrollPosition(adjustedFor: deletions) {
            storage.beginEditing()
            for range in deletions.reversed() {
                storage.deleteCharacters(in: range)
            }
            storage.append(appended)
            storage.endEditing()
            rendered = rendered.filter { keptSequences.contains($0.sequence) } + appendedLines

            let adjustedSelection = selection.map { range in
                let start = Self.location(range.location, adjustedFor: deletions)
                let end = Self.location(NSMaxRange(range), adjustedFor: deletions)
                return NSValue(range: NSRange(location: start, length: end - start))
            }
            textView.selectedRanges = adjustedSelection
        }
        return true
    }

    private func attributedLines(
        for entries: ArraySlice<HammerspoonLogEntry>,
        format: ConsoleLogFormat
    ) -> (NSAttributedString, [RenderedLine]) {
        let text = NSMutableAttributedString()
        var lines: [RenderedLine] = []
        lines.reserveCapacity(entries.count)
        for entry in entries {
            let line = NSMutableAttributedString(string: format.line(for: entry) + "\n", attributes: [
                .font: ConsoleLogFormat.font,
                .foregroundColor: ConsoleLogFormat.color(for: entry.logType),
            ])
            if let thumbnail = entry.imagePNG.flatMap(Self.thumbnail(fromPNG:)) {
                line.append(NSAttributedString(attachment: thumbnail))
                line.append(NSAttributedString(string: "\n", attributes: [.font: ConsoleLogFormat.font]))
            }
            text.append(line)
            lines.append(RenderedLine(sequence: entry.sequence, length: line.length))
        }
        return (text, lines)
    }

    /// The most points across or down the log shows a thumbnail
    static let maxThumbnailPoints: CGFloat = 64

    /// Makes an attachment showing a thumbnail, at most `maxThumbnailPoints` across or down
    /// - Parameter data: The thumbnail as PNG
    /// - Returns: The attachment, or nil if `data` isn't an image
    private static func thumbnail(fromPNG data: Data) -> NSTextAttachment? {
        guard let image = NSImage(data: data),
              let pixels = image.representations.first.map({ NSSize(width: $0.pixelsWide, height: $0.pixelsHigh) }),
              pixels.width > 0, pixels.height > 0 else { return nil }
        // Thumbnails have 2 pixels per point, so they're sharp on Retina displays.
        let scale = min(1 / HSImage.thumbnailPixelsPerPoint, maxThumbnailPoints / max(pixels.width, pixels.height))
        image.size = NSSize(width: pixels.width * scale, height: pixels.height * scale)
        let attachment = NSTextAttachment()
        attachment.image = image
        return attachment
    }

    /// Where a location in the text ends up once `deletions` are deleted
    /// - Parameters:
    ///   - location: A location in the text before the deletions
    ///   - deletions: Non-overlapping ranges of the text before the deletions, in ascending order
    /// - Returns: The location afterwards; a location inside a deleted range moves to where it was
    private static func location(_ location: Int, adjustedFor deletions: [NSRange]) -> Int {
        var removedBefore = 0
        for range in deletions {
            if NSMaxRange(range) <= location {
                removedBefore += range.length
            } else if range.location < location {
                removedBefore += location - range.location
            }
        }
        return location - removedBefore
    }

    // MARK: - Scrolling

    /// Makes a change to the text or its layout, then scrolls so the log is still at the bottom if
    /// it was beforehand, or otherwise so the line that was at the top still is
    /// - Parameters:
    ///   - deletions: The ranges of the text the change deletes, in ascending order
    ///   - change: The change
    private func preservingScrollPosition(adjustedFor deletions: [NSRange] = [], _ change: () -> Void) {
        let followsBottom = isScrolledToBottom
        let anchor = followsBottom ? nil : topVisibleAnchor()
        change()
        if followsBottom {
            scrollToBottom()
        } else if let anchor {
            restore(anchor, adjustedFor: deletions)
        }
    }

    private var isScrolledToBottom: Bool {
        scrollView.contentView.bounds.maxY >= textView.frame.height - 1
    }

    private func scrollToBottom() {
        layOutAndResize()
        let clipHeight = scrollView.contentView.bounds.height
        textView.scroll(NSPoint(x: 0, y: max(0, textView.frame.height - clipHeight)))
    }

    /// Lays out all the text and resizes the text view to fit it now, rather than when AppKit
    /// next gets round to it, so the text view's frame can be used for scrolling straight away
    private func layOutAndResize() {
        if let layoutManager = unsafe textView.layoutManager, let textContainer = unsafe textView.textContainer {
            layoutManager.ensureLayout(for: textContainer)
        }
        textView.sizeToFit()
    }

    /// The first character of the line at the top of the visible text, and how far the top of
    /// the visible text is below the top of that line
    private func topVisibleAnchor() -> (location: Int, offset: CGFloat)? {
        guard let layoutManager = unsafe textView.layoutManager, let textContainer = unsafe textView.textContainer,
              layoutManager.numberOfGlyphs > 0 else {
            return nil
        }
        let top = textView.visibleRect.minY
        let origin = textView.textContainerOrigin
        let glyph = layoutManager.glyphIndex(for: NSPoint(x: 0, y: top - origin.y), in: textContainer)
        var lineGlyphs = NSRange()
        let lineRect = unsafe layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &lineGlyphs)
        let location = layoutManager.characterIndexForGlyph(at: lineGlyphs.location)
        return (location, top - (lineRect.minY + origin.y))
    }

    private func restore(_ anchor: (location: Int, offset: CGFloat), adjustedFor deletions: [NSRange]) {
        guard let layoutManager = unsafe textView.layoutManager,
              let length = unsafe textView.textStorage?.length, length > 0 else {
            return
        }
        layOutAndResize()
        let location = min(Self.location(anchor.location, adjustedFor: deletions), length - 1)
        let glyph = layoutManager.glyphIndexForCharacter(at: location)
        let lineRect = unsafe layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        textView.scroll(NSPoint(x: 0, y: lineRect.minY + textView.textContainerOrigin.y + anchor.offset))
    }
}

/// Tells its controller when it moves to a window, so the controller can watch that window, and
/// re-wraps its text during live resizes
private final class ConsoleLogNSTextView: NSTextView {
    var windowDidChange: ((NSWindow?) -> Void)?
    /// Makes a change (by calling its argument), keeping the scroll position
    var preservingScrollPosition: ((() -> Void) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        unsafe windowDidChange?(window)
    }

    override func viewDidEndLiveResize() {
        // NSTextView scrolls itself when a live resize ends (by ~1 line), which would take the log
        // off the bottom, so it'd stop following new entries.
        guard let preservingScrollPosition else {
            return super.viewDidEndLiveResize()
        }
        preservingScrollPosition {
            super.viewDidEndLiveResize()
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        // widthTracksTextView doesn't resize the text container during a live resize, only once
        // it ends, so the text would keep its old wrapping (clipped) until the mouse is released.
        // The log is small enough to re-wrap on every step, so track the width ourselves.
        if inLiveResize, let textContainer = unsafe textContainer, textContainer.widthTracksTextView {
            let width = max(0, newSize.width - 2 * textContainerInset.width)
            if textContainer.size.width != width {
                textContainer.size = NSSize(width: width, height: textContainer.size.height)
            }
        }
    }
}

/// Keeps the log's scroll position across resizes, which re-wrap the text for the new width and so
/// change its height, whereas the clip view on its own keeps the same offset from the top
private final class ConsoleLogScrollView: NSScrollView {
    /// Resizes the view (by calling its argument), keeping the scroll position
    var preservingScrollPosition: ((() -> Void) -> Void)?

    override func setFrameSize(_ newSize: NSSize) {
        guard let preservingScrollPosition else {
            return super.setFrameSize(newSize)
        }
        preservingScrollPosition {
            super.setFrameSize(newSize)
        }
    }
}
