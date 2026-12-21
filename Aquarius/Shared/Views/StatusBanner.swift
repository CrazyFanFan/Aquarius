import SwiftUI

/// A persistent notice can carry full details and actions without becoming a toast.
struct StatusBanner<Actions: View>: View {
    let title: Text
    var message: Text? = nil
    var symbol = "info.circle"
    var tone: StatusTone = .information
    var onDismiss: (() -> Void)? = nil
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.callout)
                .foregroundStyle(tone.color)
                .frame(width: 18, height: 18)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                title.font(.callout.weight(.semibold))
                if let message {
                    message
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                actions().controlSize(.small)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Close")
                .accessibilityLabel("Close")
            }
        }
        .padding(12)
        .modifier(InformationPanelModifier(tone: tone))
    }
}

extension StatusBanner where Actions == EmptyView {
    init(title: Text, message: Text? = nil, symbol: String = "info.circle",
         tone: StatusTone = .information, onDismiss: (() -> Void)? = nil) {
        self.init(title: title, message: message, symbol: symbol, tone: tone,
                  onDismiss: onDismiss, actions: { EmptyView() })
    }
}
