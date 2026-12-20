//
//  NodeView.swift
//  Aquarius
//
//  Created by Crazy凡 on 2020/1/5.
//  Copyright © 2020 Crazy凡. All rights reserved.
//

import SwiftUI

struct NodeView: View {
    @ObservedObject var settings: AppSettings

    var node: TreeNode
    var isImpactMode: Bool
    var guides: [NodeTreeGuide] = []

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 16) {
            NodeViewInfoHelper.nameAndCount(
                node,
                isImpactMode: isImpactMode,
                isIgnoreNodeDeep: settings.isIgnoreNodeDeep
            )
            if let version = node.pod.info?.name, !version.isEmpty {
                NodeViewInfoHelper.version(node)
            }
        }
        .frame(minHeight: 32)
        .background {
            NodeTreeGuides(guides: guides)
        }
        .padding(.horizontal, 10)
        .background {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.accentColor.opacity(isHovered ? 0.08 : 0))
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}

#Preview {
    NodeView(settings: .shared, node: TreeNode(deep: 0, pod: Pod(podValue: "test")), isImpactMode: .random())
}
