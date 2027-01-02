//
//  UICanvasView.swift
//  Hammerspoon 2
//
//  Created by Claude Code on 12/02/2026.
//

import SwiftUI

/// SwiftUI view that renders an HSUIElement tree.
/// Reactive values (HSColor, HSString, HSImage) are observed directly by each element's
/// SwiftUI view, so only the specific element re-renders when a value changes — the rest
/// of the canvas (including any .onHover modifiers) is left untouched.
///
/// The content is laid out in whatever size the window has, so elements given a percentage or
/// `fill` follow the window as it's resized. The window can't be made smaller than the content
/// needs: NSHostingView makes the content's minimum size the window's.
struct UICanvasView: View {
    let element: any HSUIElement
    let background: UICanvasBackground

    var body: some View {
        // A percentage on the outermost element is a share of the whole window
        let canvas = UIZStackLayout(fillsProposal: true) {
            element.stackChild()
        }

        switch background {
        case .color(let color):
            canvas.background(color.ignoresSafeArea())
        case .glass(let glass, let cornerRadius):
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            // glassEffect(in:) only shapes the glass, so clip the content too, or a web view
            // or fill that reaches the window's edges pokes out past the rounded corners
            canvas
                .glassEffect(glass, in: shape)
                .clipShape(shape)
        }
    }
}
