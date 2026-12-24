//
//  HSMenuBarModule.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore

// MARK: - JavaScript API Protocol

/// Module for creating and managing macOS system menu bar items.
///
/// Menu bar items appear in the right side of the macOS menu bar (alongside the clock, Wi-Fi icon, etc.).
/// Each item can display a title, an icon, or both, and can open a menu or invoke a callback when clicked.
///
/// ## Creating a simple title item
///
/// ```js
/// const item = hs.menubar.create()
/// item.title = "Hello"
/// item.setClickCallback(() => console.log("clicked!"))
/// ```
///
/// ## Creating an icon item with a static menu
///
/// ```js
/// const item = hs.menubar.create()
/// item.setIcon(HSImage.fromSymbol("star.fill"))
/// item.setTooltip("My automation")
/// item.setMenu([
///     { title: "Reload config", fn: () => hs.reload() },
///     { title: "-" },
///     { title: "Remove from menubar", fn: () => item.hide() }
/// ])
/// ```
///
/// ## Creating an item with a dynamic menu
///
/// ```js
/// const item = hs.menubar.create()
/// item.title = "Dynamic"
/// item.setMenu(() => [
///     { title: "Time: " + new Date().toLocaleTimeString() },
///     { title: "-" },
///     { title: "Remove from menubar", fn: () => item.hide() }
/// ])
/// ```
///
/// ## Keeping an item where the user put it
///
/// Give an item an autosave name, and macOS remembers where the user ⌘-dragged it to, across reloads and restarts.
///
/// ```js
/// const item = hs.menubar.create(false, "MySpoon")
/// item.title = "Hello"
/// ```
@objc protocol HSMenuBarModuleAPI: JSExport {
    /// Create a new menu bar item
    /// - Note: A visible item stays in the menu bar, with its callbacks, until it's hidden or destroyed, even if you don't keep a reference to it
    /// - Parameter hidden?: Pass true to create the item hidden (not shown in the menu bar). Defaults to false (immediately visible).
    /// - Parameter autosaveName?: {string} A name that macOS saves the item's position under, so that it's restored after a reload or restart. Use a different name for each item, such as your Spoon's name. Without one, the position may be lost or given to another item, as macOS names items by the order they're created in
    /// - Returns: A new HSMenuBarItem
    /// - Example:
    /// ```js
    /// const item = hs.menubar.create()
    /// const hidden = hs.menubar.create(true)  // not shown yet
    /// hidden.title = "Ready"
    /// hidden.show()
    /// const named = hs.menubar.create(false, "MySpoon")  // keeps its position across reloads
    /// ```
    @objc func create(_ hidden: Bool, _ autosaveName: JSValue) -> HSMenuBarItem
}

// MARK: - Implementation

@_documentation(visibility: private)
@MainActor
@objc class HSMenuBarModule: NSObject, HSModuleAPI, HSMenuBarModuleAPI {
    var moduleName = "hs.menubar"
    let engineID: UUID

    private var items = HSObjectTracker<HSMenuBarItem>()

    required init(engineID: UUID) {
        self.engineID = engineID
        super.init()
        AKGarbage("Init of \(moduleName): \(engineID)")
    }

    func shutdown() {
        items.shutdown()
    }

    isolated deinit {
        AKGarbage("Deinit of \(moduleName): \(engineID)")
    }

    @objc func toString() -> String {
        let n = items.activeCount
        return "<\(moduleName): \(n) menu bar item\(n == 1 ? "" : "s")>"
    }

    nonisolated override var description: String {
        MainActor.assumeIsolated { toString() }
    }

    @objc func create(_ hidden: Bool, _ autosaveName: JSValue) -> HSMenuBarItem {
        let item = HSMenuBarItem(inMenuBar: !hidden, autosaveName: validName(autosaveName), tracker: items)
        items.add(item)
        return item
    }

    private func validName(_ value: JSValue) -> String? {
        if value.isUndefined || value.isNull { return nil }
        guard value.isString, let name = value.toString(), !name.isEmpty else {
            AKWarning("hs.menubar.create(): autosaveName must be a non-empty string, so ignoring it")
            return nil
        }
        return name
    }
}
