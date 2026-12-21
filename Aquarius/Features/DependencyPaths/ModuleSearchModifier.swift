import SwiftUI

struct ModuleSearchModifier: ViewModifier {
    @Binding var query: String
    @State private var isPresented = false
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        Group {
            if #available(macOS 15, *) {
                content
                    .searchable(text: $query, isPresented: $isPresented, placement: .toolbar, prompt: "Search Modules")
                    .searchFocused($isFocused)
            } else {
                content
                    .searchable(text: $query, isPresented: $isPresented, placement: .toolbar, prompt: "Search Modules")
            }
        }
        .background {
            // Keep Cmd-F local to this window without adding another visible search button.
            Button("Search Modules") {
                isPresented = true
                isFocused = true
            }
            .keyboardShortcut("f", modifiers: .command)
            .hidden()
            .accessibilityHidden(true)
        }
    }
}
