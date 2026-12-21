//
//  DependencyRowActionsModifier.swift
//  Aquarius
//
//  Created by Crazy凡 on 2022/10/24.
//

import SwiftUI

struct DependencyRowActionsModifier: ViewModifier {
    @Environment(ToolWindowStore.self) private var toolWindows
    @Environment(\.openWindow) private var openWindow
    let treeModel: DependencyTreeModel
    var node: TreeNode
    let onInspect: (TreeNode) -> Void
    let onShowDependencyPaths: (TreeNode) -> Void

    func body(content: Self.Content) -> some View {
        content
            .contentShape(Rectangle())
            .accessibilityElement(children: .contain)
            .accessibilityAction {
                onInspect(node)
            }
            .contextMenu {
                contextMenuItems(for: node.pod)
            }
            .frame(maxWidth: .infinity)
    }
}

private extension DependencyRowActionsModifier {
    /// Cell 右键菜单
    /// - Parameter pod: 当前点击的 Pod
    /// - Returns: 菜单Items
    @MainActor
    @inline(__always)
    func contextMenuItems(for pod: Pod) -> some View {
        return Group {
            Text("Copy Operations").font(.headline)

            ForEach(DependencyCopyAction.allCases) { action in
                Button(action.title(isShowingDependents: treeModel.isShowingDependents)) {
                    copy(of: pod, strategy: action.strategy)
                }
            }

            Divider()
            Text("View Information").font(.headline)
            Button("Show Podspec") {
                toolWindows.showPodspec(for: pod, in: treeModel)
                openWindow(id: ToolWindowID.podspec)
            }

            Divider()
            Text("Dependency Analysis").font(.headline)
            Button("Show Dependency Paths") {
                onShowDependencyPaths(node)
            }
        }
    }

    @MainActor
    func copy(of pod: Pod, strategy: DependencyTreeModel.CopyStrategy) {
        treeModel.cancelCopy(reportsCancellation: false)
        treeModel.startCopy(of: pod, strategy: strategy)
    }
}
