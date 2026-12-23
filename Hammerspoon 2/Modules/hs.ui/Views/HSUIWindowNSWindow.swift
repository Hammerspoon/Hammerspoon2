//
//  HSUIWindowNSWindow.swift
//  Hammerspoon 2
//

import AppKit

/// The window an `HSUIWindow` is shown in.
@MainActor
final class HSUIWindowNSWindow: NSWindow {
    // Set by HSUIWindow.allowKeyboardFocus(); nil keeps AppKit's choice, which refuses
    // borderless windows.
    var canBecomeKeyOverride: Bool?

    override var canBecomeKey: Bool {
        canBecomeKeyOverride ?? super.canBecomeKey
    }

    // Set by HSUIWindow.acceptFirstClick(). AppKit only uses a click on a window that isn't
    // key, or in an app that isn't active, to activate it, unless the view under the pointer
    // accepts first mouse. A web view inside a SwiftUI WebView can't be made to, so the
    // window hands that click on to the view itself.
    var acceptsFirstClick = false

    // The view given the activating mouse-down, which also gets the drags and the mouse-up
    // that follow it, because AppKit didn't see that view take the click
    private weak var firstClickTarget: NSView?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            // A view that swallowed its mouse-up must not get the next click's
            firstClickTarget = nil
        } else if let target = firstClickTarget {
            switch event.type {
            case .leftMouseDragged:
                target.mouseDragged(with: event)
                return
            case .leftMouseUp:
                firstClickTarget = nil
                target.mouseUp(with: event)
                return
            default:
                break
            }
        }

        // Only a window that can become key spends a click on focusing itself: AppKit hands
        // clicks on any other window straight to its content
        let isFirstClick = acceptsFirstClick && event.type == .leftMouseDown && canBecomeKey
            && (!isKeyWindow || !NSApp.isActive)
        super.sendEvent(event)

        guard isFirstClick, let contentView else { return }
        let point = contentView.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
        guard let target = contentView.hitTest(point), !target.acceptsFirstMouse(for: event) else { return }
        firstClickTarget = target
        target.mouseDown(with: event)
    }

    // AppKit moves a window that overlaps the menu bar down below it. A titled window keeps
    // that, so its title bar isn't hidden behind the menu bar, but a borderless overlay goes
    // exactly where it was asked to, matching hs.canvas.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        guard styleMask.contains(.titled) else { return frameRect }
        return super.constrainFrameRect(frameRect, to: screen)
    }
}
