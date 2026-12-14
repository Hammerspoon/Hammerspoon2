//
//  ChooserWindow.swift
//  Hammerspoon 2
//

import AppKit
import SwiftUI

/// An NSPanel subclass that hosts the ChooserView and behaves like a Spotlight panel:
/// floating, non-activating, keyboard-accepting, transparent background.
@MainActor
final class ChooserPanel: NSPanel {

    private var hostingView: NSHostingView<ChooserView>?

    init(
        screen: NSScreen?,
        width: CGFloat,
        viewModel: ChooserViewModel,
        queryBinding: Binding<String>,
        onSelect: @escaping (Int?) -> Void,
        onCommand: @escaping (ChooserCommand) -> Bool
    ) {
        self.onCommand = onCommand
        let s = screen ?? NSScreen.main ?? NSScreen.screens[0]
        let frame = ChooserPanel.initialFrame(on: s, width: width, height: viewModel.searchBarHeight)

        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.backgroundColor = .clear
        self.isOpaque = false
        // Let the window server draw the shadow from the panel's rendered alpha, so it
        // follows the rounded corners. A SwiftUI .shadow() can't extend past the
        // window's edges and gets clipped into visible squares at the corners (#259).
        self.hasShadow = true
        self.isFloatingPanel = true
        self.level = .floating
        self.hidesOnDeactivate = false
        self.isReleasedWhenClosed = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.animationBehavior = .utilityWindow

        let view = ChooserView(
            viewModel: viewModel,
            queryBinding: queryBinding,
            onSelect: onSelect,
            onCommand: onCommand
        )
        let hosting = NSHostingView(rootView: view)
        // Disable automatic window-resizing driven by SwiftUI content size.
        // A LazyVStack inside a ScrollView reports its full content height as the
        // fitting size, which would make the window expand to show every row.
        // We manage the window frame exclusively via setHeight(_:).
        hosting.sizingOptions = []
        self.contentView = hosting
        self.hostingView = hosting
    }

    override var canBecomeKey: Bool { isVisible }
    override var canBecomeMain: Bool { false }

    // MARK: - Keyboard

    /// Carries out keyboard commands; returns whether the chooser acted on the command.
    private let onCommand: (ChooserCommand) -> Bool

    /// The search field, once SwiftUI has put it in the panel.
    private(set) weak var searchField: ChooserSearchTextField?

    func searchFieldDidMoveToWindow(_ field: ChooserSearchTextField) {
        searchField = field
        initialFirstResponder = field
        if isVisible { focusSearchField() }
    }

    /// Give the search field keyboard focus, with its text selected, so typing replaces it.
    func focusSearchField() {
        // SwiftUI builds the panel's views lazily, at its first layout
        if searchField == nil { contentView?.layoutSubtreeIfNeeded() }
        guard let searchField else { return }
        if let editor = searchField.currentEditor(), firstResponder === editor {
            editor.selectAll(nil)
        } else {
            searchField.selectText(nil)
        }
    }

    /// Whether the search field is being edited, i.e. its field editor is the first responder.
    private var isEditingSearchField: Bool {
        guard let editor = searchField?.currentEditor() else { return false }
        return firstResponder === editor
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        // Keep the keyboard on the search field while the chooser is shown. Clicking or
        // scrolling the results would otherwise make the list first responder, and typing,
        // Return and the arrow keys would stop reaching the field.
        if isVisible, isEditingSearchField,
           let searchField, responder !== searchField, responder !== searchField.currentEditor() {
            return false
        }
        return super.makeFirstResponder(responder)
    }

    /// The key press the panel is dispatching, while it's doing so. Return with Cmd reaches
    /// the search field as `noop:`, which says nothing about which key was pressed.
    private(set) var keyDownBeingHandled: NSEvent?

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown else {
            super.sendEvent(event)
            return
        }
        let outer = keyDownBeingHandled
        keyDownBeingHandled = event
        defer { keyDownBeingHandled = outer }
        super.sendEvent(event)
    }

    /// The command a key equivalent stands for, if the panel should act on it rather than pass it on.
    func keyEquivalentCommand(for event: NSEvent) -> ChooserCommand? {
        // Key equivalents arrive before the input method sees the key, so leave them all alone
        // while it's composing: choosing a row now would throw away its uncommitted text
        guard event.type == .keyDown, searchField?.hasMarkedText != true else { return nil }
        return ChooserCommand(keyEquivalentKeyCode: event.keyCode, modifierFlags: event.modifierFlags)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let command = keyEquivalentCommand(for: event), onCommand(command) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        // Escape reaching the panel itself, rather than through the search field
        if !onCommand(.cancel) { super.cancelOperation(sender) }
    }

    /// Position: horizontally centered on the screen, 25 % down from the top.
    static func initialFrame(on screen: NSScreen, width: CGFloat, height: CGFloat) -> CGRect {
        let screenFrame = screen.visibleFrame
        // Whole points, as AppKit would otherwise round the window's position to the pixel grid
        // when placing it, so `frame` read before the first show() wouldn't match where it appears.
        let x = (screenFrame.midX - width / 2).rounded()
        let top = (screenFrame.maxY - screenFrame.height * 0.25).rounded()
        return CGRect(x: x, y: top - height, width: width, height: height)
    }

    /// Resize the window, keeping the top-left corner pinned.
    func setHeight(_ height: CGFloat, animated: Bool = false) {
        var frame = self.frame
        let deltaY = frame.height - height
        frame.origin.y += deltaY
        frame.size.height = height
        setFrame(frame, display: true, animate: animated)
        refreshShadow()
    }

    /// Recompute the window shadow after the panel's shape has changed.
    ///
    /// The window server caches the shadow it derives from the window's alpha, and
    /// SwiftUI only commits its new rendering at the end of the current run loop
    /// pass, so wait until then before asking for the shadow to be recomputed.
    func refreshShadow() {
        Task { @MainActor [weak self] in
            self?.invalidateShadow()
        }
    }
}
