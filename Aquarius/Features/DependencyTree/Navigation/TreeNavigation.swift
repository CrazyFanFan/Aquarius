import Foundation
import Observation

struct TreeRowLocation: Equatable {
    let id: ObjectIdentifier
    let name: String
    let ancestors: [String]
}

struct TreeSelection: Equatable {
    let pod: Pod
    let location: TreeRowLocation?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pod === rhs.pod && lhs.location == rhs.location
    }
}

struct TreeViewport {
    let origin: CGPoint
    let useTable: Bool
}

struct TreeScrollRequest: Equatable {
    enum Destination: Equatable {
        case reveal(id: ObjectIdentifier, index: Int)
        case restore(CGPoint)
    }

    let sequence: Int
    let destination: Destination
}

/// Navigation belongs to the view; history never retains expanded tree nodes.
@MainActor @Observable final class TreeNavigation {
    private(set) var selection: TreeSelection?
    private(set) var canGoBack = false
    private(set) var scrollRequest: TreeScrollRequest?

    @ObservationIgnored var viewport: TreeViewport?
    @ObservationIgnored private var sequence = 0
    @ObservationIgnored private var history: [(selection: TreeSelection, viewport: TreeViewport?)] = []

    init(initialSelection: Pod? = nil) {
        selection = initialSelection.map { TreeSelection(pod: $0, location: nil) }
    }

    /// Selecting the tree starts a fresh inspector browsing session, even for the same row.
    func selectFromTree(_ pod: Pod, rowID: ObjectIdentifier, rows: [DependencyTreeRow]) {
        history.removeAll()
        canGoBack = false
        scrollRequest = nil
        guard selection?.pod !== pod || selection?.location?.id != rowID else {
            return
        }
        let target = Self.locateRow(pod.name, rowID: rowID, context: selection?.location, rows: rows)
        selection = TreeSelection(pod: pod, location: target?.location)
    }

    func inspect(_ pod: Pod, rows: [DependencyTreeRow]) {
        guard selection?.pod.name != pod.name else {
            return
        }
        let target = Self.locateRow(pod.name, rowID: nil, context: selection?.location, rows: rows)
        let next = TreeSelection(pod: pod, location: target?.location)
        guard selection != next else {
            return
        }

        if let selection {
            history.append((selection, viewport))
            if history.count > 100 {
                history.removeFirst()
            }
        }
        canGoBack = !history.isEmpty
        selection = next
        scrollRequest = nil

        if let target {
            requestScroll(.reveal(id: target.location.id, index: target.index))
        }
    }

    func goBack(rows: [DependencyTreeRow], pods: [String: Pod], useTable: Bool) {
        guard let previous = history.popLast() else {
            return
        }
        canGoBack = !history.isEmpty
        let pod = Self.resolveCurrentPod(previous.selection.pod, in: pods)
        let saved = previous.selection.location
        let target = Self.locateRow(pod.name, rowID: saved?.id, context: saved, rows: rows, restoring: true)
        selection = TreeSelection(pod: pod, location: target?.location)
        scrollRequest = nil

        guard let target else {
            return
        }
        if let viewport = previous.viewport, viewport.useTable == useTable,
           target.location == saved {
            requestScroll(.restore(viewport.origin))
        } else {
            requestScroll(.reveal(id: target.location.id, index: target.index))
        }
    }

    func reconcile(rows: [DependencyTreeRow], pods: [String: Pod]) {
        guard let selection else {
            return
        }
        let pod = Self.resolveCurrentPod(selection.pod, in: pods)
        let target = Self.locateRow(pod.name, rowID: selection.location?.id, context: selection.location,
                                    rows: rows, restoring: true)
        self.selection = TreeSelection(pod: pod, location: target?.location ?? selection.location)
        // A layout/filter update must not replay an old navigation scroll requestScroll.
        scrollRequest = nil
    }

    func isSelected(_ row: DependencyTreeRow) -> Bool {
        guard let selection, selection.pod.name == row.node.pod.name else {
            return false
        }
        if let location = selection.location {
            return location.id == row.id
        }
        return row.depth == 0
    }

    func reset() {
        selection = nil
        history.removeAll()
        canGoBack = false
        scrollRequest = nil
        viewport = nil
    }

    func acknowledgeScroll(_ sequence: Int) {
        if scrollRequest?.sequence == sequence {
            scrollRequest = nil
        }
    }

    private func requestScroll(_ destination: TreeScrollRequest.Destination) {
        sequence += 1
        scrollRequest = TreeScrollRequest(sequence: sequence, destination: destination)
    }

    private static func resolveCurrentPod(_ pod: Pod, in pods: [String: Pod]) -> Pod {
        let root = String(pod.name.split(separator: "/").first ?? "")
        return pods[pod.name] ?? pods[root] ?? pod
    }

    /// Scan only on navigation. Prefer the current branch, then a root occurrence.
    private static func locateRow(
        _ name: String, rowID: ObjectIdentifier?, context: TreeRowLocation?,
        rows: [DependencyTreeRow], restoring: Bool = false
    ) -> (location: TreeRowLocation, index: Int)? {
        let branch = (context?.ancestors ?? []) + (restoring ? [] : context.map { [$0.name] } ?? [])
        var ancestors: [String] = []
        var best: (location: TreeRowLocation, index: Int)?
        var bestScore = -1

        for (index, row) in rows.enumerated() {
            if ancestors.count > row.depth {
                ancestors.removeSubrange(row.depth...)
            }
            if row.node.pod.name == name {
                let location = TreeRowLocation(id: row.id, name: name, ancestors: ancestors)
                if row.id == rowID, !restoring || context?.ancestors == ancestors {
                    return (location, index)
                }
                let sharedDepth = zip(ancestors, branch).prefix { $0 == $1 }.count
                let exactPath = restoring && context?.ancestors == ancestors
                let score = exactPath ? Int.max : sharedDepth * 2 + (row.depth == 0 ? 1 : 0)
                if score > bestScore {
                    best = (location, index)
                    bestScore = score
                }
            }
            ancestors.append(row.node.pod.name)
        }
        return best
    }
}
