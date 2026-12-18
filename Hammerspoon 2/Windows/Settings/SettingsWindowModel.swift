//
//  SettingsWindowModel.swift
//  Hammerspoon 2
//
//  Created by Claude on 30/11/2026.
//

import AppKit

/// Looks after the Settings window: keeps it on screen as it resizes to fit each tab, and keeps
/// "Settings - " at the front of its title.
///
/// The window grows downwards from its top edge when a taller tab is selected, so on a small
/// screen it can end up partly below the Dock. This moves it back up when that happens.
///
/// SwiftUI titles the window after the selected tab, which on the Console tab gives it the same
/// title as the Console window. The tab labels in the toolbar are separate from the window title,
/// so prefixing the title tells the two windows apart without making the labels any longer.
@_documentation(visibility: private)
@MainActor
final class SettingsWindowModel: WindowAccessorDelegate {
    static let titlePrefix = "Settings - "

    var window: NSWindow? {
        didSet {
            guard window !== oldValue else { return }
            titleObservation = nil
            guard let window else { return }
            // SwiftUI sets the title again each time the tab changes. KVO notifies synchronously
            // inside the setter, so the prefixed title replaces it before anything is drawn.
            titleObservation = window.observe(\.title, options: [.initial, .new]) { window, _ in
                MainActor.assumeIsolated {
                    SettingsWindowModel.prefixTitle(of: window)
                }
            }
        }
    }

    private var titleObservation: NSKeyValueObservation?

    private static func prefixTitle(of window: NSWindow) {
        let title = window.title
        guard !title.isEmpty, !title.hasPrefix(titlePrefix) else { return }
        window.title = titlePrefix + title
    }

    func keepOnScreen() {
        guard let window, let visibleFrame = window.screen?.visibleFrame else { return }
        let frame = window.frame
        guard frame.minY < visibleFrame.minY else { return }

        // Move up until the bottom is on screen, but never so far that the title bar isn't
        let newY = min(visibleFrame.minY, visibleFrame.maxY - frame.height)
        window.setFrameOrigin(NSPoint(x: frame.minX, y: newY))
    }
}
