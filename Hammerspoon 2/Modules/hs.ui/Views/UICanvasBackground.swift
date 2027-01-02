//
//  UICanvasBackground.swift
//  Hammerspoon 2
//

import SwiftUI

/// What `UICanvasView` draws behind an `hs.ui` window's content, set with
/// `backgroundColor()` or `backgroundGlass()`.
enum UICanvasBackground {
    /// A flat color filling the window
    case color(Color)
    /// Liquid Glass in a rounded rectangle, which also clips the content to its corners
    case glass(Glass, cornerRadius: CGFloat)
}
