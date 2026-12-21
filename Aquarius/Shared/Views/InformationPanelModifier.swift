import SwiftUI

enum StatusTone: Equatable {
    case neutral, information, warning, error

    var color: Color {
        switch self {
        case .neutral: .secondary
        case .information: .blue
        case .warning: .orange
        case .error: .red
        }
    }
}

/// Shared surface styling; each page keeps control of its content and padding.
struct InformationPanelModifier: ViewModifier {
    var tone: StatusTone = .neutral

    func body(content: Content) -> some View {
        content
            .background(
                tone == .neutral ? Color(nsColor: .controlBackgroundColor) : tone.color.opacity(0.06),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(tone.color.opacity(0.14), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}
