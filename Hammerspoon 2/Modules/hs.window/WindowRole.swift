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
        guard role == UIElement.Role.textField.rawValue else { return role }
        // Only a text field is worth the extra lookups
        let subrole: String? = try? element.attribute(.subrole)
        let bundleID = (try? element.pid()).flatMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }
        return correctedRole(role: role, subrole: subrole, bundleID: bundleID)
    }

    /// Whether an element is a window
    nonisolated static func isWindow(_ element: UIElement) -> Bool {
        role(of: element) == UIElement.Role.window.rawValue
    }

    /// The role an element really has: `AXWindow` for a text field with a window's subrole in an
    /// application known to report its windows that way, or else the role it reports
    /// - Parameters:
    ///   - role: The element's reported role
    ///   - subrole: The element's subrole
    ///   - bundleID: The bundle ID of the element's application
    nonisolated static func correctedRole(role: String?, subrole: String?, bundleID: String?) -> String? {
        guard role == UIElement.Role.textField.rawValue,
              subrole == UIElement.Role.Subrole.standardWindow.rawValue || subrole == UIElement.Role.Subrole.dialog.rawValue,
              let bundleID, textFieldWindowBundleIDs.contains(bundleID) else {
            return role
        }
        return UIElement.Role.window.rawValue
    }
}
