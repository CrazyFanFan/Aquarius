//
//  NodeViewInfoHelper.swift
//  Aquarius
//
//  Created by Crazy凡 on 2022/10/24.
//

import Foundation
import SwiftUI

@MainActor enum NodeViewInfoHelper {
    private static func highlight(string: String, indices: Set<String.Index>?) -> some View {
        guard let indices, !indices.isEmpty else { return Text(string) }

        var result = Text("")
        var buffer = ""
        buffer.reserveCapacity(string.count)

        var isHighlighted: Bool? = nil
        var appendedAny = false

        for index in string.indices {
            let current = indices.contains(index)
            if let prev = isHighlighted, prev != current {
                if appendedAny {
                    result = result + (prev ? Text(buffer).bold().foregroundColor(.main) : Text(buffer))
                } else {
                    result = prev ? Text(buffer).bold().foregroundColor(.main) : Text(buffer)
                    appendedAny = true
                }
                buffer.removeAll(keepingCapacity: true)
            }

            buffer.append(string[index])
            isHighlighted = current
        }

        if let last = isHighlighted, !buffer.isEmpty {
            if appendedAny {
                result = result + (last ? Text(buffer).bold().foregroundColor(.main) : Text(buffer))
            } else {
                result = last ? Text(buffer).bold().foregroundColor(.main) : Text(buffer)
            }
        }

        return result
    }

    @ViewBuilder
    private static func disclosureIndicator(_ row: NodeTreeRow, onExpand: @escaping () -> Void) -> some View {
        if row.count > 0 {
            NodeDisclosureButton(isExpanded: row.isExpanded, name: row.node.pod.name, onExpand: onExpand)
        } else {
            Color.clear.frame(width: NodeTreeGuides.disclosureWidth, height: NodeTreeGuides.rowHeight)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private static func countBadge(_ row: NodeTreeRow) -> some View {
        if row.count > 0 {
            NodeTag(value: "\(row.count)", role: .count)
        }
    }

    @inline(__always)
    static func name(_ node: TreeNode) -> some View {
        highlight(string: node.pod.name, indices: node.indices)
    }

    @inline(__always)
    static func name(_ node: (pod: Pod, indices: Set<String.Index>?)) -> some View {
        highlight(string: node.pod.name, indices: node.indices)
    }

    static func nameAndCount(_ row: NodeTreeRow, isIgnoreNodeDeep: Bool, onExpand: @escaping () -> Void = {}) -> some View {
        HStack(spacing: NodeTreeGuides.contentSpacing) {
            disclosureIndicator(row, onExpand: onExpand)
            highlight(string: row.node.pod.name, indices: row.indices)
                .font(.system(size: 13, weight: row.deep == 0 ? .semibold : .regular))
                .lineLimit(1)
                .help(row.node.pod.name)
                .layoutPriority(1)
            versionTag(row.node.pod.info?.version)
            countBadge(row)
            Spacer(minLength: 0)
        }
        .padding(.leading, NodeTreeGuides.contentInset(depth: row.deep, ignoresDepth: isIgnoreNodeDeep))
    }

    @ViewBuilder
    static func versionTag(_ version: String?) -> some View {
        if let version, !version.isEmpty {
            NodeTag(
                value: version.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: "()"))),
                role: .version
            )
            .help(version)
        }
    }
}

private struct NodeDisclosureButton: View {
    let isExpanded: Bool
    let name: String
    let onExpand: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onExpand) {
            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isExpanded ? Color.accentColor : Color.secondary)
                .frame(width: NodeTreeGuides.disclosureWidth, height: NodeTreeGuides.rowHeight)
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

private struct NodeTag: View {
    enum Role { case count, version }

    @Environment(\.colorScheme) private var colorScheme
    let value: String
    let role: Role

    var body: some View {
        Text(value)
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(foreground)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background((role == .count ? Color.blue : Color.teal).opacity(0.1), in: Capsule())
    }

    private var foreground: Color {
        switch (role, colorScheme) {
        case (.count, .light): Color(red: 0.22, green: 0.39, blue: 0.65)
        case (.count, _): Color(red: 0.52, green: 0.69, blue: 0.91)
        case (.version, .light): Color(red: 0.14, green: 0.43, blue: 0.46)
        case (.version, _): Color(red: 0.48, green: 0.77, blue: 0.8)
        }
    }
}
