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
        /// The display's UUID, which (unlike its ID) stays the same when it's reconnected, or the
        /// Mac restarts. Identical displays without serial numbers can share one
        let uuid: String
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

    /// One entry per display Hammerspoon has changed, so displays sharing a UUID each keep theirs
    private var entries: [Entry] = []
    /// The displays that were online when they were last checked, to tell a display that has just
    /// appeared from one that was already there
    private var lastOnline: Set<CGDirectDisplayID> = []
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var delayedReapply: Task<Void, Never>?

    // Tests replace these to stand in for displays coming and going, which real displays can't
    // be made to do on cue
    /// The displays that are online right now
    var currentDisplays: @MainActor () -> [OnlineDisplay] = { HSGamma.onlineDisplays() }
    /// Whether a returning display's transfer table can be read yet
    var canReadReturningTable: (CGDirectDisplayID) -> Bool = { _ in true }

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
        return set(setting, for: displayID, uuid: uuid)
    }

    /// `set(_:for:)` for a display whose UUID is already known
    func set(_ setting: Setting, for displayID: CGDirectDisplayID, uuid: String) -> Bool {
        if entries.isEmpty { lastOnline = Set(currentDisplays().map(\.displayID)) }
        let index = entries.firstIndex { $0.uuid == uuid && $0.displayID == displayID }
            ?? returningEntry(uuid: uuid, displayID: displayID)
        // While Hammerspoon's table is applied, the display's own table is the one saved earlier.
        // An entry that's offline, or that's this display back with a new ID, shows the display's
        // own table again
        let original: Table
        if let index, entries[index].isOnline, entries[index].displayID == displayID {
            original = entries[index].original
        } else if let table = Self.readTable(displayID), table.count > 0 {
            original = table
        } else {
            AKError("hs.screen.setGamma: couldn't read the transfer table of display \(displayID)")
            return false
        }
        // Only a successful write counts, so that restore(always: false) leaves alone displays
        // Hammerspoon hasn't changed
        guard Self.apply(setting, scaling: original, to: displayID) else { return false }
        let entry = Entry(uuid: uuid, setting: setting, displayID: displayID, original: original)
        if let index {
            entries[index] = entry
        } else {
            entries.append(entry)
        }
        startObserving()
        return true
    }

    /// The entry for a display that's back with a new ID, before `displaysChanged(online:)` has
    /// noticed (a script's `change` watcher can run first), so it isn't saved twice. As in
    /// `displaysChanged(online:)`, it must be unambiguous: this is the only display with its UUID
    /// that has just appeared, and exactly one entry with that UUID has lost its display.
    private func returningEntry(uuid: String, displayID: CGDirectDisplayID) -> Int? {
        let current = currentDisplays()
        let currentIDs = Set(current.map(\.displayID))
        let appeared = current.filter { display in
            display.uuid == uuid && !lastOnline.contains(display.displayID)
                && !entries.contains { $0.displayID == display.displayID }
        }
        guard appeared.count == 1, appeared[0].displayID == displayID else { return nil }
        let waiting = entries.indices.filter { entries[$0].uuid == uuid && !currentIDs.contains(entries[$0].displayID) }
        return waiting.count == 1 ? waiting.first : nil
    }

    /// Puts every display back to its ColorSync table and forgets all settings.
    /// - Parameter always: Whether to restore the ColorSync tables even if Hammerspoon hasn't
    ///   changed any, which also undoes changes other apps have made
    func restore(always: Bool) {
        stopObserving()
        let hadChanges = !entries.isEmpty
        entries = []
        lastOnline = []
        guard always || hadChanges else { return }
        CGDisplayRestoreColorSyncSettings()
        AKDebug("hs.screen: restored ColorSync gamma")
    }

    /// Applies each setting again to its display, if the display is among `online`.
    ///
    /// Each entry goes to the online display with its UUID and ID. Failing that, it goes to one
    /// that has just appeared with its UUID (the same display back with a new ID), but only when
    /// that can't be confused with another display: exactly one such display, and exactly one
    /// entry with that UUID looking for one. Otherwise the entry waits, rather than guessing and
    /// perhaps blacking out the wrong screen.
    ///
    /// A display that's back after being offline, or that has a new ID, shows its own (ColorSync)
    /// table again, so that's read afresh as its original. One that stayed online keeps the
    /// original saved earlier, since its current table is Hammerspoon's. An entry whose display is
    /// offline keeps its setting, for when it returns.
    func displaysChanged(online: [OnlineDisplay]) {
        let onlineIDs = Set(online.map(\.displayID))
        var matched: [Int: CGDirectDisplayID] = [:]
        for (index, entry) in entries.enumerated()
        where online.contains(OnlineDisplay(displayID: entry.displayID, uuid: entry.uuid)) {
            matched[index] = entry.displayID
        }
        for uuid in Set(entries.map(\.uuid)) {
            let waiting = entries.indices.filter { entries[$0].uuid == uuid && matched[$0] == nil }
            let appeared = online.filter { display in
                display.uuid == uuid && !lastOnline.contains(display.displayID) && !matched.values.contains(display.displayID)
            }
            if waiting.count == 1, appeared.count == 1, let index = waiting.first {
                matched[index] = appeared[0].displayID
            }
        }
        // A display whose table can't be read yet stays "just appeared", so the delayed pass can
        // match it again
        var unread: Set<CGDirectDisplayID> = []
        defer { lastOnline = onlineIDs.subtracting(unread) }

        for index in entries.indices {
            guard let displayID = matched[index] else {
                if entries[index].isOnline {
                    AKDebug("hs.screen: display \(entries[index].uuid) went away; keeping its gamma for its return")
                }
                entries[index].isOnline = false
                continue
            }
            if !entries[index].isOnline || entries[index].displayID != displayID {
                guard canReadReturningTable(displayID), let table = Self.readTable(displayID), table.count > 0 else {
                    unread.insert(displayID)
                    continue
                }
                entries[index].original = table
                entries[index].isOnline = true
                entries[index].displayID = displayID
                AKDebug("hs.screen: display \(entries[index].uuid) is back as display \(displayID); applying its gamma")
            }
            _ = Self.apply(entries[index].setting, scaling: entries[index].original, to: displayID)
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

    static func onlineDisplays() -> [OnlineDisplay] {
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
        displaysChanged(online: currentDisplays())
        delayedReapply?.cancel()
        delayedReapply = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            displaysChanged(online: currentDisplays())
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
