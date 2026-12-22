import Foundation

struct DependencyPathSummary: Hashable, Sendable {
    let nodeCount: Int
    let edgeCount: Int
    let shortestDepth: Int
    let subgraph: DependencySubgraph
}

struct DependencySubgraph: Hashable, Sendable {
    let levels: [[String]]
    let edges: [DependencyEdge]
}

struct DependencyEdge: Hashable, Sendable {
    let from: String
    let to: String
}

/// Immutable graph data. Selection and viewport changes never rebuild the graph.
final class DependencyGraphSnapshot: Identifiable, Equatable, Sendable {
    struct Node: Identifiable, Sendable {
        var id: String { name }
        let name: String
    }

    struct Edge: Sendable {
        let from: Int
        let to: Int
    }

    let id = UUID()
    let nodes: [Node]
    let edges: [Edge]
    let incoming: [[Int]]
    let outgoing: [[Int]]
    let cycleGroups: [[Int]]
    let cycleGroupByNode: [Int?]
    let startIndex: Int
    let endIndex: Int
    let mostReferencedIndex: Int
    private let indices: [String: Int]

    static func == (lhs: DependencyGraphSnapshot, rhs: DependencyGraphSnapshot) -> Bool { lhs === rhs }

    init(subgraph: DependencySubgraph, from start: String, to end: String) throws {
        try Task.checkCancellation()
        var names = Set(subgraph.levels.flatMap { $0 })
        names.insert(start)
        names.insert(end)
        for edge in subgraph.edges {
            names.insert(edge.from); names.insert(edge.to)
        }
        nodes = names.sorted().map(Node.init(name:))
        indices = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($0.element.name, $0.offset) })
        startIndex = indices[start]!
        endIndex = indices[end]!
        var parsedEdges: [Edge] = []
        var predecessors = Array(repeating: Set<Int>(), count: nodes.count)
        var successors = Array(repeating: Set<Int>(), count: nodes.count)
        for (offset, edge) in subgraph.edges.enumerated() {
            if offset & 0xFF == 0 {
                try Task.checkCancellation()
            }
            let from = indices[edge.from]!, to = indices[edge.to]!
            parsedEdges.append(Edge(from: from, to: to))
            predecessors[to].insert(from)
            successors[from].insert(to)
        }
        edges = parsedEdges
        let incomingNodes = predecessors.map { $0.sorted() }
        let outgoingNodes = successors.map { $0.sorted() }
        incoming = incomingNodes
        outgoing = outgoingNodes
        mostReferencedIndex = incomingNodes.indices.max {
            incomingNodes[$0].count == incomingNodes[$1].count ? $0 > $1 : incomingNodes[$0].count < incomingNodes[$1].count
        }!
        cycleGroups = try Self.findCycles(outgoing: outgoingNodes, incoming: incomingNodes)
        var membership = [Int?](repeating: nil, count: nodes.count)
        for (group, members) in cycleGroups.enumerated() {
            for node in members {
                membership[node] = group
            }
        }
        cycleGroupByNode = membership
    }

    func index(named name: String) -> Int? { indices[name] }

    func matchingNodes(_ query: String) -> [Int] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else {
            return []
        }
        return nodes.indices.filter { nodes[$0].name.lowercased().contains(key) }
    }

    func neighborhood(of index: Int) -> Set<Int> {
        Set(incoming[index] + outgoing[index] + [index])
    }

    func relationshipText() -> String {
        edges.map { "\(nodes[$0.from].name) → \(nodes[$0.to].name)" }.joined(separator: "\n")
    }

    func moduleNamesText() -> String { nodes.map(\.name).joined(separator: "\n") }

    func adjacencyByName() -> [String: [String]] {
        var graph: [String: [String]] = [:]
        for edge in edges {
            graph[nodes[edge.from].name, default: []].append(nodes[edge.to].name)
        }
        return graph
    }

    private static func findCycles(outgoing: [[Int]], incoming: [[Int]]) throws -> [[Int]] {
        var visited = Array(repeating: false, count: outgoing.count)
        var order: [Int] = []
        for root in outgoing.indices where !visited[root] {
            var stack = [(node: root, nextChild: 0)]
            visited[root] = true
            while let frame = stack.last {
                try Task.checkCancellation()
                if frame.nextChild < outgoing[frame.node].count {
                    let child = outgoing[frame.node][frame.nextChild]
                    stack[stack.count - 1].nextChild += 1
                    if !visited[child] {
                        visited[child] = true; stack.append((child, 0))
                    }
                } else {
                    order.append(frame.node); stack.removeLast()
                }
            }
        }
        visited = Array(repeating: false, count: outgoing.count)
        var groups: [[Int]] = []
        for root in order.reversed() where !visited[root] {
            var members: [Int] = []
            var stack = [root]
            visited[root] = true
            while let node = stack.popLast() {
                try Task.checkCancellation()
                members.append(node)
                for parent in incoming[node] where !visited[parent] {
                    visited[parent] = true
                    stack.append(parent)
                }
            }
            if members.count > 1 || outgoing[root].contains(root) {
                groups.append(members.sorted())
            }
        }
        return groups.sorted { $0[0] < $1[0] }
    }
}
