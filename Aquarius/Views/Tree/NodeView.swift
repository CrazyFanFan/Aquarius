//
//  NodeView.swift
//  Aquarius
//
//  Created by Crazy凡 on 2020/1/5.
//  Copyright © 2020 Crazy凡. All rights reserved.
//

import SwiftUI

struct NodeView: View, Equatable {
    let row: NodeTreeRow
    let ignoresDepth: Bool
    var isSelected = false
    var onExpand: () -> Void = {}

    @State private var isHovered = false

    var body: some View {
        NodeViewInfoHelper.nameAndCount(
            row,
            isIgnoreNodeDeep: ignoresDepth,
            onExpand: onExpand
        )
        .frame(minHeight: 32)
        .background {
            NodeTreeGuides(guides: ignoresDepth ? [] : row.guides)
        }
        .padding(.horizontal, 10)
        .background {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.accentColor.opacity(isSelected ? 0.14 : (isHovered ? 0.06 : 0)))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Color.accentColor.opacity(isSelected ? 0.2 : 0), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    nonisolated static func == (lhs: NodeView, rhs: NodeView) -> Bool {
        lhs.row == rhs.row && lhs.ignoresDepth == rhs.ignoresDepth && lhs.isSelected == rhs.isSelected
    }
}

#Preview {
    NodeView(row: .init(node: TreeNode(deep: 0, pod: Pod(podValue: "test")), isImpactMode: false), ignoresDepth: false)
}
