import Observation
import SwiftUI

@MainActor @Observable final class OperationFeedback {
    struct Notice: Identifiable {
        let id = UUID()
        let message: LocalizedStringResource
        let isError: Bool
    }

    var notice: Notice?

    func show(_ message: LocalizedStringResource, isError: Bool = false) {
        notice = Notice(message: message, isError: isError)
    }

    func copy(_ text: String) {
        if Pasteboard.write(text) { show("Copied") }
        else { show("Failed to copy text.", isError: true) }
    }
}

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

struct FeedbackOverlay: ViewModifier {
    let feedback: OperationFeedback

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let notice = feedback.notice {
                StatusToast(message: Text(notice.message), isError: notice.isError)
                    .padding(.top, 8)
                    .task(id: notice.id) {
                        do { try await Task.sleep(for: .seconds(notice.isError ? 4 : 2)) }
                        catch { return }
                        if feedback.notice?.id == notice.id { feedback.notice = nil }
                    }
            }
        }
    }
}

struct SearchFieldChrome<Content: View>: View {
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

struct RowHighlight: ViewModifier {
    let isSelected: Bool
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background(Color.accentColor.opacity(isSelected ? 0.14 : (isHovered ? 0.06 : 0)),
                        in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.accentColor.opacity(isSelected ? 0.2 : 0), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
    }
}

struct AuxiliaryPageHeader<Actions: View>: View {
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
