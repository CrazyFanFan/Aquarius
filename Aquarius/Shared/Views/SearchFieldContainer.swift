import SwiftUI

struct SearchFieldContainer<Content: View>: View {
    @Binding var text: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            content().frame(maxWidth: .infinity)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Clear Search")
                .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(minHeight: 32)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 6))
    }
}
