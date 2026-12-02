//
//  ConsoleLogTextView.swift
//  Hammerspoon 2
//
//  Created by Claude on 01/12/2026.
//

import SwiftUI

/// Shows log entries in a read-only, selectable `NSTextView`.
///
/// SwiftUI's `Text` can't do this job: with `.textSelection(.enabled)` the whole log has to be one
/// `Text` for a selection to span lines, and SwiftUI then draws all of it into a single bitmap the
/// size of the whole log, which cost the Console tens of megabytes and redrew the whole log for every
/// new entry (#546). An `NSTextView` only draws what's visible, and `ConsoleLogTextController`
/// edits its text incrementally rather than replacing it.
@_documentation(visibility: private)
struct ConsoleLogTextView: NSViewRepresentable {
    let entries: [HammerspoonLogEntry]
    let format: ConsoleLogFormat

    func makeCoordinator() -> ConsoleLogTextController {
        ConsoleLogTextController()
    }

    func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.update(entries: entries, format: format)
    }
}
