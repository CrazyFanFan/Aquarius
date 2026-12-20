import SwiftUI

struct RowHighlightModifier: ViewModifier {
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
