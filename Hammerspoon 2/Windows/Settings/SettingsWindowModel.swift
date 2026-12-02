//
//  SettingsWindowModel.swift
//  Hammerspoon 2
//
//  Created by Claude on 30/11/2026.
//

import AppKit

/// Keeps the Settings window on screen as it resizes to fit each tab.
///
/// The window grows downwards from its top edge when a taller tab is selected, so on a small
/// screen it can end up partly below the Dock. This moves it back up when that happens.
@_documentation(visibility: private)
@MainActor
final class SettingsWindowModel: WindowAccessorDelegate {
    var window: NSWindow?

    func keepOnScreen() {
        guard let window, let visibleFrame = window.screen?.visibleFrame else { return }
        let frame = window.frame
        guard frame.minY < visibleFrame.minY else { return }

        // Move up until the bottom is on screen, but never so far that the title bar isn't
        let newY = min(visibleFrame.minY, visibleFrame.maxY - frame.height)
        window.setFrameOrigin(NSPoint(x: frame.minX, y: newY))
    }
}
