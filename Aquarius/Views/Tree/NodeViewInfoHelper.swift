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
            Button(action: onExpand) {
                Image(systemName: row.isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(row.isExpanded ? Color.accentColor : Color.secondary)
                    .frame(width: 14, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.isExpanded ? Text("Collapse Module") : Text("Expand Module"))
            .accessibilityValue(Text(row.node.pod.name))
        } else {
            Color.clear.frame(width: 14)
        }
    }

    @ViewBuilder
    private static func countBadge(_ row: NodeTreeRow) -> some View {
        if row.count > 0 {
            Text("\(row.count)")
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .fixedSize()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background {
                    Capsule().fill(Color.primary.opacity(0.06))
                }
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
        HStack(spacing: 6) {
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
            Text(version.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: "()"))))
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.045), in: Capsule())
                .help(version)
        }
    }
}
