//
//  NodeViewModifier.swift
//  Aquarius
//
//  Created by Crazy凡 on 2022/10/24.
//

import SwiftUI

struct NodeViewModifier: ViewModifier {
    let treeData: TreeData
    var node: TreeNode
    let onInspect: (TreeNode) -> Void
    let onShowRelation: (TreeNode) -> Void

    func body(content: Self.Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture {
                onInspect(node)
            }
            .accessibilityElement(children: .contain)
            .accessibilityAction {
                onInspect(node)
            }
            .contextMenu {
                menus(node.pod)
            }
            .frame(maxWidth: .infinity)
    }
}

private extension NodeViewModifier {
    /// Cell 右键菜单
    /// - Parameter pod: 当前点击的 Pod
    /// - Returns: 菜单Items
    @MainActor
    @inline(__always)
    func menus(_ pod: Pod) -> some View {
        typealias MenuItem = (name: String, type: TreeData.CopyingStrategy)

        let menus: [MenuItem] = [
            ("Copy Name", TreeData.CopyingStrategy.nameOnly),
            ("Copy Direct Dependencies", .children),
            ("Copy Dependency Tree", .recursive),
            ("Copy Deduplicated Dependencies", .pruneRecursive)
        ]

        return Group {
            Text("Copy Operations").font(.headline)

            ForEach(menus, id: \.name) { item in
                Button(LocalizedStringKey(item.name)) {
                    copy(with: pod, and: item.type)
                }
            }

            Divider()
            Text("View Information").font(.headline)
            Button("Show Podspec") {
                self.treeData.showPodspec(of: pod)
            }

            Divider()
            Text("Dependency Analysis").font(.headline)
            Button("Show Dependency Paths") {
                onShowRelation(node)
            }
        }
    }

    @MainActor
    func copy(with pod: Pod, and type: TreeData.CopyingStrategy) {
        treeData.cancelCurrentCopyTask(reportsCancellation: false)
        treeData.startCopyStatus(with: pod, and: type)
    }
}
