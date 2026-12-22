import Foundation

/// A deterministic layout computed once in a cancellable background task.
struct DependencyGraphLayout: Sendable {
    struct Band: Equatable, Sendable {
        enum Role: Equatable, Sendable { case start, layer(Int), other, target }
        let role: Role
        let count: Int
        let x: CGFloat
        let width: CGFloat
    }

    static let nodeSize = CGSize(width: 184, height: 40)
    let id = UUID()
    let centers: [CGPoint]
    let size: CGSize
    let bands: [Band]

    init(centers: [CGPoint], size: CGSize, bands: [Band] = []) {
        self.centers = centers
        self.size = size
        self.bands = bands
    }

    func frame(at index: Int) -> CGRect {
        CGRect(x: centers[index].x - Self.nodeSize.width / 2,
               y: centers[index].y - Self.nodeSize.height / 2,
               width: Self.nodeSize.width, height: Self.nodeSize.height)
    }

    static func make(for graph: DependencyGraphSnapshot) throws -> Self {
        try Task.checkCancellation()
        let count = graph.nodes.count
        let columns = max(8, Int(ceil(sqrt(Double(count) * 0.62))))
        let rows = max(10, Int(ceil(Double(count) / Double(columns))) + 4)
        let size = CGSize(width: CGFloat(columns) * 218 + 160, height: CGFloat(rows) * 68 + 160)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        var points = graph.nodes.indices.map { index -> CGPoint in
            let angle = Double(index) * 2.399963229728653
            let radius = sqrt((Double(index) + 0.5) / Double(count)) * 0.43
            return CGPoint(x: center.x + cos(angle) * radius * size.width,
                           y: center.y + sin(angle) * radius * size.height)
        }
        let hub = graph.mostReferencedIndex
        points[graph.startIndex] = CGPoint(x: 150, y: center.y)
        points[graph.endIndex] = CGPoint(x: size.width - 150, y: center.y)
        points[hub] = center
        let pinned = Set([graph.startIndex, graph.endIndex, hub])
        // Larger graphs use the same bounded grid placement without a quadratic force pass.
        if count <= 400 {
            for iteration in 0 ..< 100 {
                try Task.checkCancellation()
                var changes = Array(repeating: CGPoint.zero, count: count)
                for a in points.indices {
                    if a & 0x1F == 0 {
                        try Task.checkCancellation()
                    }
                    for b in 0 ..< a {
                        let dx = points[a].x - points[b].x, dy = points[a].y - points[b].y
                        let distance = max(dx * dx + dy * dy, 16)
                        let force = 8000 / distance
                        changes[a].x += dx * force; changes[a].y += dy * force
                        changes[b].x -= dx * force; changes[b].y -= dy * force
                    }
                }
                for edge in graph.edges {
                    let dx = points[edge.to].x - points[edge.from].x
                    let dy = points[edge.to].y - points[edge.from].y
                    let force = min(0.035, hypot(dx, dy) / 40000)
                    changes[edge.from].x += dx * force; changes[edge.from].y += dy * force
                    changes[edge.to].x -= dx * force; changes[edge.to].y -= dy * force
                }
                let step = 22 * (1 - Double(iteration) / 100) + 2
                for i in points.indices where !pinned.contains(i) {
                    let magnitude = max(hypot(changes[i].x, changes[i].y), 0.001)
                    let scale = min(step, magnitude) / magnitude
                    points[i].x = min(size.width - 130, max(130, points[i].x + changes[i].x * scale))
                    points[i].y = min(size.height - 100, max(100, points[i].y + changes[i].y * scale))
                }
            }
        }
        // Nearest free grid cells keep every label readable, even in a dense hub.
        var occupied = Set<Int>()
        var result = Array(repeating: CGPoint.zero, count: count)
        let priority = [hub] + graph.nodes.indices.filter { $0 != hub }.sorted {
            let left = graph.incoming[$0].count + graph.outgoing[$0].count
            let right = graph.incoming[$1].count + graph.outgoing[$1].count
            return left == right ? $0 < $1 : left > right
        }
        for index in priority {
            try Task.checkCancellation()
            let preferredColumn = min(columns - 1, max(0, Int((points[index].x - 160) / 218)))
            let preferredRow = min(rows - 1, max(0, Int((points[index].y - 100) / 68)))
            var chosen: Int?
            for radius in 0 ... max(columns, rows) {
                for row in max(0, preferredRow - radius) ... min(rows - 1, preferredRow + radius) {
                    for col in max(0, preferredColumn - radius) ... min(columns - 1, preferredColumn + radius) {
                        if max(abs(row - preferredRow), abs(col - preferredColumn)) != radius {
                            continue
                        }
                        let cell = row * columns + col
                        if !occupied.contains(cell) {
                            chosen = cell; break
                        }
                    }
                    if chosen != nil {
                        break
                    }
                }
                if chosen != nil {
                    break
                }
            }
            let cell = chosen!
            occupied.insert(cell)
            result[index] = CGPoint(x: 160 + CGFloat(cell % columns) * 218,
                                    y: 100 + CGFloat(cell / columns) * 68)
        }
        return Self(centers: result, size: size)
    }
}
