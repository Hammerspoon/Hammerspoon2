//
//  ConsoleLogFormat.swift
//  Hammerspoon 2
//
//  Created by Claude on 01/12/2026.
//

import AppKit

/// How the Console turns log entries into text: the line format shared by the log display,
/// Save Logs and Copy Logs, and the styling the log display applies to each line.
@_documentation(visibility: private)
struct ConsoleLogFormat: Equatable {
    var locale: Locale
    var timeZone: TimeZone
    var calendar: Calendar

    /// The font every line of the log display uses
    static let font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

    /// Formats an entry as a single line of text, without a trailing newline
    /// - Parameter entry: The entry to format
    /// - Returns: The entry's timestamp, level and message
    func line(for entry: HammerspoonLogEntry) -> String {
        let date = entry.date.formatted(
            .verbatim(
                "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
                locale: locale, timeZone: timeZone, calendar: calendar
            )
        )
        return "\(date) - \(entry.logType.asString): \(entry.msg)"
    }

    /// The colour an entry's line is drawn in
    /// - Parameter logType: The entry's level
    /// - Returns: A dynamic system colour, so it follows the appearance
    static func color(for logType: HammerspoonLogType) -> NSColor {
        switch logType {
        case .Error: return .systemRed
        case .Warning: return .systemOrange
        case .Autocomplete: return .systemTeal
        default: return .labelColor
        }
    }
}
