//
//  HSGamma.swift
//  Hammerspoon 2
//

import AppKit
import CoreGraphics

/// Applies display gamma (colour transfer tables) for `HSScreen.setGamma()`, and keeps them applied.
///
/// macOS replaces a display's transfer table with its ColorSync one whenever the display
/// configuration changes or the displays wake, so the settings are remembered per display (by its
/// UUID, which survives the display being reconnected) and applied again after those events. The
/// window server restores every display's ColorSync table itself when Hammerspoon quits.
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

    /// What Hammerspoon has applied to one display
    private struct Entry {
        var setting: Setting
        /// The display's ID when it was last online. A display can come back with a different ID
        var displayID: CGDirectDisplayID
        /// The table the display had before Hammerspoon changed it, which the setting scales
        var original: Table
        /// Whether the display was online when the displays were last checked
        var isOnline = true
    }

    /// A display that's online, and its persistent identity
    struct OnlineDisplay: Equatable {
        let displayID: CGDirectDisplayID
        let uuid: String
    }

    /// Settings by display UUID, which (unlike its ID) stays the same when a display is
    /// reconnected, or the Mac restarts
    private var entries: [String: Entry] = [:]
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
    /// and black to `setting.blackpoint`, and keeps it that way until `restore(always:)`, including
    /// when the display is disconnected and connected again
    /// - Returns: Whether the display accepted the table
    func set(_ setting: Setting, for displayID: CGDirectDisplayID) -> Bool {
        guard let uuid = Self.uuid(of: displayID) else {
            AKError("hs.screen.setGamma: display \(displayID) has no UUID; is it still connected?")
            return false
        }
        // While Hammerspoon's table is applied, the display's own table is the one saved earlier
        let original: Table
        if let entry = entries[uuid], entry.isOnline, entry.displayID == displayID {
            original = entry.original
        } else if let table = Self.readTable(displayID), table.count > 0 {
            original = table
        } else {
            AKError("hs.screen.setGamma: couldn't read the transfer table of display \(displayID)")
            return false
        }
        // Only a successful write counts, so that restore(always: false) leaves alone displays
        // Hammerspoon hasn't changed
        guard Self.apply(setting, scaling: original, to: displayID) else { return false }
        entries[uuid] = Entry(setting: setting, displayID: displayID, original: original)
        startObserving()
        return true
    }

    /// Puts every display back to its ColorSync table and forgets all settings.
    /// - Parameter always: Whether to restore the ColorSync tables even if Hammerspoon hasn't
    ///   changed any, which also undoes changes other apps have made
    func restore(always: Bool) {
        stopObserving()
        let hadChanges = !entries.isEmpty
        entries = [:]
        guard always || hadChanges else { return }
        CGDisplayRestoreColorSyncSettings()
        AKDebug("hs.screen: restored ColorSync gamma")
    }

    /// Applies each setting again to its display, if the display is among `online`.
    ///
    /// A display that's back after being offline shows its own (ColorSync) table again, so that's
    /// read afresh as its original; one that stayed online keeps the original saved earlier, since
    /// its current table may be Hammerspoon's. A display that's offline keeps its setting, for when
    /// it returns.
    func displaysChanged(online: [OnlineDisplay]) {
        for (uuid, entry) in entries {
            var entry = entry
            let matches = online.filter { $0.uuid == uuid }
            // Displays without a serial number can share a UUID, so prefer the one with the same ID
            guard let display = matches.first(where: { $0.displayID == entry.displayID }) ?? matches.first else {
                if entry.isOnline { AKDebug("hs.screen: display \(uuid) went away; keeping its gamma for its return") }
                entry.isOnline = false
                entries[uuid] = entry
                continue
            }
            if !entry.isOnline {
                guard let table = Self.readTable(display.displayID), table.count > 0 else { continue }
                entry.original = table
                entry.isOnline = true
                AKDebug("hs.screen: display \(uuid) is back as display \(display.displayID); applying its gamma")
            }
            entry.displayID = display.displayID
            entries[uuid] = entry
            _ = Self.apply(entry.setting, scaling: entry.original, to: display.displayID)
        }
    }

    // MARK: - Private

    private static func apply(_ setting: Setting, scaling original: Table, to displayID: CGDirectDisplayID) -> Bool {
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

    private static func onlineDisplays() -> [OnlineDisplay] {
        var online = [CGDirectDisplayID](repeating: 0, count: 32)
        var onlineCount: UInt32 = 0
        guard unsafe CGGetOnlineDisplayList(UInt32(online.count), &online, &onlineCount) == .success else { return [] }
        return online.prefix(Int(onlineCount)).compactMap { displayID in
            uuid(of: displayID).map { OnlineDisplay(displayID: displayID, uuid: $0) }
        }
    }

    /// Applies the settings again now, and once more a moment later, because macOS can reload
    /// ColorSync tables shortly after it posts the notification
    private func displaysDidReset() {
        displaysChanged(online: Self.onlineDisplays())
        delayedReapply?.cancel()
        delayedReapply = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.displaysChanged(online: Self.onlineDisplays())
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

    static func uuid(of displayID: CGDirectDisplayID) -> String? {
        guard let cfUUID = unsafe CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, cfUUID) as String?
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
