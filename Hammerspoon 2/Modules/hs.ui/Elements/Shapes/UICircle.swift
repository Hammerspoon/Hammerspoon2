//
//  UICircle.swift
//  Hammerspoon 2
//
//  Created by Claude Code on 12/02/2026.
//

import Foundation
import SwiftUI

/// SwiftUI view that directly observes an HSColor fill so only the circle
/// re-renders when the color changes.
private struct ReactiveCircleFill: View {
    var fillColor: HSColor
    let opacity: Double

    var body: some View {
        Circle()
            .fill(fillColor.color)
            .opacity(opacity)
    }
}

class UICircle: ShapeModifiable, FrameModifiable, OpacityModifiable, InteractiveModifiable {
    var fillColor: HSColor?
    var strokeColor: HSColor?
    var strokeWidth: CGFloat = 1.0
    var cornerRadius: CGFloat = 0.0  // Not used for circles but required by protocol
    var elementFrame: UIFrame?
    var elementOpacity: Double = 1.0
    var clickCallback: (() -> Void)?
    var hoverCallback: ((Bool) -> Void)?

    /// The circle's frame: one given a fixed width and height takes up only the smaller of the
    /// two, as it's drawn that size anyway
    private var circleFrame: UIFrame? {
        guard let frame = elementFrame,
              let width = frame.width?.points, let height = frame.height?.points else { return elementFrame }
        let diameter = min(width, height)
        return UIFrame(width: .absolute(diameter), height: .absolute(diameter))
    }

    func toSwiftUI() -> AnyView {
        var view: AnyView
        if let fill = fillColor {
            view = AnyView(
                ReactiveCircleFill(
                    fillColor: fill,
                    opacity: elementOpacity
                )
            )
        } else if let stroke = strokeColor?.color {
            view = AnyView(
                Circle()
                    .stroke(stroke, lineWidth: strokeWidth)
                    .opacity(elementOpacity)
            )
        } else {
            view = AnyView(
                Circle()
                    .opacity(elementOpacity)
            )
        }

        return applyInteractions(AnyView(view.uiFrame(circleFrame)))
    }
}
