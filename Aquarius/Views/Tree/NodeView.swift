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

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 16) {
            NodeViewInfoHelper.nameAndCount(
                row,
                isIgnoreNodeDeep: ignoresDepth
            )
            if let version = row.node.pod.info?.name, !version.isEmpty {
                NodeViewInfoHelper.version(row.node)
            }
        }
        .frame(minHeight: 32)
        .background {
            NodeTreeGuides(guides: ignoresDepth ? [] : row.guides)
        }
        .padding(.horizontal, 10)
        .background {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.accentColor.opacity(isHovered ? 0.08 : 0))
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    nonisolated static func == (lhs: NodeView, rhs: NodeView) -> Bool {
        lhs.row == rhs.row && lhs.ignoresDepth == rhs.ignoresDepth
    }
}

#Preview {
    NodeView(row: .init(node: TreeNode(deep: 0, pod: Pod(podValue: "test")), isImpactMode: false), ignoresDepth: false)
}
