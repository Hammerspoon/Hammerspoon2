//
//  UIText.swift
//  Hammerspoon 2
//
//  Created by Claude Code on 12/02/2026.
//

import Foundation
import SwiftUI

/// SwiftUI view that directly observes an HSString so only the text element
/// re-renders when the value changes — not the entire canvas.
private struct ReactiveText: View {
    var content: HSString
    let font: Font
    let foreground: Color
    let opacity: Double
    let frame: UIFrame?

    var body: some View {
        Text(content.value)
            .font(font)
            .foregroundStyle(foreground)
            // Text keeps the size it needs, rather than being truncated or wrapped to fit, along
            // any axis its frame() doesn't size; along one it does, it wraps to fit
            .fixedSize(horizontal: frame?.width == nil, vertical: frame?.height == nil)
            .opacity(opacity)
            .uiFrame(frame)
    }
}

class UIText: FrameModifiable, OpacityModifiable, InteractiveModifiable, TextModifiable {
    var content: HSString
    var font: Font = .body
    var foregroundColor: HSColor?
    var elementFrame: UIFrame?
    var elementOpacity: Double = 1.0
    var clickCallback: (() -> Void)?
    var hoverCallback: ((Bool) -> Void)?

    init(content: HSString) {
        self.content = content
    }

    func toSwiftUI() -> AnyView {
        let fg = foregroundColor?.color ?? Color.primary

        let view = AnyView(
            ReactiveText(
                content: content,
                font: font,
                foreground: fg,
                opacity: elementOpacity,
                frame: elementFrame
            )
        )

        return applyInteractions(view)
    }
}
