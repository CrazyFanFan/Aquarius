import SwiftUI

struct StatusToast: View {
    let message: Text
    var isError = false
    var symbol = "checkmark.circle"

    var body: some View {
        Label { message } icon: {
            Image(systemName: isError ? "exclamationmark.circle" : symbol)
                .foregroundStyle(isError ? Color.red : Color.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .allowsHitTesting(false)
    }
}
