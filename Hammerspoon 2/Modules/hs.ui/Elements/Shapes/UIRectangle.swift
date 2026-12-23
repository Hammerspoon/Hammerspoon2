//
//  UIRectangle.swift
//  Hammerspoon 2
//
//  Created by Claude Code on 12/02/2026.
//

import Foundation
import SwiftUI

/// SwiftUI view that directly observes an HSColor fill so only the rectangle
/// re-renders when the color changes — hover state and other modifiers are preserved.
private struct ReactiveRectangleFill: View {
    var fillColor: HSColor
    let cornerRadius: CGFloat
    let opacity: Double

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(fillColor.color)
            .opacity(opacity)
    }
}

class UIRectangle: ShapeModifiable, FrameModifiable, OpacityModifiable, InteractiveModifiable {
    var fillColor: HSColor?
    var strokeColor: HSColor?
    var strokeWidth: CGFloat = 1.0
    var cornerRadius: CGFloat = 0.0
    var elementFrame: UIFrame?
    var elementOpacity: Double = 1.0
    var clickCallback: (() -> Void)?
    var hoverCallback: ((Bool) -> Void)?

    func toSwiftUI() -> AnyView {
        var view: AnyView
        if let fill = fillColor {
            view = AnyView(
                ReactiveRectangleFill(
                    fillColor: fill,
                    cornerRadius: cornerRadius,
                    opacity: elementOpacity
                )
            )
        } else if let stroke = strokeColor?.color {
            view = AnyView(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(stroke, lineWidth: strokeWidth)
                    .opacity(elementOpacity)
            )
        } else {
            view = AnyView(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .opacity(elementOpacity)
            )
        }

        return applyInteractions(AnyView(view.uiFrame(elementFrame)))
    }
}
