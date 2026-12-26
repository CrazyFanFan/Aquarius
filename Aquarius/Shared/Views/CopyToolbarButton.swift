import SwiftUI

/// A consistent copy affordance with a short visible scope and a complete tooltip.
struct CopyToolbarButton: View {
    let title: LocalizedStringKey
    let help: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "doc.on.doc")
        }
        .labelStyle(.titleAndIcon)
        .controlSize(.small)
        .help(Text(help))
        .accessibilityLabel(Text(help))
    }
}
