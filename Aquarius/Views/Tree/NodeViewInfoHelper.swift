//
//  NodeViewInfoHelper.swift
//  Aquarius
//
//  Created by Crazy凡 on 2022/10/24.
//

import Foundation
import SwiftUI

enum NodeViewInfoHelper {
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
    private static func disclosureIndicator(_ node: TreeNode, isImpactMode: Bool) -> some View {
        let count = node.nextCount(isImpactMode)

        if count > 0 {
            Image(systemName: node.isExpanded ? "chevron.down" : "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(node.isExpanded ? Color.accentColor : Color.secondary)
                .frame(width: 14)
        } else {
            Color.clear.frame(width: 14)
        }
    }

    @ViewBuilder
    private static func countBadge(_ node: TreeNode, isImpactMode: Bool) -> some View {
        let count = node.nextCount(isImpactMode)

        if count > 0 {
            Text("\(count)")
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

    static func nameAndCount(_ node: TreeNode, isImpactMode: Bool, isIgnoreNodeDeep: Bool) -> some View {
        HStack(spacing: 8) {
            disclosureIndicator(node, isImpactMode: isImpactMode)
            name(node)
                .font(.system(size: 13, weight: node.deep == 0 ? .semibold : .regular))
                .lineLimit(1)
                .help(node.pod.name)
            countBadge(node, isImpactMode: isImpactMode)
            Spacer()
        }
        .padding(.leading, NodeTreeGuides.contentInset(depth: node.deep, ignoresDepth: isIgnoreNodeDeep))
    }

    static func version(_ node: TreeNode) -> some View {
        Text((node.pod.info?.name ?? ""))
            .font(.system(size: 11))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .help(node.pod.info?.name ?? "")
    }
}
