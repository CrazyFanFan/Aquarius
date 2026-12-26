//
//  DependencyTreeRowView.swift
//  Aquarius
//
//  Created by Crazy凡 on 2020/1/5.
//  Copyright © 2020 Crazy凡. All rights reserved.
//

import SwiftUI

struct DependencyTreeRowView: View, Equatable {
    let row: DependencyTreeRow
    let ignoresDepth: Bool
    var isSelected = false
    var onInspect: () -> Void = {}

    var onToggleExpansion: () -> Void = {}

    private static let horizontalPadding: CGFloat = 10

    var body: some View {
        DependencyRowContentView(
            row: row,
            ignoresDepth: ignoresDepth,
            onToggleExpansion: onToggleExpansion
        )
        .frame(minHeight: DependencyTreeGuidesView.rowHeight)
        .background {
            DependencyTreeGuidesView(guides: ignoresDepth ? [] : row.guides)
        }
        .padding(.horizontal, Self.horizontalPadding)
        .modifier(RowHighlightModifier(isSelected: isSelected))
        .contentShape(Rectangle())
        .help(row.relatedModuleCount > 0 ? Text("Click to inspect; double-click to expand or collapse.") : Text("Select a Module"))
        .simultaneousGesture(SpatialTapGesture().onEnded { value in
            guard !isDisclosureHit(value.location) else {
                return
            }
            onInspect()
        })
        .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { value in
            guard !isDisclosureHit(value.location) else {
                return
            }
            onInspect()
            if row.relatedModuleCount > 0 {
                onToggleExpansion()
            }
        })
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func isDisclosureHit(_ point: CGPoint) -> Bool {
        guard row.relatedModuleCount > 0 else {
            return false
        }
        let start = Self.horizontalPadding + DependencyTreeGuidesView.contentInset(depth: row.depth, ignoresDepth: ignoresDepth)
        return point.x >= start && point.x < start + DependencyTreeGuidesView.disclosureWidth
    }

    nonisolated static func == (lhs: DependencyTreeRowView, rhs: DependencyTreeRowView) -> Bool {
        lhs.row == rhs.row && lhs.ignoresDepth == rhs.ignoresDepth && lhs.isSelected == rhs.isSelected
    }
}

#Preview {
    DependencyTreeRowView(row: .init(node: TreeNode(depth: 0, pod: Pod(podValue: "test")), isShowingDependents: false), ignoresDepth: false)
}
