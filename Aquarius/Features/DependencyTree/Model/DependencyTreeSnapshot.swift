import Foundation

struct NodeTreeGuide: Equatable, Sendable {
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
struct NodeTreeRow: Identifiable, Equatable, Sendable {
    let node: TreeNode
    let deep: Int
    let isExpanded: Bool
    let indices: Set<String.Index>?
    let count: Int
    let guides: [NodeTreeGuide]

    var id: ObjectIdentifier { node.id }

    init(node: TreeNode, isImpactMode: Bool, guides: [NodeTreeGuide] = []) {
        self.node = node
        deep = node.deep
        isExpanded = node.isExpanded
        indices = node.indices
        count = node.nextCount(isImpactMode)
        self.guides = guides
    }
}

struct NodeTreeSnapshot: Equatable, Sendable {
    let rows: [NodeTreeRow]
    let rootCount: Int

    init(nodes: [TreeNode] = [], isImpactMode: Bool = false) {
        var followingDepths: [Int] = []
        var rows: [NodeTreeRow] = []
        var rootCount = 0
        rows.reserveCapacity(nodes.count)

        for node in nodes.reversed() {
            let depth = node.deep
            if depth == 0 { rootCount += 1 }
            while let last = followingDepths.last, last > depth {
                followingDepths.removeLast()
            }

            var guides: [NodeTreeGuide] = []
            if depth > 0 {
                for ancestorDepth in followingDepths where ancestorDepth > 0 && ancestorDepth < depth {
                    guides.append(NodeTreeGuide(level: ancestorDepth - 1, extent: .through))
                }
                guides.append(NodeTreeGuide(
                    level: depth - 1,
                    extent: followingDepths.last == depth ? .tee : .elbow,
                    branchesToLeaf: !node.hasMore(isImpact: isImpactMode)
                ))
            }

            rows.append(NodeTreeRow(node: node, isImpactMode: isImpactMode, guides: guides))
            if followingDepths.last != depth { followingDepths.append(depth) }
        }

        self.rows = rows.reversed()
        self.rootCount = rootCount
    }
}
