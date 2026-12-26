//
//  DependencyTreeModel.swift
//  Aquarius
//
//  Created by Crazy凡 on 2020/1/5.
//  Copyright © 2020 Crazy凡. All rights reserved.
//

import Combine
import Observation
import SwiftUI

@MainActor @Observable final class DependencyTreeModel {
    @ObservationIgnored private var settings: AppSettings = .shared

    private(set) var nodes: [TreeNode] = []
    private(set) var searchSuggestions: [TreeNode] = []
    @ObservationIgnored private(set) var podsByName: [String: Pod] = [:]
    @ObservationIgnored private var treeBuildTask: Task<Void, Never>?
    @ObservationIgnored private var visibleNodesTask: Task<Void, Never>?
    @ObservationIgnored private var searchDebounceTask: Task<Void, Never>?

    private(set) var visibleNodes: [TreeNode] = []
    private(set) var visibleSnapshot = DependencyTreeSnapshot()

    private var ignoresFileModificationDate: Bool { settings.ignoresFileModificationDate }

    var copiedNodeCount: Int = 0
    var isCopying: Bool = false
    var copyStrategy: CopyStrategy?
    var copyOrigin: CopyOrigin = .tree
    @ObservationIgnored var copyTask: Task<CopyResult, Never>?
    @ObservationIgnored var copyProgressTask: Task<Void, Never>?
    @ObservationIgnored var copyRequestID = UUID()
    var copyResult: CopyResult? {
        didSet {
            guard let copyResult else {
                return
            }
            switch copyResult {
            case let .file(url): Pasteboard.write(url.path)
            case let .string(string): Pasteboard.write(string)
            default: break
            }
        }
    }

    /// load file
    @ObservationIgnored var lockFile: LockfileLocation {
        didSet {
            if ignoresFileModificationDate {
                loadLockfile()
            } else {
                checkWhetherReloadIsNeeded(oldLockFile: oldValue) {
                    if $0 {
                        self.loadLockfile()
                    }
                }
            }
        }
    }

    @ObservationIgnored private var lastLoadedAt: Date?
    @ObservationIgnored var activeLockfile: PodfileLock? { showsSubspecs ? fullLockfile : lockfileWithoutSubspecs }
    var didFailToLoadLockfile: Bool = false

    @ObservationIgnored private(set) var fullLockfile: PodfileLock?
    @ObservationIgnored private(set) var lockfileWithoutSubspecs: PodfileLock?

    @ObservationIgnored var searchQuery = "" {
        didSet {
            guard searchQuery != oldValue else {
                return
            }

            let value = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

            if searchQuery != value {
                searchQuery = value
            }

            searchDebounceTask?.cancel()
            let snapshot = searchQuery
            searchDebounceTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard let self, !Task.isCancelled, searchQuery == snapshot else {
                    return
                }
                if snapshot.isEmpty {
                    rebuildVisibleNodes(isShowingDependents: isShowingDependents)
                    searchSuggestions = []
                } else {
                    refreshVisibleNodes(isShowingDependents: isShowingDependents, resetsExpansion: false)
                }
            }
        }
    }

    var browsingDirection: DependencyDirection = AppSettings.shared.browsingDirection {
        didSet {
            guard browsingDirection != oldValue else {
                return
            }
            if searchQuery.isEmpty {
                rebuildVisibleNodes(isShowingDependents: isShowingDependents)
            } else {
                refreshVisibleNodes(isShowingDependents: isShowingDependents, resetsExpansion: false)
            }
        }
    }

    var sortOrder: TreeSortOrder = AppSettings.shared.sortOrder {
        didSet {
            guard sortOrder != oldValue else {
                return
            }
            if searchQuery.isEmpty {
                rebuildVisibleNodes(isShowingDependents: isShowingDependents)
            } else {
                refreshVisibleNodes(isShowingDependents: isShowingDependents, resetsExpansion: false)
            }
        }
    }

    var isShowingDependents: Bool { browsingDirection == .dependents }

    @ObservationIgnored var podspecCache: [String: PodspecInfo] = [:]

    var showsSubspecs: Bool {
        didSet {
            guard showsSubspecs != oldValue else {
                return
            }
            buildTree()
        }
    }

    init(lockFile: LockfileLocation) {
        self.lockFile = lockFile
        showsSubspecs = false
        showsSubspecs = settings.showsSubspecs

        loadLockfile()
    }

    func toggleExpansion(node: TreeNode) {
        visibleNodesTask?.cancel()
        searchDebounceTask?.cancel()
        guard node.hasRelatedModules(isShowingDependents: isShowingDependents) else {
            return
        }

        node.isExpanded = !node.isExpanded

        if node.isExpanded {
            loadChildNodes(for: node, isShowingDependents: isShowingDependents)
        }

        if searchQuery.isEmpty {
            updateVisibleNodes(for: node, isShowingDependents: isShowingDependents)
        } else {
            refreshVisibleNodes(isShowingDependents: isShowingDependents)
        }
    }
}

// MARK: - Load File

private extension DependencyTreeModel {
    func checkWhetherReloadIsNeeded(oldLockFile: LockfileLocation?, _ completion: ((_ needsReload: Bool) -> Void)?) {
        guard let completion else {
            return
        }

        // If is form bookmark or the old and new path do not match, the data must be reloaded.
        if lockFile != oldLockFile {
            completion(true)
            return
        }

        let file = lockFile

        // The data needs to be reloaded. if new path is empty.
        guard !file.url.path.isEmpty else {
            completion(false)
            return
        }

        // If read attributes fails, the data needs to be reloaded.
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.url.path),
              let fileModificationDate = attributes[.modificationDate] as? Date,
              let lastLoadedAt else {
                  completion(true)
                  return
              }

        if fileModificationDate.distance(to: lastLoadedAt) < 0 {
            completion(true)
        } else {
            completion(false)
        }
    }

    func loadLockfile() {
        let file = lockFile
        Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            let result = await Task.detached(priority: .userInitiated) {
                PodfileLockReader(file: file).readLockfiles()
            }.value
            if Task.isCancelled {
                return
            }

            lastLoadedAt = Date()
            if let (fullLockfile, lockfileWithoutSubspecs) = result {
                self.fullLockfile = fullLockfile
                self.lockfileWithoutSubspecs = lockfileWithoutSubspecs
                buildTree()
                didFailToLoadLockfile = false
            } else {
                didFailToLoadLockfile = true
            }
        }
    }
}

// MARK: - load show data

@MainActor
private extension DependencyTreeModel {
    func buildTree() {
        nodes.removeAll()
        podspecCache.removeAll()
        podsByName.removeAll()

        treeBuildTask?.cancel()
        let lockPods = activeLockfile?.pods ?? []
        let showsDependentsSnapshot = isShowingDependents
        treeBuildTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            let (nameToPod, topNodes) = await Task.detached(priority: .userInitiated) { () -> ([String: Pod], [TreeNode]) in
                var nameToPod: [String: Pod] = [:]
                nameToPod.reserveCapacity(lockPods.count)
                var topNodes: [TreeNode] = []
                topNodes.reserveCapacity(lockPods.count)

                for pod in lockPods {
                    nameToPod[pod.name] = pod
                    topNodes.append(TreeNode(depth: 0, pod: pod))
                }
                return (nameToPod, topNodes)
            }.value

            if Task.isCancelled {
                return
            }
            podsByName = nameToPod
            nodes = topNodes
            refreshVisibleNodes(isShowingDependents: showsDependentsSnapshot)
        }
    }

    func makeNodes(depth: Int, names: [String]) -> [TreeNode] {
        names.compactMap { dependence -> TreeNode? in
            if let pod = podsByName[dependence],
               let node = Optional(TreeNode(depth: depth, pod: pod)) {
                return node
            }

            assertionFailure("find dependency without node")
            return nil
        }
    }

    @inline(__always)
    func loadChildNodes(for nodes: [TreeNode], isShowingDependents: Bool) {
        for node in nodes {
            loadChildNodes(for: node, isShowingDependents: isShowingDependents)
        }
    }

    func loadChildNodes(for node: TreeNode, isShowingDependents: Bool) {
        if isShowingDependents {
            if node.dependents == nil {
                node.dependents = makeNodes(depth: node.depth + 1, names: node.pod.dependents)
            }
        } else if node.dependencies == nil {
            node.dependencies = makeNodes(depth: node.depth + 1, names: node.pod.dependencies)
        }
    }

    func refreshVisibleNodes(isShowingDependents: Bool, resetsExpansion: Bool = false) {
        if resetsExpansion {
            resetExpandedState(nodes)
        }

        var filteredNodes: [TreeNode]

        if !searchQuery.isEmpty {
            filteredNodes = filterNodes(searchQuery)
        } else {
            for node in nodes {
                node.matchIndices = nil
            }
            searchSuggestions = []
            filteredNodes = nodes
        }

        let sortClosure = sortOrder.sortClosure(isShowingDependents: isShowingDependents)

        filteredNodes.sort(by: sortClosure)

        var result: [TreeNode] = []
        result.reserveCapacity(filteredNodes.count)
        traverse(filteredNodes, isShowingDependents: isShowingDependents, sortClosure: sortClosure, output: &result)
        visibleNodes = result
        publishVisibleSnapshot()
    }

    func filterNodes(_ searchQuery: String) -> [TreeNode] {
        let lowerKey = searchQuery.lowercased()
        var matchedNodes: [TreeNode] = []
        matchedNodes.reserveCapacity(nodes.count)
        var suggestions: [TreeNode] = []
        suggestions.reserveCapacity(25)
        var suggestionOverflow = false

        for node in nodes {
            guard let indices = node.pod.lowercasedName.fuzzyMatch(lowerKey) else {
                node.matchIndices = nil
                continue
            }

            node.matchIndices = indices
            matchedNodes.append(node)

            if !suggestionOverflow {
                if suggestions.count < 25 {
                    suggestions.append(node)
                } else {
                    suggestions.removeAll(keepingCapacity: true)
                    suggestionOverflow = true
                }
            }
        }

        searchSuggestions = suggestionOverflow ? [] : suggestions
        return matchedNodes
    }

    private func traverse(
        _ nodes: [TreeNode],
        isShowingDependents: Bool,
        sortClosure: TreeSortOrder.SortClosure,
        output: inout [TreeNode]
    ) {
        for node in nodes {
            output.append(node)

            if node.isExpanded, let subNodes = isShowingDependents ? node.dependents : node.dependencies {
                traverse(
                    subNodes.sorted(by: sortClosure),
                    isShowingDependents: isShowingDependents,
                    sortClosure: sortClosure,
                    output: &output
                )
            }
        }
    }

    func resetExpandedState(_ nodes: [TreeNode]) {
        var stack: [TreeNode] = nodes
        while let node = stack.popLast() {
            node.isExpanded = false
            if let next = node.dependencies {
                stack.append(contentsOf: next)
            }
            if let next = node.dependents {
                stack.append(contentsOf: next)
            }
        }
    }

    func updateVisibleNodes(for node: TreeNode, isShowingDependents: Bool) {
        guard let index = visibleNodes.firstIndex(where: { $0 === node }) else {
            refreshVisibleNodes(isShowingDependents: isShowingDependents)
            return
        }

        if node.isExpanded {
            var insertion: [TreeNode] = []
            let sortClosure = sortOrder.sortClosure(isShowingDependents: isShowingDependents)
            let children = (isShowingDependents ? node.dependents : node.dependencies)?.sorted(by: sortClosure) ?? []
            appendVisible(children, isShowingDependents: isShowingDependents, sortClosure: sortClosure, output: &insertion)
            visibleNodes.insert(contentsOf: insertion, at: index + 1)
        } else {
            let baseDepth = node.depth
            var end = index + 1
            while end < visibleNodes.count, visibleNodes[end].depth > baseDepth {
                end += 1
            }
            if end > index + 1 {
                visibleNodes.removeSubrange((index + 1) ..< end)
            }
        }
        publishVisibleSnapshot()
    }

    func publishVisibleSnapshot() {
        visibleSnapshot = DependencyTreeSnapshot(nodes: visibleNodes, isShowingDependents: isShowingDependents)
    }

    private func appendVisible(
        _ nodes: [TreeNode],
        isShowingDependents: Bool,
        sortClosure: TreeSortOrder.SortClosure,
        output: inout [TreeNode]
    ) {
        for node in nodes {
            output.append(node)
            if node.isExpanded {
                loadChildNodes(for: node, isShowingDependents: isShowingDependents)
                let next = (isShowingDependents ? node.dependents : node.dependencies)?.sorted(by: sortClosure) ?? []
                appendVisible(next, isShowingDependents: isShowingDependents, sortClosure: sortClosure, output: &output)
            }
        }
    }

    func rebuildVisibleNodes(isShowingDependents: Bool) {
        visibleNodesTask?.cancel()
        let roots = nodes
        let sortOrder = sortOrder
        visibleNodesTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            let result = await Task.detached(priority: .userInitiated) {
                Self.buildVisibleNodes(roots: roots, sortOrder: sortOrder, isShowingDependents: isShowingDependents)
            }.value
            if Task.isCancelled {
                return
            }
            visibleNodes = result
            publishVisibleSnapshot()
        }
    }
}

private extension DependencyTreeModel {
    nonisolated static func buildVisibleNodes(
        roots: [TreeNode],
        sortOrder: TreeSortOrder,
        isShowingDependents: Bool
    ) -> [TreeNode] {
        let sortedRoots = roots.sorted { lhs, rhs in
            compare(lhs, rhs, sortOrder: sortOrder, isShowingDependents: isShowingDependents)
        }

        var result: [TreeNode] = []
        result.reserveCapacity(sortedRoots.count)

        var stack: [TreeNode] = Array(sortedRoots.reversed())
        while let node = stack.popLast() {
            result.append(node)
            guard node.isExpanded else {
                continue
            }
            let children = (isShowingDependents ? node.dependents : node.dependencies) ?? []
            guard !children.isEmpty else {
                continue
            }
            let sortedChildren = children.sorted { lhs, rhs in
                compare(lhs, rhs, sortOrder: sortOrder, isShowingDependents: isShowingDependents)
            }
            stack.append(contentsOf: sortedChildren.reversed())
        }

        return result
    }

    nonisolated static func compare(_ lhs: TreeNode, _ rhs: TreeNode, sortOrder: TreeSortOrder, isShowingDependents: Bool) -> Bool {
        switch sortOrder {
        case .alphabeticalAscending:
            lhs.pod.name < rhs.pod.name
        case .alphabeticalDescending:
            lhs.pod.name > rhs.pod.name
        case .countAscending:
            lhs.pod.relatedModuleNames(isShowingDependents).count < rhs.pod.relatedModuleNames(isShowingDependents).count
        case .countDescending:
            lhs.pod.relatedModuleNames(isShowingDependents).count > rhs.pod.relatedModuleNames(isShowingDependents).count
        }
    }
}

private extension TreeSortOrder {
    typealias SortClosure = (_ lhs: TreeNode, _ rhs: TreeNode) -> Bool

    func sortClosure(isShowingDependents: Bool) -> SortClosure {
        switch self {
        case .alphabeticalAscending: { $0.pod.name < $1.pod.name }
        case .alphabeticalDescending: { $0.pod.name > $1.pod.name }
        case .countAscending: { $0.pod.relatedModuleNames(isShowingDependents).count < $1.pod.relatedModuleNames(isShowingDependents).count }
        case .countDescending: { $0.pod.relatedModuleNames(isShowingDependents).count > $1.pod.relatedModuleNames(isShowingDependents).count }
        }
    }
}
