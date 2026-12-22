import Foundation

/// Shortest-distance layers with bounded rows per column. Every module and edge remains present.
enum DependencyLayeredLayout {
    static let rowsPerColumn = 28

    static func make(for graph: DependencyGraphSnapshot) throws -> DependencyGraphLayout {
        try Task.checkCancellation()
        var depths = Array(repeating: -1, count: graph.nodes.count)
        depths[graph.startIndex] = 0
        var queue = [graph.startIndex], head = 0
        while head < queue.count {
            try Task.checkCancellation()
            let node = queue[head]
            head += 1
            for next in graph.outgoing[node] where depths[next] == -1 {
                depths[next] = depths[node] + 1
                queue.append(next)
            }
        }

        struct Group {
            let role: DependencyGraphLayout.Band.Role
            var nodes: [Int]
            let firstColumn: Int
            let columnCount: Int
        }
        let maxDepth = max(0, depths.max() ?? 0)
        var levels = Array(repeating: [Int](), count: maxDepth + 1)
        var other: [Int] = []
        for node in graph.nodes.indices where node != graph.startIndex && node != graph.endIndex {
            if depths[node] >= 0 {
                levels[depths[node]].append(node)
            } else {
                other.append(node)
            }
        }
        var groups: [Group] = [], columns = 0
        func append(_ nodes: [Int], role: DependencyGraphLayout.Band.Role) {
            guard !nodes.isEmpty else {
                return
            }
            let count = (nodes.count + rowsPerColumn - 1) / rowsPerColumn
            groups.append(Group(role: role, nodes: nodes, firstColumn: columns, columnCount: count))
            columns += count
        }
        append([graph.startIndex], role: .start)
        for (depth, nodes) in levels.enumerated() {
            append(nodes, role: .layer(depth))
        }
        append(other, role: .other)
        if graph.endIndex != graph.startIndex {
            append([graph.endIndex], role: .target)
        }

        let rows = min(rowsPerColumn, groups.map(\.nodes.count).max() ?? 1)
        let strideX: CGFloat = 246, strideY: CGFloat = 60, top: CGFloat = 84
        let size = CGSize(width: 96 + DependencyGraphLayout.nodeSize.width + CGFloat(columns - 1) * strideX,
                          height: top + CGFloat(rows) * strideY + 64)
        var centers = Array(repeating: CGPoint.zero, count: graph.nodes.count)
        func place(_ group: Group) {
            for (offset, node) in group.nodes.enumerated() {
                let column = offset / rowsPerColumn, row = offset % rowsPerColumn
                let countInColumn = min(rowsPerColumn, group.nodes.count - column * rowsPerColumn)
                centers[node] = CGPoint(x: 140 + CGFloat(group.firstColumn + column) * strideX,
                                        y: top + CGFloat(rows - countInColumn) * strideY / 2 + (CGFloat(row) + 0.5) * strideY)
            }
        }
        for group in groups {
            place(group)
        }

        // A few stable barycenter sweeps reduce crossings without enumerating paths or using pairwise forces.
        for sweep in 0 ..< 4 {
            let indices = sweep.isMultiple(of: 2) ? Array(groups.indices) : Array(groups.indices.reversed())
            for index in indices where groups[index].nodes.count > 1 {
                try Task.checkCancellation()
                var scores: [(node: Int, y: CGFloat)] = []
                scores.reserveCapacity(groups[index].nodes.count)
                for node in groups[index].nodes {
                    let neighbors = sweep.isMultiple(of: 2) ? graph.incoming[node] : graph.outgoing[node]
                    var total: CGFloat = 0, count = 0
                    for neighbor in neighbors where depths[neighbor] != depths[node] {
                        total += centers[neighbor].y
                        count += 1
                    }
                    let y = count == 0 ? centers[node].y : total / CGFloat(count)
                    scores.append((node, y))
                }
                scores.sort { a, b in a.y == b.y ? a.node < b.node : a.y < b.y }
                groups[index].nodes = scores.map(\.node)
                place(groups[index])
            }
        }
        let bands = groups.map {
            DependencyGraphLayout.Band(role: $0.role, count: $0.nodes.count,
                                       x: 36 + CGFloat($0.firstColumn) * strideX, width: CGFloat($0.columnCount) * strideX - 28)
        }
        return DependencyGraphLayout(centers: centers, size: size, bands: bands)
    }
}
