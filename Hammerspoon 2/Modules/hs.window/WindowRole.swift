//
//  WindowRole.swift
//  Hammerspoon 2
//

import AppKit
import AXSwift

/// Reads whether an accessibility element is a window, allowing for applications that misreport it.
///
/// GNU Emacs reports its frames' role as `AXTextField`, although their subrole is that of a window
/// (`AXStandardWindow`, or `AXDialog` while minimized or hidden, as for every window). It has done
/// so for a long time, so its windows are taken to be windows when they look like that.
enum WindowRole {
    /// Applications whose windows report the `AXTextField` role
    nonisolated static let textFieldWindowBundleIDs: Set<String> = ["org.gnu.Emacs"]

    /// An element's role, with `AXWindow` for a window that misreports it
    nonisolated static func role(of element: UIElement) -> String? {
        let role: String? = try? element.attribute(.role)
        return role == UIElement.Role.textField.rawValue && isMisreportedWindow(element) ? UIElement.Role.window.rawValue : role
    }

    /// Whether an element is a window
    nonisolated static func isWindow(_ element: UIElement) -> Bool {
        role(of: element) == UIElement.Role.window.rawValue
    }

    /// Whether an element with the `AXTextField` role is really a window of an application known
    /// to report its windows that way
    private nonisolated static func isMisreportedWindow(_ element: UIElement) -> Bool {
        let subrole: String? = try? element.attribute(.subrole)
        guard subrole == UIElement.Role.Subrole.standardWindow.rawValue || subrole == UIElement.Role.Subrole.dialog.rawValue,
              let pid = try? element.pid(),
              let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else {
            return false
        }
        return textFieldWindowBundleIDs.contains(bundleID)
    }
}
