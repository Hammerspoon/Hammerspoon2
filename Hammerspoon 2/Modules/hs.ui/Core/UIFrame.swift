//
//  UIFrame.swift
//  Hammerspoon 2
//
//  Created by Claude Code on 12/02/2026.
//

import Foundation
import SwiftUI

/// One dimension of an element's frame
enum UIDimension: Equatable {
    /// A fixed number of points
    case absolute(CGFloat)
    /// A share (0.0 to 1.0) of the space the element's container has, following it as it resizes
    case percentage(CGFloat)
    /// Whatever space is left over, shared with the container's other filling elements
    case fill

    /// Parse a value from JavaScript (number, "fill" or a string like "50%")
    static func parse(_ value: Any) -> UIDimension {
        if let number = value as? NSNumber {
            return .absolute(CGFloat(number.doubleValue))
        } else if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespaces)
            if trimmed == "fill" || trimmed == "100%" {
                return .fill
            } else if trimmed.hasSuffix("%") {
                let percentString = trimmed.dropLast()
                if let percent = Double(percentString) {
                    return .percentage(CGFloat(percent / 100.0))
                }
            }
        }
        return .absolute(0)
    }

    /// Resolve to an absolute value given a container dimension. Used by hs.canvas, which draws
    /// at fixed positions in a canvas of known size; hs.ui's layouts work out percentages
    /// themselves, as the window resizes.
    func resolve(containerSize: CGFloat) -> CGFloat {
        switch self {
        case .absolute(let value):
            return value
        case .percentage(let percent):
            return containerSize * percent
        case .fill:
            return containerSize
        }
    }

    /// The fixed size, for an absolute dimension
    var points: CGFloat? {
        if case .absolute(let value) = self { return value }
        return nil
    }

    /// The share of the container, for a percentage
    var fraction: CGFloat? {
        if case .percentage(let percent) = self { return percent }
        return nil
    }

    /// Whether the element stretches along this axis, rather than keeping a size of its own
    var isFlexible: Bool { points == nil }
}

/// An element's frame. A dimension left out keeps the element's own size along that axis.
struct UIFrame {
    var width: UIDimension?
    var height: UIDimension?

    private static let knownKeys: Set<String> = ["w", "h", "width", "height"]

    /// Create a frame from a JavaScript dictionary
    static func from(dict: [String: Any]) -> UIFrame? {
        let unknown = dict.keys.filter { !knownKeys.contains($0) }.sorted()
        if !unknown.isEmpty {
            AKWarning("hs.ui: frame() only takes w and h, so it ignores \(unknown.joined(separator: ", ")). Elements are placed by their stacks; use hs.canvas to place things at exact positions")
        }

        var frame = UIFrame()
        if let w = dict["w"] ?? dict["width"] {
            frame.width = UIDimension.parse(w)
        }
        if let h = dict["h"] ?? dict["height"] {
            frame.height = UIDimension.parse(h)
        }
        return frame
    }

    /// The shares of its container the element asks for, for its container's layout to read
    var fractions: UIFrameFractions {
        UIFrameFractions(width: width?.fraction, height: height?.fraction)
    }
}

/// The percentages an element was given, read by the stack layouts in UIStackLayout.swift
nonisolated struct UIFrameFractions: Equatable {
    var width: CGFloat?
    var height: CGFloat?
}

extension View {
    /// Sizes the view as `frame` says: a fixed size for points, and stretching for `fill` and
    /// percentages. The share a percentage gets is decided by the element's container, from
    /// the element's `UIFrameFractions`.
    func uiFrame(_ frame: UIFrame?) -> some View {
        self
            .frame(width: frame?.width?.points, height: frame?.height?.points)
            .frame(maxWidth: frame?.width?.isFlexible == true ? .infinity : nil,
                   maxHeight: frame?.height?.isFlexible == true ? .infinity : nil)
    }
}
