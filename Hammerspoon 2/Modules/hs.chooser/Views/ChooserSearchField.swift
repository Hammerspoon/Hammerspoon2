//
//  ChooserSearchField.swift
//  Hammerspoon 2
//

import AppKit
import SwiftUI

/// The chooser's search field: a plain `NSTextField` whose delegate turns the field editor's
/// text-system commands into `ChooserCommand`s.
///
/// A SwiftUI `TextField` offers no way to see those commands, and catching the keys before
/// the field editor does (as a local event monitor did) takes them away from input methods
/// that are composing text (#616). Here the input method always gets the key first, and the
/// chooser only sees what it passes on.
struct ChooserSearchField: NSViewRepresentable {
    /// The committed query. Text an input method is still composing isn't part of it.
    @Binding var text: String
    var placeholder: String
    var placeholderColor: Color?
    var textColor: Color?
    var fontSize: CGFloat
    /// Called with each command the field editor doesn't handle itself; returns whether the
    /// chooser acted on it. Commands it didn't act on keep their usual meaning in the field.
    var onCommand: (ChooserCommand) -> Bool

    func makeNSView(context: Context) -> ChooserSearchTextField {
        let field = ChooserSearchTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.setAccessibilityRole(.textField)
        return field
    }

    func updateNSView(_ field: ChooserSearchTextField, context: Context) {
        context.coordinator.parent = self

        let font = NSFont.systemFont(ofSize: fontSize)
        if field.font != font { field.font = font }
        field.textColor = textColor.map { NSColor($0) } ?? .labelColor
        field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
            .font: font,
            .foregroundColor: placeholderColor.map { NSColor($0) } ?? .secondaryLabelColor
        ])
        field.setAccessibilityPlaceholderValue(placeholder)

        // Replacing the text would throw away an input method's composition, and the caret
        // with it, so leave the field alone while it has one; the query catches up when
        // the composition is committed.
        if !field.hasMarkedText, field.stringValue != text {
            field.stringValue = text
        }
    }

    /// Select the whole query, unless it's already selected, in which case put the caret at its end.
    static func toggleQuerySelection(in textView: NSTextView) {
        let length = (textView.string as NSString).length
        let everything = NSRange(location: 0, length: length)
        let selection = textView.selectedRange()
        textView.setSelectedRange(selection == everything ? NSRange(location: length, length: 0) : everything)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: ChooserSearchField

        init(parent: ChooserSearchField) {
            self.parent = parent
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? ChooserSearchTextField else { return }
            // While an input method is composing, the field's text includes its uncommitted
            // (marked) text, e.g. the kana for "nihongo" before it's converted to 日本語.
            // That isn't a query yet: wait for the input method to commit it.
            guard !field.hasMarkedText else { return }
            if parent.text != field.stringValue {
                parent.text = field.stringValue
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
                // There's nowhere for Tab to move the focus to, so it toggles between the whole
                // query being selected (typing replaces it) and the caret at its end (typing adds to it)
                ChooserSearchField.toggleQuerySelection(in: textView)
                return true
            default:
                let keyCode = unsafe (control.window as? ChooserPanel)?.keyDownBeingHandled?.keyCode
                guard let command = ChooserCommand(selector: commandSelector, keyCode: keyCode) else { return false }
                return parent.onCommand(command)
            }
        }
    }
}

/// The `NSTextField` behind `ChooserSearchField`. It registers itself with the
/// `ChooserPanel` it's in, which keeps keyboard focus on it while the chooser is shown.
final class ChooserSearchTextField: NSTextField {
    /// Whether an input method has uncommitted (marked) text in the field.
    var hasMarkedText: Bool {
        (currentEditor() as? NSTextView)?.hasMarkedText() ?? false
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        unsafe (window as? ChooserPanel)?.searchFieldDidMoveToWindow(self)
    }
}
