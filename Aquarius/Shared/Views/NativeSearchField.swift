import AppKit
import SwiftUI

/// System search appearance with optional navigation for in-document find operations.
struct NativeSearchField: NSViewRepresentable {
    @Environment(\.locale) private var locale
    @Binding var text: String
    var prompt: LocalizedStringResource = "Search"
    var onNavigate: ((Int) -> Void)?
    var focusRequest = 0

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onNavigate: onNavigate)
    }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField(string: text)
        field.usesSingleLineMode = true
        field.sendsSearchStringImmediately = true
        field.sendsWholeSearchString = false
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.searchChanged(_:))
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.text = $text
        context.coordinator.onNavigate = onNavigate
        var localizedPrompt = prompt
        localizedPrompt.locale = locale
        let placeholder = String(localized: localizedPrompt)
        field.placeholderString = placeholder
        field.setAccessibilityLabel(placeholder)
        if field.stringValue != text {
            field.stringValue = text
        }
        if context.coordinator.focusRequest != focusRequest {
            context.coordinator.focusRequest = focusRequest
            DispatchQueue.main.async { [weak field] in
                guard let field else {
                    return
                }
                field.window?.makeFirstResponder(field)
                field.selectText(nil)
            }
        }
    }

    @MainActor final class Coordinator: NSObject, NSSearchFieldDelegate {
        var text: Binding<String>
        var onNavigate: ((Int) -> Void)?
        var focusRequest = 0

        init(text: Binding<String>, onNavigate: ((Int) -> Void)?) {
            self.text = text
            self.onNavigate = onNavigate
        }

        @objc func searchChanged(_ sender: NSSearchField) {
            text.wrappedValue = sender.stringValue
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else {
                return
            }
            text.wrappedValue = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            let command = NSStringFromSelector(commandSelector)
            guard let onNavigate,
                  ["insertNewline:", "insertLineBreak:", "insertNewlineIgnoringFieldEditor:"].contains(command),
                  !textView.hasMarkedText() else {
                      return false
                  }
            guard !text.wrappedValue.isEmpty else {
                return true
            }
            let backwards = command == "insertLineBreak:" || NSApp.currentEvent?.modifierFlags.contains(.shift) == true
            onNavigate(backwards ? -1 : 1)
            return true
        }
    }
}
