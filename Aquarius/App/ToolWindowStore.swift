import Observation
import SwiftUI

enum ToolWindowID {
    static let podspec = "podspec"
    static let dependencyPaths = "dependency-paths"
}

/// Each tool owns a snapshot of the explicitly requested module, independent of tree selection.
@MainActor @Observable final class ToolWindowStore {
    struct PodspecRequest: Identifiable {
        let id = UUID()
        let moduleName: String
        let sourceURL: URL
        var info: DependencyTreeModel.PodspecInfo?
        var isLoading = true
    }

    struct PathsRequest: Identifiable {
        let id = UUID()
        let pod: Pod
        let sourceURL: URL
        let model: DependencyPathsModel
    }

    private(set) var podspecRequest: PodspecRequest?
    private(set) var pathsRequest: PathsRequest?
    @ObservationIgnored private var podspecTask: Task<Void, Never>?

    func showPodspec(for pod: Pod, in treeModel: DependencyTreeModel) {
        closePodspec()
        let cached = treeModel.podspecCache[pod.name]
        let request = PodspecRequest(
            moduleName: pod.name, sourceURL: treeModel.lockFile.url,
            info: cached, isLoading: cached == nil
        )
        podspecRequest = request
        podspecTask = Task { @MainActor [weak self] in
            let info = await treeModel.loadPodspec(for: pod)
            guard !Task.isCancelled, let self, self.podspecRequest?.id == request.id else { return }
            if let info { self.podspecRequest?.info = info }
            self.podspecRequest?.isLoading = false
            self.podspecTask = nil
        }
    }

    func showDependencyPaths(for pod: Pod, in treeModel: DependencyTreeModel) {
        closeDependencyPaths()
        pathsRequest = PathsRequest(
            pod: pod, sourceURL: treeModel.lockFile.url,
            model: DependencyPathsModel(
                startPod: pod, pods: treeModel.activeLockfile?.pods ?? [],
                podsByName: treeModel.podsByName
            )
        )
    }

    func closePodspec() {
        podspecTask?.cancel()
        podspecTask = nil
        podspecRequest = nil
    }

    func closeDependencyPaths() {
        pathsRequest?.model.cancel()
        pathsRequest = nil
    }
}
