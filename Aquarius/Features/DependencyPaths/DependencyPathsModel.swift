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

@MainActor @Observable final class DependencyPathsModel {
    nonisolated static let maxPathCount = 20

    @ObservationIgnored private(set) var startPod: Pod
    private(set) var selectedPod: Pod?
    private(set) var isLoadingPaths: Bool = false
    private(set) var isPathSearchLimited: Bool = false
    private(set) var isLoadingRelation = false
    private(set) var graphSnapshot: DependencyGraphSnapshot?
    private(set) var didReachPathWorkLimit = false
    private(set) var summary: DependencyPathSummary?
    private(set) var pathsRevision = 0
    private(set) var paths: [[String]] = [] {
        didSet { pathsRevision += 1 }
    }

    @ObservationIgnored private(set) var pods: [Pod]
    @ObservationIgnored private(set) var relatedPodGroups: [(DependencyPathGroup, [Pod])]?
    @ObservationIgnored private(set) var podsByName: [String: Pod]
    @ObservationIgnored private(set) var dependenciesByName: [String: [String]]

    private(set) var candidateGroups: [(group: DependencyPathGroup, [(pod: Pod, indices: Set<String.Index>?)])] = []
    private(set) var searchSuggestions: [(pod: Pod, indices: Set<String.Index>?)] = []

    @ObservationIgnored var searchQuery = "" {
        didSet {
            guard searchQuery != oldValue else {
                return
            }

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
            guard showsRelatedModulesOnly != oldValue else {
                return
            }

            refreshCandidates()
            loadSearchSuggestions()
        }
    }

    @ObservationIgnored private var relationLoadTask: Task<Void, Never>?
    @ObservationIgnored private var pathLoadTask: Task<Void, Never>?
    @ObservationIgnored private var relationRequestID: UUID?
    @ObservationIgnored private var pathRequestID: UUID?
    @ObservationIgnored private var hasLoadedPathPreview = false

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

        guard relationNodes.contains(startName), relationNodes.contains(endName), let shortestDepth = try shortestDepth(from: startName, to: endName, graph: graph) else {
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
            guard let depth = depths[node] else {
                continue
            }

            for nextNode in graph[node] ?? [] where relationNodes.contains(nextNode) {
                if depths[nextNode] == nil {
                    depths[nextNode] = depth + 1
                    queue.append(nextNode)
                }
            }
        }

        let maxDepth = depths.values.max() ?? 0
        var levels = Array(repeating: [String](), count: maxDepth + 1)
        for (node, depth) in depths {
            levels[depth].append(node)
        }
        for depth in levels.indices {
            levels[depth].sort()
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

    nonisolated static func findPaths(
        from startName: String, to endName: String, graph: [String: [String]]
    ) throws -> (paths: [[String]], isLimited: Bool) {
        try DependencyPathSearch.shortestPaths(from: startName, to: endName, graph: graph, limit: maxPathCount)
    }

    func select(_ group: DependencyPathGroup, _ pod: Pod) {
        guard pod.name != startPod.name, pod != selectedPod else {
            return
        }
        cancel()
        selectedPod = pod
        isLoadingRelation = true
        let token = UUID()
        relationRequestID = token
        let origin = startPod.name, destination = pod.name, graph = dependenciesByName
        relationLoadTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                var from = group == .dependents ? destination : origin
                var to = group == .dependents ? origin : destination
                var summary = try Self.summarizeRelation(from: from, to: to, graph: graph)
                if group == .all, summary == nil {
                    swap(&from, &to)
                    summary = try Self.summarizeRelation(from: from, to: to, graph: graph)
                }
                let snapshot = try summary.map {
                    try DependencyGraphSnapshot(subgraph: $0.subgraph, from: from, to: to)
                }
                try Task.checkCancellation()
                await MainActor.run {
                    guard let self, self.relationRequestID == token, !Task.isCancelled else {
                        return
                    }
                    self.summary = summary
                    self.graphSnapshot = snapshot
                    self.isLoadingRelation = false
                    self.relationLoadTask = nil
                    self.relationRequestID = nil
                }
            } catch {
                await MainActor.run {
                    guard let self, self.relationRequestID == token else {
                        return
                    }
                    self.isLoadingRelation = false
                    self.relationLoadTask = nil
                    self.relationRequestID = nil
                }
            }
        }
    }

    /// Path enumeration is optional. The default graph view only constructs nodes and edges.
    func loadPathPreview() {
        guard let graph = graphSnapshot, !hasLoadedPathPreview, !isLoadingPaths else {
            return
        }
        isLoadingPaths = true
        let token = UUID()
        pathRequestID = token
        pathLoadTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let result = try DependencyPathSearch.shortestPaths(
                    from: graph.nodes[graph.startIndex].name, to: graph.nodes[graph.endIndex].name,
                    graph: graph.adjacencyByName(), limit: Self.maxPathCount, frameLimit: 50000
                )
                try Task.checkCancellation()
                await MainActor.run {
                    guard let self, self.pathRequestID == token, !Task.isCancelled else {
                        return
                    }
                    self.paths = result.paths
                    self.isPathSearchLimited = result.isLimited
                    self.finishPathPreview()
                }
            } catch let DependencyPathSearch.SearchError.explorationLimitReached(paths) {
                await MainActor.run {
                    guard let self, self.pathRequestID == token, !Task.isCancelled else {
                        return
                    }
                    self.paths = paths
                    self.isPathSearchLimited = true
                    self.didReachPathWorkLimit = true
                    self.finishPathPreview()
                }
            } catch {
                await MainActor.run {
                    guard let self, self.pathRequestID == token else {
                        return
                    }
                    self.isLoadingPaths = false
                    self.pathLoadTask = nil
                    self.pathRequestID = nil
                }
            }
        }
    }

    private func finishPathPreview() {
        hasLoadedPathPreview = true
        isLoadingPaths = false
        pathLoadTask = nil
        pathRequestID = nil
    }

    func cancelPathPreview() {
        pathLoadTask?.cancel()
        pathLoadTask = nil
        pathRequestID = nil
        isLoadingPaths = false
    }

    func cancel() {
        relationLoadTask?.cancel()
        relationLoadTask = nil
        relationRequestID = nil
        cancelPathPreview()
        isLoadingRelation = false
        isPathSearchLimited = false
        didReachPathWorkLimit = false
        summary = nil
        graphSnapshot = nil
        paths = []
        hasLoadedPathPreview = false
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
                    guard pod.name != startPod.name else {
                        return nil
                    }
                    return (pod, nil)
                })
            }
        } else {
            let lowercasedQuery = searchQuery.lowercased()
            candidateGroups = candidatePods.compactMap { group, pods in
                (group, pods.compactMap { pod in
                    guard pod.name != startPod.name else {
                        return nil
                    }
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
