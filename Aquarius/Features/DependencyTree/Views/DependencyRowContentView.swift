import SwiftUI

struct DependencyRowContentView: View {
    let row: DependencyTreeRow
    let ignoresDepth: Bool
    var onToggleExpansion: () -> Void = {}

    var body: some View {
        HStack(spacing: DependencyTreeGuidesView.contentSpacing) {
            if row.relatedModuleCount > 0 {
                DependencyDisclosureButtonView(
                    isExpanded: row.isExpanded, name: row.node.pod.name,
                    onToggleExpansion: onToggleExpansion
                )
            } else {
                Color.clear
                    .frame(width: DependencyTreeGuidesView.disclosureWidth, height: DependencyTreeGuidesView.rowHeight)
                    .accessibilityHidden(true)
            }

            ModuleNameView(name: row.node.pod.name, matchIndices: row.matchIndices)
                .font(.system(size: 13, weight: row.depth == 0 ? .semibold : .regular))
                .lineLimit(1)
                .help(row.node.pod.name)
                .layoutPriority(1)

            VersionBadgeView(version: row.node.pod.versionInfo?.version)

            if row.relatedModuleCount > 0 {
                ModuleBadgeView(value: "\(row.relatedModuleCount)", role: .count)
            }

            Spacer(minLength: 0)
        }
        .padding(.leading, DependencyTreeGuidesView.contentInset(depth: row.depth, ignoresDepth: ignoresDepth))
    }
}

private struct DependencyDisclosureButtonView: View {
    let isExpanded: Bool
    let name: String
    let onToggleExpansion: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onToggleExpansion) {
            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isExpanded ? Color.accentColor : Color.secondary)
                .frame(width: DependencyTreeGuidesView.disclosureWidth, height: DependencyTreeGuidesView.rowHeight)
                .background(Color.primary.opacity(isHovered ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(isExpanded ? Text("Collapse Module") : Text("Expand Module"))
        .accessibilityLabel(isExpanded ? Text("Collapse Module") : Text("Expand Module"))
        .accessibilityValue(Text(name))
    }
}
