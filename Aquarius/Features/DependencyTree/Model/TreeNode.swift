//
//  TreeNode.swift
//  Aquarius
//
//  Created by Crazy凡 on 2020/1/5.
//  Copyright © 2020 Crazy凡. All rights reserved.
//

import Foundation

final class TreeNode: NSObject {
    let pod: Pod
    var dependencies: [TreeNode]?
    var dependents: [TreeNode]?

    var depth: Int
    var isExpanded: Bool = false

    var matchIndices: Set<String.Index>?

    init(depth: Int, pod: Pod, dependencies: [TreeNode]? = nil, dependents: [TreeNode]? = nil) {
        self.depth = depth
        self.pod = pod
        self.dependencies = dependencies
        self.dependents = dependents
    }

    func copy(atDepth depth: Int, isShowingDependents: Bool) -> TreeNode {
        TreeNode(
            depth: depth,
            pod: pod,
            dependencies: isShowingDependents ? nil : dependencies?.map { $0.copy(atDepth: depth + 1, isShowingDependents: isShowingDependents) },
            dependents: isShowingDependents ? dependents?.map { $0.copy(atDepth: depth + 1, isShowingDependents: isShowingDependents) } : nil
        )
    }

    @inline(__always)
    func relatedModuleCount(_ isShowingDependents: Bool) -> Int {
        isShowingDependents ? pod.dependents.count : pod.dependencies.count
    }

    func hasRelatedModules(isShowingDependents: Bool) -> Bool {
        relatedModuleCount(isShowingDependents) != 0
    }
}

extension TreeNode: Identifiable {
    var id: ObjectIdentifier { ObjectIdentifier(self) }
}

extension TreeNode: @unchecked Sendable {}
