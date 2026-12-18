//
//  ConsoleCompletionPopup.swift
//  Hammerspoon 2
//

import SwiftUI

/// The menu of Tab completions shown above the Console's input field while the user chooses one.
/// The input field keeps the keyboard focus, and passes the menu's keys on to the completion session.
struct ConsoleCompletionPopup: View {
    /// The most items shown at once; the rest scroll
    static let maxVisibleItems = 10
    private static let rowHeight: CGFloat = 20
    private static let inset: CGFloat = 4

    let menu: JSCompletionMenu
    /// Accepts the item at an index, e.g. because it was clicked
    let accept: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(menu.candidates.enumerated()), id: \.offset) { index, candidate in
                        row(candidate.completion, isHighlighted: index == menu.highlighted)
                            .id(index)
                            .contentShape(Rectangle())
                            .onTapGesture { accept(index) }
                    }
                }
                .padding(Self.inset)
            }
            .scrollIndicators(menu.candidates.count > Self.maxVisibleItems ? .automatic : .never)
            .frame(height: CGFloat(min(menu.candidates.count, Self.maxVisibleItems)) * Self.rowHeight + Self.inset * 2)
            .onChange(of: menu.highlighted, initial: true) { _, highlighted in
                proxy.scrollTo(highlighted)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .background(.regularMaterial, in: .rect(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Completions")
    }

    /// One completion, with the part already typed in bold.
    private func row(_ completion: String, isHighlighted: Bool) -> some View {
        let typed = Text(completion.prefix(menu.stem.count)).bold()
        let rest = Text(completion.dropFirst(menu.stem.count))
        return Text("\(typed)\(rest)")
            .font(.system(.body, design: .monospaced))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: Self.rowHeight, maxHeight: Self.rowHeight, alignment: .leading)
            .foregroundStyle(isHighlighted ? Color.white : Color.primary)
            .background(isHighlighted ? Color.accentColor : .clear, in: .rect(cornerRadius: 4))
            .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }
}
