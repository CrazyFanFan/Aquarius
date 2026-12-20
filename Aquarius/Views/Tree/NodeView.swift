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
    var onInspect: () -> Void = {}
    var onExpand: () -> Void = {}

    private static let horizontalPadding: CGFloat = 10

    var body: some View {
        NodeViewInfoHelper.nameAndCount(
            row,
            isIgnoreNodeDeep: ignoresDepth,
            onExpand: onExpand
        )
        .frame(minHeight: NodeTreeGuides.rowHeight)
        .background {
            NodeTreeGuides(guides: ignoresDepth ? [] : row.guides)
        }
        .padding(.horizontal, Self.horizontalPadding)
        .modifier(RowHighlight(isSelected: isSelected))
        .contentShape(Rectangle())
        .help(row.count > 0 ? Text("Click to inspect; double-click to expand or collapse.") : Text("Select a Module"))
        .simultaneousGesture(SpatialTapGesture().onEnded { value in
            guard !isDisclosureHit(value.location) else { return }
            onInspect()
        })
        .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { value in
            guard !isDisclosureHit(value.location) else { return }
            onInspect()
            if row.count > 0 { onExpand() }
        })
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func isDisclosureHit(_ point: CGPoint) -> Bool {
        guard row.count > 0 else { return false }
        let start = Self.horizontalPadding + NodeTreeGuides.contentInset(depth: row.deep, ignoresDepth: ignoresDepth)
        return point.x >= start && point.x < start + NodeTreeGuides.disclosureWidth
    }

    nonisolated static func == (lhs: NodeView, rhs: NodeView) -> Bool {
        lhs.row == rhs.row && lhs.ignoresDepth == rhs.ignoresDepth && lhs.isSelected == rhs.isSelected
    }
}

#Preview {
    NodeView(row: .init(node: TreeNode(deep: 0, pod: Pod(podValue: "test")), isImpactMode: false), ignoresDepth: false)
}
