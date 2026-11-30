//
//  SettingsWindowModel.swift
//  Hammerspoon 2
//
//  Created by Claude on 30/11/2026.
//

import AppKit
import Observation

/// Keeps the Settings window on screen as it resizes to fit each tab.
///
/// The window grows downwards from its top edge when a taller tab is selected, so on a small
/// screen it can end up partly below the Dock. This moves it back up when that happens, and
/// publishes the height of the window's own screen so tabs can limit how tall they grow.
@_documentation(visibility: private)
@MainActor
@Observable
final class SettingsWindowModel: WindowAccessorDelegate {
    var window: NSWindow? {
        didSet { screenChanged() }
    }

    /// The visible height of the screen the Settings window is on
    private(set) var screenHeight: CGFloat?

    func screenChanged() {
        let newHeight = window?.screen?.visibleFrame.height
        if newHeight != screenHeight {
            screenHeight = newHeight
        }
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
