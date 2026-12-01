//
//  ConsoleLogView.swift
//  Hammerspoon 2
//
//  Created by Claude on 01/12/2026.
//

import SwiftUI

/// The Console's log display: the entries that pass the level and search filters, newest last.
///
/// This is its own view so that only it depends on the log: the rest of the Console (e.g. the
/// eval field, whose every keystroke re-evaluates `ConsoleView.body`) doesn't re-filter the log,
/// and new log entries don't re-evaluate the rest of the Console.
@_documentation(visibility: private)
struct ConsoleLogView: View {
    /// Bounds how many entries are displayed regardless of how much history the per-level
    /// buffers retain.
    static let maxDisplayedEntries = 500

    let minimumLevel: HammerspoonLogType
    let searchString: String

    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.calendar) private var calendar

    /// The entries the log display shows for the given filters
    /// - Parameters:
    ///   - minimumLevel: The lowest level to include
    ///   - searchString: Text the entries must contain, or an empty string for all of them
    /// - Returns: At most `maxDisplayedEntries` entries, oldest first
    static func displayedEntries(minimumLevel: HammerspoonLogType, searchString: String) -> [HammerspoonLogEntry] {
        Array(HammerspoonLog.shared.entries(minimumLevel: minimumLevel, searchString: searchString)
            .suffix(maxDisplayedEntries))
    }

    var body: some View {
        ConsoleLogTextView(
            entries: Self.displayedEntries(minimumLevel: minimumLevel, searchString: searchString),
            format: ConsoleLogFormat(locale: locale, timeZone: timeZone, calendar: calendar)
        )
    }
}
