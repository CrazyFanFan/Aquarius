import Foundation

/// A sparse adjacency matrix. Rows reference columns; both axes use the same stable order.
struct DependencyMatrixLayout: Sendable {
    enum Order: String, CaseIterable, Sendable {
        case references, name
    }

    struct Cell: Equatable, Sendable {
        let row: Int
        let column: Int
        let isCycle: Bool
    }

    static let cellSize: CGFloat = 24
    static let padding: CGFloat = 12
    let order: Order
    let nodes: [Int]
    let positions: [Int]
    let cellsByRow: [[Cell]]
    let cellCount: Int
    let viewport: DependencyGraphLayout

    init(graph: DependencyGraphSnapshot, order: Order = .references) {
        self.order = order
        nodes = graph.nodes.indices.sorted { a, b in
            if order == .references, graph.incoming[a].count != graph.incoming[b].count {
                return graph.incoming[a].count > graph.incoming[b].count
            }
            return a < b // Snapshot indices are in canonical name order, independent of locale.
        }
        var positions = Array(repeating: 0, count: nodes.count)
        for (position, node) in nodes.enumerated() {
            positions[node] = position
        }
        self.positions = positions
        cellsByRow = nodes.enumerated().map { row, node in
            graph.outgoing[node].map { dependency in
                Cell(row: row, column: positions[dependency],
                     isCycle: graph.cycleGroupByNode[node] != nil &&
                         graph.cycleGroupByNode[node] == graph.cycleGroupByNode[dependency])
            }.sorted { $0.column < $1.column }
        }
        cellCount = cellsByRow.reduce(0) { $0 + $1.count }
        let extent = CGFloat(nodes.count) * Self.cellSize + 2 * Self.padding
        viewport = DependencyGraphLayout(centers: positions.map {
            let coordinate = Self.padding + (CGFloat($0) + 0.5) * Self.cellSize
            return CGPoint(x: coordinate, y: coordinate)
        }, size: CGSize(width: extent, height: extent))
    }

    func position(at coordinate: CGFloat) -> Int? {
        guard coordinate.isFinite, coordinate >= Self.padding,
              coordinate < Self.padding + CGFloat(nodes.count) * Self.cellSize else {
                  return nil
              }
        return Int((coordinate - Self.padding) / Self.cellSize)
    }

    func cell(at point: CGPoint) -> Cell? {
        guard let row = position(at: point.y), let column = position(at: point.x) else {
            return nil
        }
        return Cell(row: row, column: column, isCycle: cellsByRow[row].first { $0.column == column }?.isCycle ?? false)
    }

    func contains(row: Int, column: Int) -> Bool {
        cellsByRow[row].contains { $0.column == column }
    }

    func frame(row: Int, column: Int) -> CGRect {
        CGRect(x: Self.padding + CGFloat(column) * Self.cellSize,
               y: Self.padding + CGFloat(row) * Self.cellSize,
               width: Self.cellSize, height: Self.cellSize)
    }

    func visiblePositions(from lower: CGFloat, to upper: CGFloat) -> Range<Int> {
        guard lower.isFinite, upper.isFinite, upper > lower,
              upper > Self.padding, lower < viewport.size.width - Self.padding else {
                  return 0 ..< 0
              }
        let first = max(0, Int(floor((max(lower, Self.padding) - Self.padding) / Self.cellSize)))
        let last = min(nodes.count, Int(ceil((min(upper, viewport.size.width - Self.padding) - Self.padding) / Self.cellSize)))
        return first ..< max(first, last)
    }
}
