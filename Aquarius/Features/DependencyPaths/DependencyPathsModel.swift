//
//  DependencyPathsModel.swift
//  Aquarius
//
//  Created by Crazy凡 on 2024/10/27.
//

import Combine
import Foundation
import Observation
import SwiftUI

enum DependencyPathGroup: String, Hashable {
    case all = "All Modules"
    case dependencies = "Dependent Modules"
    case dependents = "Requiring Modules"
}

struct DependencyPathSummary: Hashable {
    let nodeCount: Int
    let edgeCount: Int
    let shortestDepth: Int
    let subgraph: DependencySubgraph
}

struct DependencySubgraph: Hashable {
    let levels: [[String]]
    let edges: [DependencyEdge]
}

struct DependencyEdge: Hashable {
    let from: String
    let to: String
}

@MainActor @Observable final class DependencyPathsModel {
    nonisolated static let maxPathCount = 20

    @ObservationIgnored private(set) var startPod: Pod
    private(set) var selectedPod: Pod?
    private(set) var isLoadingPaths: Bool = false
    private(set) var isPathSearchLimited: Bool = false
    private(set) var loadsAllPaths: Bool = false
    private(set) var summary: DependencyPathSummary?
    private(set) var paths: [[String]] = []

    @ObservationIgnored private(set) var pods: [Pod]
    @ObservationIgnored private(set) var relatedPodGroups: [(DependencyPathGroup, [Pod])]?
    @ObservationIgnored private(set) var podsByName: [String: Pod]
    @ObservationIgnored private(set) var dependenciesByName: [String: [String]]

    private(set) var candidateGroups: [(group: DependencyPathGroup, [(pod: Pod, indices: Set<String.Index>?)])] = []
    private(set) var searchSuggestions: [(pod: Pod, indices: Set<String.Index>?)] = []

    @ObservationIgnored var searchQuery = "" {
        didSet {
            guard searchQuery != oldValue else { return }

            let value = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

            if searchQuery != value {
                searchQuery = value
            }

            refreshCandidates()
            loadSearchSuggestions()
        }
    }

    @ObservationIgnored var showsRelatedModulesOnly = true {
        didSet {
            guard showsRelatedModulesOnly != oldValue else { return }

            refreshCandidates()
            loadSearchSuggestions()
        }
    }

    @ObservationIgnored private var pathLoadTask: Task<Void, Never>?
    @ObservationIgnored private var pathRequestID: UUID?
    @ObservationIgnored private var selectedGroup: DependencyPathGroup?
    @ObservationIgnored private var selectedCacheKey: SelectionCacheKey?
    @ObservationIgnored private var selectedResultCache: [Bool: PathLoadResult] = [:]

    private struct SelectionCacheKey: Hashable {
        let group: DependencyPathGroup
        let podName: String
    }

    private struct PathLoadResult: Hashable {
        let summary: DependencyPathSummary?
        let paths: [[String]]
        let isLimited: Bool
    }

    actor PathCache {
        private var cache: [String: [[String]]] = [:]
        private var continuations: [String: [UUID: CheckedContinuation<[[String]], Error>]] = [:]

        func cache(_ paths: [[String]], for node: String) {
            cache[node] = paths

            if let continuations = continuations.removeValue(forKey: node) {
                for continuation in continuations.values {
                    continuation.resume(returning: paths)
                }
            }
        }

        func fail(_ error: Error, for node: String) {
            if let continuations = continuations.removeValue(forKey: node) {
                for continuation in continuations.values {
                    continuation.resume(throwing: error)
                }
            }
        }

        func pathsOrWait(for node: String) async throws -> [[String]]? {
            if let paths = cache[node] {
                return paths
            }
            if continuations[node] != nil {
                return try await wait(for: node)
            }
            continuations[node] = [:]
            return nil
        }

        private func cancelContinuation(_ id: UUID, for node: String) {
            if let continuation = continuations[node]?.removeValue(forKey: id) {
                continuation.resume(throwing: CancellationError())
            }

            if continuations[node]?.isEmpty == true {
                continuations.removeValue(forKey: node)
            }
        }

        private func wait(for node: String) async throws -> [[String]] {
            let id = UUID()

            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    if continuations[node] != nil {
                        continuations[node]?[id] = continuation
                    } else {
                        continuations[node] = [id: continuation]
                    }
                }
            } onCancel: {
                Task {
                    await self.cancelContinuation(id, for: node)
                }
            }
        }
    }

    struct StackFrame {
        let currentNode: String
        let path: [String]
    }

    init(startPod: Pod, pods: [Pod], podsByName: [String: Pod]) {
        self.startPod = startPod
        self.pods = pods
        self.podsByName = podsByName
        dependenciesByName = podsByName.reduce(into: [:]) { partialResult, pair in
            partialResult[pair.key] = pair.value.dependencies
        }

        refreshCandidates()
    }

    @inline(__always)
    nonisolated static func summarizeRelation(
        from startName: String,
        to endName: String,
        graph: [String: [String]]
    ) throws -> DependencyPathSummary? {
        try Task.checkCancellation()

        let reverseGraph = graph.reduce(into: [String: [String]]()) { partialResult, item in
            for nextNode in item.value {
                partialResult[nextNode, default: []].append(item.key)
            }
        }
        let reachableFromStart = try reachableNodes(from: startName, graph: graph)
        let canReachEnd = try reachableNodes(from: endName, graph: reverseGraph)
        let relationNodes = reachableFromStart.intersection(canReachEnd)

        guard relationNodes.contains(startName), relationNodes.contains(endName) else {
            return nil
        }

        guard let shortestDepth = try shortestDepth(from: startName, to: endName, graph: graph) else {
            return nil
        }

        let subgraph = try makeSubgraph(from: startName, relationNodes: relationNodes, graph: graph)

        return DependencyPathSummary(
            nodeCount: relationNodes.count,
            edgeCount: subgraph.edges.count,
            shortestDepth: shortestDepth,
            subgraph: subgraph
        )
    }

    @inline(__always)
    nonisolated static func makeSubgraph(
        from startName: String,
        relationNodes: Set<String>,
        graph: [String: [String]]
    ) throws -> DependencySubgraph {
        var edges: [DependencyEdge] = []
        for node in relationNodes.sorted() {
            for nextNode in graph[node] ?? [] where relationNodes.contains(nextNode) {
                edges.append(DependencyEdge(from: node, to: nextNode))
            }
        }

        var depths = [startName: 0]
        var queue = [startName]
        var head = 0

        while head < queue.count {
            try Task.checkCancellation()

            let node = queue[head]
            head += 1
            guard let depth = depths[node] else { continue }

            for nextNode in graph[node] ?? [] where relationNodes.contains(nextNode) {
                if depths[nextNode] == nil {
                    depths[nextNode] = depth + 1
                    queue.append(nextNode)
                }
            }
        }

        let maxDepth = depths.values.max() ?? 0
        let levels = (0 ... maxDepth).map { depth in
            depths
                .filter { $0.value == depth }
                .map(\.key)
                .sorted()
        }

        return DependencySubgraph(levels: levels, edges: edges)
    }

    @inline(__always)
    nonisolated static func reachableNodes(from startName: String, graph: [String: [String]]) throws -> Set<String> {
        var result = Set([startName])
        var queue = [startName]
        var head = 0

        while head < queue.count {
            try Task.checkCancellation()

            let node = queue[head]
            head += 1

            for nextNode in graph[node] ?? [] {
                if result.insert(nextNode).inserted {
                    queue.append(nextNode)
                }
            }
        }

        return result
    }

    @inline(__always)
    nonisolated static func shortestDepth(
        from startName: String,
        to endName: String,
        graph: [String: [String]]
    ) throws -> Int? {
        var visited = Set([startName])
        var queue = [(node: startName, depth: 0)]
        var head = 0

        while head < queue.count {
            try Task.checkCancellation()

            let item = queue[head]
            head += 1

            if item.node == endName {
                return item.depth
            }

            for nextNode in graph[item.node] ?? [] {
                if visited.insert(nextNode).inserted {
                    queue.append((node: nextNode, depth: item.depth + 1))
                }
            }
        }

        return nil
    }

    @inline(__always)
    nonisolated static func findPaths(
        from startName: String,
        to endName: String,
        graph: [String: [String]]
    ) throws -> (paths: [[String]], isLimited: Bool) {
        try Task.checkCancellation()

        var result: [[String]] = []
        var queue: [[String]] = [[startName]]
        var head = 0

        while head < queue.count {
            try Task.checkCancellation()

            let path = queue[head]
            head += 1
            guard let node = path.last else { continue }

            if node == endName {
                result.append(path)
                if result.count >= maxPathCount {
                    return (result, true)
                }
                continue
            }

            for nextNode in graph[node] ?? [] {
                if !path.contains(nextNode) {
                    queue.append(path + [nextNode])
                }
            }
        }

        return (result, false)
    }

    @inline(__always)
    nonisolated static func findAllPaths(
        from startName: String,
        to endName: String,
        graph: [String: [String]]
    ) async throws -> [[String]] {
        try await findAllPaths(from: startName, to: endName, graph: graph, pathCache: PathCache())
    }

    nonisolated static func findAllPaths(
        from startName: String,
        to endName: String,
        graph: [String: [String]],
        pathCache: PathCache
    ) async throws -> [[String]] {
        try Task.checkCancellation()

        var result: [[String]] = []
        var stack = [StackFrame(currentNode: startName, path: [startName])]

        while !stack.isEmpty {
            try Task.checkCancellation()

            let frame = stack.removeLast()
            let currentNode = frame.currentNode
            let path = frame.path

            if currentNode == endName {
                result.append(path)
                continue
            }

            if let cachedPaths = try await pathCache.pathsOrWait(for: currentNode) {
                if !cachedPaths.isEmpty {
                    result.append(contentsOf: cachedPaths.map { path + $0 })
                }
                continue
            }

            guard let nextNodes = graph[currentNode], !nextNodes.isEmpty else {
                await pathCache.cache([], for: currentNode)
                continue
            }

            do {
                let currentResult = try await withThrowingTaskGroup(of: (Int, [[String]]).self) { taskGroup in
                    for (index, nextNode) in nextNodes.enumerated() {
                        taskGroup.addTask {
                            let paths = try await findAllPaths(from: nextNode, to: endName, graph: graph, pathCache: pathCache)
                            return (index, paths)
                        }
                    }

                    var pathsByChildIndex: [Int: [[String]]] = [:]

                    for try await (index, paths) in taskGroup {
                        pathsByChildIndex[index] = paths
                    }

                    return pathsByChildIndex.sorted { $0.key < $1.key }.flatMap(\.value)
                }

                result += currentResult.map { path + $0 }
                await pathCache.cache(currentResult, for: currentNode)
            } catch {
                await pathCache.fail(error, for: currentNode)
                throw error
            }
        }

        return result
    }

    func select(_ group: DependencyPathGroup, _ pod: Pod) {
        guard pod.name != startPod.name, pod != selectedPod else { return }
        loadsAllPaths = false
        loadPaths(group: group, pod: pod, loadsAllPaths: false, clearsExistingResult: true)
    }

    func setLoadsAllPaths(_ value: Bool) {
        guard value != loadsAllPaths else { return }
        loadsAllPaths = value

        guard let selectedPod, let selectedGroup else { return }

        loadPaths(group: selectedGroup, pod: selectedPod, loadsAllPaths: value, clearsExistingResult: false)
    }

    private func loadPaths(
        group: DependencyPathGroup,
        pod: Pod,
        loadsAllPaths: Bool,
        clearsExistingResult: Bool
    ) {
        isLoadingPaths = true

        pathLoadTask?.cancel()
        selectedPod = pod
        selectedGroup = group
        let cacheKey = SelectionCacheKey(group: group, podName: pod.name)
        if selectedCacheKey != cacheKey {
            selectedCacheKey = cacheKey
            selectedResultCache = [:]
        }
        if let cachedResult = selectedResultCache[loadsAllPaths] {
            summary = cachedResult.summary
            paths = cachedResult.paths
            isPathSearchLimited = cachedResult.isLimited
            isLoadingPaths = false
            pathLoadTask = nil
            pathRequestID = nil
            return
        }
        if clearsExistingResult {
            paths = []
            summary = nil
            isPathSearchLimited = false
        }
        let token = UUID()
        pathRequestID = token
        let startName = startPod.name
        let endName = pod.name
        let graph = dependenciesByName
        pathLoadTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                var result: (paths: [[String]], isLimited: Bool) = ([], false)
                var summary: DependencyPathSummary?
                switch group {
                case .all:
                    summary = try Self.summarizeRelation(from: startName, to: endName, graph: graph)
                    if summary != nil {
                        result = try await Self.findPaths(from: startName, to: endName, graph: graph, loadsAllPaths: loadsAllPaths)
                    }
                    if result.paths.isEmpty {
                        try Task.checkCancellation()
                        summary = try Self.summarizeRelation(from: endName, to: startName, graph: graph)
                        if summary != nil {
                            result = try await Self.findPaths(from: endName, to: startName, graph: graph, loadsAllPaths: loadsAllPaths)
                        }
                    }
                case .dependencies:
                    summary = try Self.summarizeRelation(from: startName, to: endName, graph: graph)
                    if summary != nil {
                        result = try await Self.findPaths(from: startName, to: endName, graph: graph, loadsAllPaths: loadsAllPaths)
                    }
                case .dependents:
                    summary = try Self.summarizeRelation(from: endName, to: startName, graph: graph)
                    if summary != nil {
                        result = try await Self.findPaths(from: endName, to: startName, graph: graph, loadsAllPaths: loadsAllPaths)
                    }
                }

                try Task.checkCancellation()
                await MainActor.run {
                    guard let self, self.pathRequestID == token, !Task.isCancelled else { return }
                    self.summary = summary
                    self.paths = result.paths
                    self.isPathSearchLimited = result.isLimited
                    self.selectedResultCache[loadsAllPaths] = PathLoadResult(
                        summary: summary,
                        paths: result.paths,
                        isLimited: result.isLimited
                    )
                    self.isLoadingPaths = false
                    self.pathLoadTask = nil
                    self.pathRequestID = nil
                }
            } catch is CancellationError {
                await MainActor.run {
                    guard let self, self.pathRequestID == token else { return }
                    self.isLoadingPaths = false
                    self.pathLoadTask = nil
                    self.pathRequestID = nil
                }
            } catch {
                await MainActor.run {
                    guard let self, self.pathRequestID == token, !Task.isCancelled else { return }
                    self.summary = nil
                    self.paths = []
                    self.isPathSearchLimited = false
                    self.isLoadingPaths = false
                    self.pathLoadTask = nil
                    self.pathRequestID = nil
                }
            }
        }
    }

    func cancel() {
        pathLoadTask?.cancel()
        pathLoadTask = nil
        pathRequestID = nil
        isLoadingPaths = false
        isPathSearchLimited = false
        summary = nil
        selectedResultCache = [:]
        selectedCacheKey = nil
    }

    @inline(__always)
    private nonisolated static func findPaths(
        from startName: String,
        to endName: String,
        graph: [String: [String]],
        loadsAllPaths: Bool
    ) async throws -> (paths: [[String]], isLimited: Bool) {
        if loadsAllPaths {
            let paths = try await findAllPaths(from: startName, to: endName, graph: graph)
            return (paths, false)
        }

        return try findPaths(from: startName, to: endName, graph: graph)
    }
}

private extension DependencyPathsModel {
    /// filter pod with searchQuery
    func refreshCandidates() {
        var candidatePods: [(DependencyPathGroup, [Pod])]
        if showsRelatedModulesOnly {
            if let relatedPodGroups {
                candidatePods = relatedPodGroups
            } else {
                func collectRelatedPods(startPod: Pod, keyPath: KeyPath<Pod, [String]>) -> [Pod] {
                    var result = Set(arrayLiteral: startPod)
                    var frontier = [startPod]

                    while !frontier.isEmpty {
                        let nextNames = Set(frontier.flatMap { $0[keyPath: keyPath] })
                            .subtracting(result.map(\.name))

                        if nextNames.isEmpty {
                            break
                        } else {
                            frontier = nextNames.compactMap { podsByName[$0] }
                            result.formUnion(frontier)
                        }
                    }

                    return result.sorted(by: { $0.name < $1.name })
                }

                candidatePods = [
                    (.dependencies, collectRelatedPods(startPod: startPod, keyPath: \.dependencies)),
                    (.dependents, collectRelatedPods(startPod: startPod, keyPath: \.dependents))
                ]
                relatedPodGroups = candidatePods
            }
        } else {
            candidatePods = [(.all, pods)]
        }

        if searchQuery.isEmpty {
            candidateGroups = candidatePods.map { group, pods in
                (group, pods.compactMap { pod -> (Pod, Set<String.Index>?)? in
                    guard pod.name != startPod.name else { return nil }
                    return (pod, nil)
                })
            }
        } else {
            let lowercasedQuery = searchQuery.lowercased()
            candidateGroups = candidatePods.compactMap { group, pods in
                (group, pods.compactMap { pod in
                    guard pod.name != startPod.name else { return nil }
                    return pod.lowercasedName.fuzzyMatch(lowercasedQuery).map { (pod, $0) }
                })
            }
        }

        for group in candidateGroups {
            for pair in group.1 {
                if pair.0.name == searchQuery {
                    select(group.group, pair.pod)
                    return
                }
            }
        }
    }

    func loadSearchSuggestions() {
        guard !searchQuery.isEmpty else {
            searchSuggestions = []
            return
        }

        let lowercasedQuery = searchQuery.lowercased()
        let searchSuggestions = candidateGroups.map(\.1)
            .flatMap { $0 }
            .compactMap {
                if let indices = $0.0.lowercasedName.fuzzyMatch(lowercasedQuery) {
                    ($0.0, indices)
                } else {
                    nil
                }
            }

        if searchSuggestions.count <= 10 {
            self.searchSuggestions = searchSuggestions
        } else {
            self.searchSuggestions = []
        }
    }
}
