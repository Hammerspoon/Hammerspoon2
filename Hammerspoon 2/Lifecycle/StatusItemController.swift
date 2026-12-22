//
//  StatusItemController.swift
//  Hammerspoon 2
//

import AppKit
import Observation
import Sparkle

/// Hammerspoon's own menu bar item, shown while `dockMenuBehaviour` asks for it.
///
/// This is a plain `NSStatusItem` rather than SwiftUI's `MenuBarExtra`, whose controller observes
/// the status item's button and pushes its label back into it on every change. After a display
/// change that could loop forever: AppKit redrawing the item's per-display replicants changed the
/// button's appearance, `MenuBarExtra` set the button's image and title again, which resized the
/// item's window onto a screen of a different scale, which redrew the replicants (#653). Here the
/// button's image is set once, so nothing feeds AppKit's redraws back into it.
@_documentation(visibility: private)
@MainActor
final class StatusItemController: NSObject {
    static let shared = StatusItemController()

    private var statusItem: NSStatusItem?
    private var visibilityObservation: NSKeyValueObservation?
    private var settingsTask: Task<Void, Never>?

    /// Shows or hides the item to match the settings, now and whenever they change
    func start() {
        guard settingsTask == nil else { return }
        let settings = SettingsManager.shared
        settingsTask = Task { [weak self] in
            for await showMenuItem in Observations({ settings.dockMenuBehaviour.showMenuItem }) {
                self?.setShown(showMenuItem)
            }
        }
    }

    private func setShown(_ shown: Bool) {
        if shown, statusItem == nil {
            statusItem = makeStatusItem()
        } else if !shown, let statusItem {
            visibilityObservation = nil
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "Hammerspoon 2"
        // The user can ⌘-drag it out of the menu bar, which we treat as turning it off
        item.behavior = .removalAllowed
        // AppKit remembers a removed item as hidden, so bring it back when the settings ask for it
        item.isVisible = true

        if let button = item.button {
            let image = NSImage(named: "MenubarIcon")
            image?.accessibilityDescription = "Hammerspoon 2"
            button.image = image
            button.toolTip = "Hammerspoon 2"
        }
        item.menu = makeMenu()

        visibilityObservation = item.observe(\.isVisible, options: [.new]) { _, change in
            guard change.newValue == false else { return }
            // KVO from AppKit arrives on the main thread. Change the setting afterwards, rather
            // than removing the item from inside its own notification.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    SettingsManager.shared.dockMenuBehaviour.showMenuItem = false
                }
            }
        }
        return item
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(menuItem("Reload Config", action: #selector(reloadConfig)))
        menu.addItem(menuItem("Show Config", action: #selector(showConfig)))
        menu.addItem(.separator())
        menu.addItem(menuItem("Settings...", action: #selector(showSettings)))
        menu.addItem(menuItem("Console...", action: #selector(showConsole)))
        menu.addItem(menuItem("API Documentation", action: #selector(showDocumentation)))
        menu.addItem(.separator())
        // Sparkle's controller enables and disables this item itself, through menu validation
        let checkForUpdates = NSMenuItem(title: "Check for Updates…",
                                         action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
                                         keyEquivalent: "")
        checkForUpdates.target = AppUpdater.controller
        menu.addItem(checkForUpdates)
        menu.addItem(.separator())
        menu.addItem(menuItem("Quit", action: #selector(quit)))
        return menu
    }

    private func menuItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func reloadConfig() {
        try? ManagerManager.shared.reload()
    }

    @objc private func showConfig() {
        NSWorkspace.shared.open(SettingsManager.shared.configLocation.deletingLastPathComponent())
    }

    @objc private func showSettings() {
        AppWindows.shared.showSettings(AppWindows.shared.settingsTab)
    }

    @objc private func showConsole() {
        AppWindows.shared.showConsole()
    }

    @objc private func showDocumentation() {
        NSApplication.shared.activate(ignoringOtherApps: true)
        JSEngine.shared.eval("hs.docs.show()")
    }

    @objc private func quit() {
        ManagerManager.shared.shutdown()
    }
}
