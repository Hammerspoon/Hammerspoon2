//
//  UIGlassBackground.swift
//  Hammerspoon 2
//

import AppKit
import SwiftUI

/// The Liquid Glass an `hs.ui` window's content is drawn on, as set with `backgroundGlass()`.
struct UIGlassBackground: Equatable {
    enum Style: Equatable {
        case regular
        case clear
    }

    /// The corner radius used when none is asked for
    static let defaultCornerRadius: CGFloat = 16

    var style: Style = .regular
    var tint: NSColor?
    var cornerRadius: CGFloat = defaultCornerRadius

    /// The SwiftUI glass to draw
    var glass: Glass {
        let base: Glass = style == .clear ? .clear : .regular
        guard let tint else { return base }
        return base.tint(Color(nsColor: tint))
    }
}
