import SwiftUI

/// Presentation metadata derived from the existing visible rows, without changing the tree.
struct NodeTreeGuide {
    enum Extent {
        case through
        case tee
        case elbow
    }

    let level: Int
    let extent: Extent
    var branchesToLeaf = false
}

struct NodeTreeRow: Identifiable {
    let node: TreeNode
    let guides: [NodeTreeGuide]

    // Keep the tree's existing row identity and expansion refresh behavior.
    var id: TreeNode.ViewIdentity { node.id }

    static func makeRows(nodes: [TreeNode], ignoresDepth: Bool, isImpactMode: Bool) -> [NodeTreeRow] {
        guard !ignoresDepth else {
            return nodes.map { NodeTreeRow(node: $0, guides: []) }
        }

        var followingDepths: Set<Int> = []
        var rows: [NodeTreeRow] = []
        rows.reserveCapacity(nodes.count)

        for node in nodes.reversed() {
            let depth = node.deep
            followingDepths = followingDepths.filter { $0 <= depth }
            var guides: [NodeTreeGuide] = []

            if depth > 0 {
                for ancestorDepth in 1..<depth where followingDepths.contains(ancestorDepth) {
                    guides.append(NodeTreeGuide(level: ancestorDepth - 1, extent: .through))
                }
                guides.append(NodeTreeGuide(
                    level: depth - 1,
                    extent: followingDepths.contains(depth) ? .tee : .elbow,
                    branchesToLeaf: !node.hasMore(isImpact: isImpactMode)
                ))
            }

            rows.append(NodeTreeRow(node: node, guides: guides))
            followingDepths.insert(depth)
        }

        return rows.reversed()
    }
}

struct NodeTreeGuides: View {
    nonisolated static let levelIndent: CGFloat = 22
    private static let indicatorCenter: CGFloat = 7

    let guides: [NodeTreeGuide]

    nonisolated static func contentInset(depth: Int, ignoresDepth: Bool) -> CGFloat {
        CGFloat(ignoresDepth ? min(depth, 1) : depth) * levelIndent
    }

    var body: some View {
        Canvas { context, size in
            let middle = size.height / 2

            for guide in guides {
                let x = CGFloat(guide.level) * Self.levelIndent + Self.indicatorCenter
                let branchEnd = CGFloat(guide.level + 1) * Self.levelIndent
                    + (guide.branchesToLeaf ? Self.levelIndent : 0) - 3
                var path = Path()
                path.move(to: CGPoint(x: x, y: 0))

                switch guide.extent {
                case .through, .tee:
                    path.addLine(to: CGPoint(x: x, y: size.height))
                case .elbow:
                    path.addLine(to: CGPoint(x: x, y: middle - 4))
                    path.addQuadCurve(
                        to: CGPoint(x: x + 4, y: middle),
                        control: CGPoint(x: x, y: middle)
                    )
                }

                if guide.extent != .through {
                    path.move(to: CGPoint(x: guide.extent == .elbow ? x + 4 : x, y: middle))
                    path.addLine(to: CGPoint(x: branchEnd, y: middle))
                }

                context.stroke(
                    path,
                    with: .color(Color.secondary.opacity(0.28)),
                    style: StrokeStyle(lineWidth: 1, lineCap: .round)
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
