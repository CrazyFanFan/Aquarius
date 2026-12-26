import Foundation

/// Path order follows the original adjacency order; paths never repeat a node.
enum DependencyPathSearch {
    enum SearchError: Error {
        case explorationLimitReached(paths: [[String]])
    }

    private struct BreadthFrame {
        let node: String
        let parent: Int?
    }

    private struct DepthFrame {
        let node: Int
        var nextChild = 0
    }

    static func shortestPaths(from start: String, to end: String, graph: [String: [String]],
                              limit: Int, frameLimit: Int? = nil) throws -> (paths: [[String]], isLimited: Bool) {
        try Task.checkCancellation()
        precondition(limit > 0)
        var frames = [BreadthFrame(node: start, parent: nil)]
        var head = 0
        var result: [[String]] = []

        while head < frames.count {
            try Task.checkCancellation()
            let index = head
            let node = frames[index].node
            head += 1
            if node == end {
                var path: [String] = []
                var cursor: Int? = index
                while let position = cursor {
                    if path.count & 0xFF == 0 {
                        try Task.checkCancellation()
                    }
                    path.append(frames[position].node)
                    cursor = frames[position].parent
                }
                result.append(path.reversed())
                if result.count >= limit {
                    return (result, true)
                }
                continue
            }
            for (childIndex, child) in (graph[node] ?? []).enumerated() {
                if childIndex & 0xFF == 0 {
                    try Task.checkCancellation()
                }
                var cursor: Int? = index
                var repeatsNode = false
                var depth = 0
                while let position = cursor {
                    if depth & 0xFF == 0 {
                        try Task.checkCancellation()
                    }
                    if frames[position].node == child {
                        repeatsNode = true; break
                    }
                    cursor = frames[position].parent
                    depth += 1
                }
                if !repeatsNode {
                    if let frameLimit, frames.count >= frameLimit {
                        throw SearchError.explorationLimitReached(paths: result)
                    }
                    frames.append(BreadthFrame(node: child, parent: index))
                }
            }
        }
        return (result, false)
    }

    static func allPaths(from start: String, to end: String, graph: [String: [String]]) throws -> [[String]] {
        try Task.checkCancellation()
        if start == end {
            return [[start]]
        }

        // Resolve names once so branching only uses integer indices and a membership bitmap.
        var names: [String] = []
        var indices: [String: Int] = [:]
        func index(for name: String) -> Int {
            if let index = indices[name] {
                return index
            }
            let index = names.count
            names.append(name)
            indices[name] = index
            return index
        }
        let startIndex = index(for: start)
        let endIndex = index(for: end)
        for (node, children) in graph {
            try Task.checkCancellation()
            _ = index(for: node)
            for (offset, child) in children.enumerated() {
                if offset & 0xFF == 0 {
                    try Task.checkCancellation()
                }
                _ = index(for: child)
            }
        }
        var adjacency = Array(repeating: [Int](), count: names.count)
        for (node, children) in graph {
            try Task.checkCancellation()
            adjacency[indices[node]!] = try children.enumerated().map { offset, child in
                if offset & 0xFF == 0 {
                    try Task.checkCancellation()
                }
                return indices[child]!
            }
        }
        var result: [[String]] = []
        var path = [startIndex]
        var onPath = Array(repeating: false, count: names.count)
        onPath[startIndex] = true
        var stack = [DepthFrame(node: startIndex)]

        while let frame = stack.last {
            try Task.checkCancellation()
            if frame.node == endIndex {
                result.append(path.map { names[$0] })
            } else {
                let children = adjacency[frame.node]
                if frame.nextChild < children.count {
                    let child = children[frame.nextChild]
                    stack[stack.count - 1].nextChild += 1
                    if !onPath[child] {
                        onPath[child] = true
                        path.append(child)
                        stack.append(DepthFrame(node: child))
                    }
                    continue
                }
            }
            stack.removeLast()
            onPath[path.removeLast()] = false
        }
        return result
    }

    static func matchingIndices(in paths: [[String]], query: String) throws -> [Int] {
        try Task.checkCancellation()
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var indices: [Int] = []
        var matchesByName: [String: Bool] = [:]
        for (index, path) in paths.enumerated() {
            if index & 0xFF == 0 {
                try Task.checkCancellation()
            }
            let matches = query.isEmpty || path.contains { name in
                if let matches = matchesByName[name] {
                    return matches
                }
                let matches = name.lowercased().contains(query)
                matchesByName[name] = matches
                return matches
            }
            if matches {
                indices.append(index)
            }
        }
        try Task.checkCancellation()
        return indices
    }
}
