//
//  UIStackLayout.swift
//  Hammerspoon 2
//

import SwiftUI

// The layouts behind vstack(), hstack(), zstack() and the window's own content.
//
// They lay children out like SwiftUI's stacks, with one addition: a child given a percentage,
// like frame({w: "50%"}), gets that share of the stack's own size, decided afresh on every
// layout pass. So it follows the window as it's resized, and it adds nothing to the window's
// minimum size beyond what its own content needs. (SwiftUI's stacks can't do this: they divide
// their space between their children before a child could ask for a share of the whole.)
//
// Everything else is left to SwiftUI: an element with a fixed size keeps it, and the window
// can't be made smaller than the fixed-size content it holds. Elements that fill, like a
// rectangle with no frame() or frame({w: "fill"}), share whatever space is left over.

/// The percentages a child was given in its frame(), for its stack to read
nonisolated struct UIFrameFractionsKey: LayoutValueKey {
    static let defaultValue = UIFrameFractions()
}

extension HSUIElement {
    /// The element's view, tagged with the percentages its stack lays it out by
    func stackChild() -> AnyView {
        AnyView(toSwiftUI().layoutValue(
            key: UIFrameFractionsKey.self,
            value: (self as? any FrameModifiable)?.elementFrame?.fractions ?? UIFrameFractions()
        ))
    }
}

/// `fraction` of `length`, keeping an infinite length (SwiftUI's "as big as you can be" probe) infinite
nonisolated private func share(_ fraction: CGFloat, of length: CGFloat) -> CGFloat {
    guard length.isInfinite else { return fraction * length }
    return fraction > 0 ? .infinity : 0
}

/// The size a child given `fraction` of `length` takes: its share, unless its content needs more
nonisolated private func shareSize(_ fraction: CGFloat?, of length: CGFloat?, measured: CGFloat) -> CGFloat {
    guard let fraction, let length else { return measured }
    return max(share(fraction, of: length), measured)
}

/// A stack's length along an axis: a stack holding a percentage along it takes all the space
/// it's offered there, as that's what the percentage is a share of. Otherwise it hugs its children.
nonisolated private func stackLength(_ content: CGFloat, proposed: CGFloat?, fills: Bool) -> CGFloat {
    guard fills, let proposed else { return content }
    return max(content, proposed)
}

// MARK: - vstack / hstack

nonisolated private enum StackAxis {
    case horizontal, vertical

    func main(_ size: CGSize) -> CGFloat { self == .horizontal ? size.width : size.height }
    func cross(_ size: CGSize) -> CGFloat { self == .horizontal ? size.height : size.width }
    func main(_ proposal: ProposedViewSize) -> CGFloat? { self == .horizontal ? proposal.width : proposal.height }
    func cross(_ proposal: ProposedViewSize) -> CGFloat? { self == .horizontal ? proposal.height : proposal.width }
    func main(_ fractions: UIFrameFractions) -> CGFloat? { self == .horizontal ? fractions.width : fractions.height }
    func cross(_ fractions: UIFrameFractions) -> CGFloat? { self == .horizontal ? fractions.height : fractions.width }

    func size(main: CGFloat, cross: CGFloat) -> CGSize {
        self == .horizontal ? CGSize(width: main, height: cross) : CGSize(width: cross, height: main)
    }

    func proposal(main: CGFloat?, cross: CGFloat?) -> ProposedViewSize {
        self == .horizontal ? ProposedViewSize(width: main, height: cross) : ProposedViewSize(width: cross, height: main)
    }
}

/// How a vstack or hstack divides a proposed size between its children
nonisolated private struct LinearStackPlan {
    /// Each child's length along the stack
    var mains: [CGFloat]
    /// Each child's breadth across the stack
    var crosses: [CGFloat]
    /// What each child is offered across the stack
    var crossProposals: [CGFloat?]
    var spacing: CGFloat
    /// Whether any child has a percentage along, or across, the stack
    var hasMainFraction: Bool
    var hasCrossFraction: Bool

    var totalSpacing: CGFloat { spacing * CGFloat(max(mains.count - 1, 0)) }
    var mainLength: CGFloat { mains.reduce(0, +) + totalSpacing }
    var crossLength: CGFloat { crosses.max() ?? 0 }

    init(axis: StackAxis, spacing: CGFloat, proposal: ProposedViewSize, subviews: LayoutSubviews) {
        self.spacing = spacing
        let count = subviews.count
        let fractions = subviews.map { $0[UIFrameFractionsKey.self] }
        let proposedMain = axis.main(proposal)
        let proposedCross = axis.cross(proposal)
        hasMainFraction = fractions.contains { axis.main($0) != nil }
        hasCrossFraction = fractions.contains { axis.cross($0) != nil }

        let crossProposals: [CGFloat?] = fractions.map { fractions in
            guard let fraction = axis.cross(fractions), let proposedCross else { return proposedCross }
            return share(fraction, of: proposedCross)
        }
        func measure(_ index: Int, main: CGFloat?) -> CGSize {
            subviews[index].sizeThatFits(axis.proposal(main: main, cross: crossProposals[index]))
        }

        var mains = [CGFloat](repeating: 0, count: count)
        if let proposedMain {
            let available = max(proposedMain - spacing * CGFloat(max(count - 1, 0)), 0)
            var remaining = available
            var others: [Int] = []

            // Percentages first: each takes its share of the stack's length less the gaps
            // between children (so percentages adding up to 100% fill the stack exactly), or
            // what its content needs if that's more
            for index in 0..<count {
                guard let fraction = axis.main(fractions[index]) else {
                    others.append(index)
                    continue
                }
                let offered = share(fraction, of: available)
                mains[index] = max(offered, axis.main(measure(index, main: offered)))
                remaining = available.isInfinite ? .infinity : max(remaining - mains[index], 0)
            }

            // Then the rest, like SwiftUI's stacks: least flexible first, so fixed-size children
            // get their size and filling children share the remainder. Each is offered its own
            // minimum plus an even split of the space left once every unplaced child's minimum is
            // held back, so a child placed early can't take space a later one needs.
            var minimums: [Int: CGFloat] = [:]
            var flexibility: [Int: CGFloat] = [:]
            for index in others {
                let minimum = axis.main(measure(index, main: 0))
                minimums[index] = minimum
                flexibility[index] = axis.main(measure(index, main: .infinity)) - minimum
            }
            let order = others.sorted { flexibility[$0, default: 0] < flexibility[$1, default: 0] }
            var unplacedMinimum = order.reduce(0) { $0 + minimums[$1, default: 0] }
            var left = order.count
            for index in order {
                let minimum = minimums[index, default: 0]
                unplacedMinimum -= minimum
                let spare = max(remaining - minimum - unplacedMinimum, 0)
                mains[index] = axis.main(measure(index, main: minimum + spare / CGFloat(left)))
                remaining = remaining.isInfinite ? .infinity : max(remaining - mains[index], 0)
                left -= 1
            }
        } else {
            for index in 0..<count {
                mains[index] = axis.main(measure(index, main: nil))
            }
        }

        self.mains = mains
        self.crossProposals = crossProposals
        self.crosses = (0..<count).map { index in
            shareSize(axis.cross(fractions[index]), of: proposedCross,
                      measured: axis.cross(measure(index, main: mains[index])))
        }
    }
}

nonisolated private func linearStackSize(axis: StackAxis, spacing: CGFloat, proposal: ProposedViewSize,
                                         subviews: LayoutSubviews) -> CGSize {
    let plan = LinearStackPlan(axis: axis, spacing: spacing, proposal: proposal, subviews: subviews)
    return axis.size(main: stackLength(plan.mainLength, proposed: axis.main(proposal), fills: plan.hasMainFraction),
                     cross: stackLength(plan.crossLength, proposed: axis.cross(proposal), fills: plan.hasCrossFraction))
}

nonisolated private func placeLinearStack(axis: StackAxis, spacing: CGFloat, in bounds: CGRect, subviews: LayoutSubviews) {
    let plan = LinearStackPlan(axis: axis, spacing: spacing, proposal: ProposedViewSize(bounds.size), subviews: subviews)
    let boundsMain = axis.main(bounds.size)
    let start = axis == .horizontal ? bounds.minX : bounds.minY
    var cursor = start + max(boundsMain - plan.mainLength, 0) / 2

    for index in subviews.indices {
        let length = plan.mains[index]
        let center = axis == .horizontal
            ? CGPoint(x: cursor + length / 2, y: bounds.midY)
            : CGPoint(x: bounds.midX, y: cursor + length / 2)
        subviews[index].place(at: center, anchor: .center,
                              proposal: axis.proposal(main: length, cross: plan.crossProposals[index]))
        cursor += length + spacing
    }
}

/// The layout behind vstack()
struct UIVStackLayout: Layout {
    var spacing: CGFloat

    // Lets a spacer() stretch along the stack only, as it does in a VStack
    static var layoutProperties: LayoutProperties {
        var properties = LayoutProperties()
        properties.stackOrientation = .vertical
        return properties
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        linearStackSize(axis: .vertical, spacing: spacing, proposal: proposal, subviews: subviews)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        placeLinearStack(axis: .vertical, spacing: spacing, in: bounds, subviews: subviews)
    }
}

/// The layout behind hstack()
struct UIHStackLayout: Layout {
    var spacing: CGFloat

    // Lets a spacer() stretch along the stack only, as it does in an HStack
    static var layoutProperties: LayoutProperties {
        var properties = LayoutProperties()
        properties.stackOrientation = .horizontal
        return properties
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        linearStackSize(axis: .horizontal, spacing: spacing, proposal: proposal, subviews: subviews)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        placeLinearStack(axis: .horizontal, spacing: spacing, in: bounds, subviews: subviews)
    }
}

// MARK: - zstack

/// The layout behind zstack(), and around a window's content: children are layered, centred,
/// and a percentage is a share of the stack's whole width or height
struct UIZStackLayout: Layout {
    /// Take all the space offered, as the window's content does, rather than hugging the children
    var fillsProposal = false

    private func childProposal(_ fractions: UIFrameFractions, in proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(
            width: fractions.width.flatMap { fraction in proposal.width.map { share(fraction, of: $0) } } ?? proposal.width,
            height: fractions.height.flatMap { fraction in proposal.height.map { share(fraction, of: $0) } } ?? proposal.height
        )
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        var size = CGSize.zero
        var fillsWidth = fillsProposal
        var fillsHeight = fillsProposal
        for subview in subviews {
            let fractions = subview[UIFrameFractionsKey.self]
            let measured = subview.sizeThatFits(childProposal(fractions, in: proposal))
            size.width = max(size.width, shareSize(fractions.width, of: proposal.width, measured: measured.width))
            size.height = max(size.height, shareSize(fractions.height, of: proposal.height, measured: measured.height))
            fillsWidth = fillsWidth || fractions.width != nil
            fillsHeight = fillsHeight || fractions.height != nil
        }
        return CGSize(width: stackLength(size.width, proposed: proposal.width, fills: fillsWidth),
                      height: stackLength(size.height, proposed: proposal.height, fills: fillsHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        for subview in subviews {
            let fractions = subview[UIFrameFractionsKey.self]
            subview.place(at: center, anchor: .center,
                          proposal: childProposal(fractions, in: ProposedViewSize(bounds.size)))
        }
    }
}
