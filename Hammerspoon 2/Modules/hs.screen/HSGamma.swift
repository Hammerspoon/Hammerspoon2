//
//  HSGamma.swift
//  Hammerspoon 2
//

import AppKit
import CoreGraphics

/// Applies display gamma (colour transfer tables) for `HSScreen.setGamma()`, and keeps them applied.
///
/// macOS replaces a display's transfer table with its ColorSync one whenever the display
/// configuration changes or the displays wake, so the settings are remembered per display and
/// applied again after those events. The window server restores every display's ColorSync table
/// itself when Hammerspoon quits.
@MainActor
final class HSGamma {
    static let shared = HSGamma()

    /// The colour a display's full-intensity (white) or zero-intensity (black) input maps to, with
    /// each channel from 0 to 1
    struct Point: Equatable {
        var red: CGGammaValue
        var green: CGGammaValue
        var blue: CGGammaValue

        static let white = Point(red: 1, green: 1, blue: 1)
        static let black = Point(red: 0, green: 0, blue: 0)

        /// Reads `red`, `green` and `blue` from `values`, clamped to 0...1, using `defaults` for
        /// any that are missing
        init(_ values: [String: Double], defaults: Point) {
            func channel(_ key: String, _ fallback: CGGammaValue) -> CGGammaValue {
                values[key].map { CGGammaValue(min(max($0, 0), 1)) } ?? fallback
            }
            self.init(red: channel("red", defaults.red),
                      green: channel("green", defaults.green),
                      blue: channel("blue", defaults.blue))
        }

        init(red: CGGammaValue, green: CGGammaValue, blue: CGGammaValue) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        var dictionary: [String: Double] {
            ["red": Double(red), "green": Double(green), "blue": Double(blue)]
        }
    }

    struct Setting: Equatable {
        var whitepoint: Point
        var blackpoint: Point
    }

    /// A display's transfer table: one value per input level, for each channel
    private struct Table {
        var red: [CGGammaValue]
        var green: [CGGammaValue]
        var blue: [CGGammaValue]

        var count: Int { red.count }
    }

    /// The table each display had before Hammerspoon first changed it, which settings scale
    private var originalTables: [CGDirectDisplayID: Table] = [:]
    private var settings: [CGDirectDisplayID: Setting] = [:]
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var delayedReapply: Task<Void, Never>?

    private init() {}

    /// The colours a display's white and black currently map to, read from its transfer table, or
    /// nil if the display has no readable table
    func gamma(for displayID: CGDirectDisplayID) -> Setting? {
        guard let table = Self.readTable(displayID), table.count > 0 else { return nil }
        let last = table.count - 1
        return Setting(
            whitepoint: Point(red: table.red[last], green: table.green[last], blue: table.blue[last]),
            blackpoint: Point(red: table.red[0], green: table.green[0], blue: table.blue[0])
        )
    }

    /// Scales the display's original transfer table so that white maps to `setting.whitepoint`
    /// and black to `setting.blackpoint`, and keeps it that way until `restore(always:)`
    /// - Returns: Whether the display accepted the table
    func set(_ setting: Setting, for displayID: CGDirectDisplayID) -> Bool {
        if originalTables[displayID] == nil {
            guard let table = Self.readTable(displayID), table.count > 0 else {
                AKError("hs.screen.setGamma: couldn't read the transfer table of display \(displayID)")
                return false
            }
            originalTables[displayID] = table
        }
        guard apply(setting, to: displayID) else {
            // Nothing was changed, so don't keep a table that would make restore() think it was
            if settings[displayID] == nil { originalTables[displayID] = nil }
            return false
        }
        settings[displayID] = setting
        startObserving()
        return true
    }

    /// Puts every display back to its ColorSync table and forgets all settings.
    /// - Parameter always: Whether to restore the ColorSync tables even if Hammerspoon hasn't
    ///   changed any, which also undoes changes other apps have made
    func restore(always: Bool) {
        stopObserving()
        let hadChanges = !settings.isEmpty
        settings = [:]
        originalTables = [:]
        guard always || hadChanges else { return }
        CGDisplayRestoreColorSyncSettings()
        AKDebug("hs.screen: restored ColorSync gamma")
    }

    // MARK: - Private

    private func apply(_ setting: Setting, to displayID: CGDirectDisplayID) -> Bool {
        guard let original = originalTables[displayID] else { return false }
        func scale(_ values: [CGGammaValue], _ black: CGGammaValue, _ white: CGGammaValue) -> [CGGammaValue] {
            values.map { black + (white - black) * $0 }
        }
        let white = setting.whitepoint
        let black = setting.blackpoint
        let red = scale(original.red, black.red, white.red)
        let green = scale(original.green, black.green, white.green)
        let blue = scale(original.blue, black.blue, white.blue)
        let error = unsafe CGSetDisplayTransferByTable(displayID, UInt32(original.count), red, green, blue)
        guard error == .success else {
            AKError("hs.screen.setGamma: display \(displayID) refused the transfer table (CGError \(error.rawValue))")
            return false
        }
        return true
    }

    private func reapplyAll() {
        var online = [CGDirectDisplayID](repeating: 0, count: 32)
        var onlineCount: UInt32 = 0
        guard unsafe CGGetOnlineDisplayList(UInt32(online.count), &online, &onlineCount) == .success else { return }
        let onlineIDs = Set(online.prefix(Int(onlineCount)))
        for (displayID, setting) in settings where onlineIDs.contains(displayID) {
            _ = apply(setting, to: displayID)
        }
    }

    /// Applies the settings again now, and once more a moment later, because macOS can reload
    /// ColorSync tables shortly after it posts the notification
    private func displaysDidReset() {
        reapplyAll()
        delayedReapply?.cancel()
        delayedReapply = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.reapplyAll()
        }
    }

    private func startObserving() {
        guard observers.isEmpty else { return }
        let notifications: [(NotificationCenter, Notification.Name)] = [
            (NotificationCenter.default, NSApplication.didChangeScreenParametersNotification),
            (NSWorkspace.shared.notificationCenter, NSWorkspace.screensDidWakeNotification),
            (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
            (NSWorkspace.shared.notificationCenter, NSWorkspace.sessionDidBecomeActiveNotification),
        ]
        observers = notifications.map { center, name in
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.displaysDidReset() }
            }
            return (center, token)
        }
    }

    private func stopObserving() {
        delayedReapply?.cancel()
        delayedReapply = nil
        for (center, token) in observers {
            center.removeObserver(token)
        }
        observers = []
    }

    private static func readTable(_ displayID: CGDirectDisplayID) -> Table? {
        let capacity = CGDisplayGammaTableCapacity(displayID)
        guard capacity > 0 else { return nil }
        var red = [CGGammaValue](repeating: 0, count: Int(capacity))
        var green = red
        var blue = red
        var count: UInt32 = 0
        guard unsafe CGGetDisplayTransferByTable(displayID, capacity, &red, &green, &blue, &count) == .success,
              count > 0 else {
            return nil
        }
        let used = Int(count)
        return Table(red: Array(red.prefix(used)), green: Array(green.prefix(used)), blue: Array(blue.prefix(used)))
    }
}
