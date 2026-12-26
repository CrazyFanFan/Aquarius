import Foundation

struct DependencyTreeGuide: Equatable, Sendable {
    enum Extent: Equatable, Sendable {
        case through
        case tee
        case elbow
    }

    let level: Int
    let extent: Extent
    var branchesToLeaf = false
}

/// Values that can change independently of a node's identity must participate in row diffing.
struct DependencyTreeRow: Identifiable, Equatable, Sendable {
    let node: TreeNode
    let depth: Int
    let isExpanded: Bool
    let matchIndices: Set<String.Index>?
    let relatedModuleCount: Int
    let guides: [DependencyTreeGuide]

    var id: ObjectIdentifier { node.id }

    init(node: TreeNode, isShowingDependents: Bool, guides: [DependencyTreeGuide] = []) {
        self.node = node
        depth = node.depth
        isExpanded = node.isExpanded
        matchIndices = node.matchIndices
        relatedModuleCount = node.relatedModuleCount(isShowingDependents)
        self.guides = guides
    }
}

struct DependencyTreeSnapshot: Equatable, Sendable {
    let rows: [DependencyTreeRow]
    let rootCount: Int

    init(nodes: [TreeNode] = [], isShowingDependents: Bool = false) {
        var followingDepths: [Int] = []
        var rows: [DependencyTreeRow] = []
        var rootCount = 0
        rows.reserveCapacity(nodes.count)

        for node in nodes.reversed() {
            let depth = node.depth
            if depth == 0 {
                rootCount += 1
            }
            while let last = followingDepths.last, last > depth {
                followingDepths.removeLast()
            }

            var guides: [DependencyTreeGuide] = []
            if depth > 0 {
                for ancestorDepth in followingDepths where ancestorDepth > 0 && ancestorDepth < depth {
                    guides.append(DependencyTreeGuide(level: ancestorDepth - 1, extent: .through))
                }
                guides.append(DependencyTreeGuide(
                    level: depth - 1,
                    extent: followingDepths.last == depth ? .tee : .elbow,
                    branchesToLeaf: !node.hasRelatedModules(isShowingDependents: isShowingDependents)
                ))
            }

            rows.append(DependencyTreeRow(node: node, isShowingDependents: isShowingDependents, guides: guides))
            if followingDepths.last != depth {
                followingDepths.append(depth)
            }
        }

        self.rows = rows.reversed()
        self.rootCount = rootCount
    }
}
