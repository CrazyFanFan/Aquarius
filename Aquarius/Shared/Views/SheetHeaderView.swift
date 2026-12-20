import SwiftUI

struct SheetHeaderView<Actions: View>: View {
    let title: LocalizedStringKey
    let onClose: () -> Void
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.headline)
            Spacer(minLength: 12)
            actions()
            Button("Close", action: onClose).keyboardShortcut(.cancelAction)
        }
        .controlSize(.small)
        .frame(minHeight: 40)
    }
}
