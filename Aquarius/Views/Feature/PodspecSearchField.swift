import AppKit
import SwiftUI

/// Handle Return in the native field editor, keeping focus in the search field.
struct PodspecSearchField: NSViewRepresentable {
    @Binding var text: String
    let onNavigate: (Int) -> Void
    var focusRequest = 0

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onNavigate: onNavigate)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.placeholderString = String(localized: "Search")
        field.setAccessibilityLabel(String(localized: "Search"))
        field.usesSingleLineMode = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.text = $text
        context.coordinator.onNavigate = onNavigate
        if field.stringValue != text { field.stringValue = text }
        if context.coordinator.focusRequest != focusRequest {
            context.coordinator.focusRequest = focusRequest
            DispatchQueue.main.async { [weak field] in
                guard let field else { return }
                field.window?.makeFirstResponder(field)
                field.selectText(nil)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        var onNavigate: (Int) -> Void
        var focusRequest = 0

        init(text: Binding<String>, onNavigate: @escaping (Int) -> Void) {
            self.text = text
            self.onNavigate = onNavigate
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            text.wrappedValue = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            let command = NSStringFromSelector(commandSelector)
            guard ["insertNewline:", "insertLineBreak:", "insertNewlineIgnoringFieldEditor:"].contains(command),
                  !textView.hasMarkedText() else { return false }
            guard !text.wrappedValue.isEmpty else { return true }
            let backwards = command == "insertLineBreak:" || NSApp.currentEvent?.modifierFlags.contains(.shift) == true
            onNavigate(backwards ? -1 : 1)
            return true
        }
    }
}
