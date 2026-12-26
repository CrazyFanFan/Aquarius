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
        let context: PodspecLookupContext
        var info: DependencyTreeModel.PodspecInfo?
        var lookup: PodspecLookupResult?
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
            context: PodspecLookupContext(pod: pod, lockfile: treeModel.activeLockfile, lockfileURL: treeModel.lockFile.url),
            info: cached, isLoading: cached == nil
        )
        podspecRequest = request
        podspecTask = Task { @MainActor [weak self] in
            let result = await treeModel.lookupPodspec(for: pod)
            guard !Task.isCancelled, let self, podspecRequest?.id == request.id else {
                return
            }
            podspecRequest?.info = result.info
            self.podspecRequest?.lookup = result
            podspecRequest?.isLoading = false
            podspecTask = nil
        }
    }

    func retryPodspec() {
        guard let request = podspecRequest else {
            return
        }
        podspecTask?.cancel()
        podspecRequest?.isLoading = true
        podspecTask = Task { @MainActor [weak self] in
            let result = await PodspecLookup.find(request.context)
            guard !Task.isCancelled, let self, podspecRequest?.id == request.id else {
                return
            }
            podspecRequest?.info = result.info
            self.podspecRequest?.lookup = result
            podspecRequest?.isLoading = false
            podspecTask = nil
        }
    }

    func chooseLocalPodspec() -> LocalizedStringResource? {
        guard let request = podspecRequest, let url = PodspecLocationPicker.selectFile(for: request.context) else {
            return nil
        }
        let active = url.startAccessingSecurityScopedResource()
        defer {
            if active {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let file = PodspecLookup.read(url, scope: url), case .content = file.content else {
            return "Unable to Read Selected Podspec"
        }
        guard PodspecLookup.matches(file, context: request.context) else {
            return "The selected Podspec does not match the module and version in Podfile.lock."
        }
        guard let bookmark = SecurityScopedBookmarks.bookmark(for: url) else {
            return "Unable to Save File Access"
        }
        AppSettings.shared.podspecFileBookmarks[request.context.projectURL, default: [:]][request.context.selectionKey] = bookmark
        podspecTask?.cancel()
        podspecTask = nil
        podspecRequest?.info = .local(file)
        podspecRequest?.isLoading = false
        return nil
    }

    func addPodspecSearchDirectory() -> LocalizedStringResource? {
        guard let context = podspecRequest?.context, let url = PodspecLocationPicker.selectDirectory(for: context) else {
            return nil
        }
        let active = url.startAccessingSecurityScopedResource()
        defer {
            if active {
                url.stopAccessingSecurityScopedResource()
            }
        }
        do {
            _ = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
        } catch {
            return "Unable to Read Search Directory"
        }
        guard let bookmark = SecurityScopedBookmarks.bookmark(for: url) else {
            return "Unable to Save Folder Access"
        }
        AppSettings.shared.podspecSearchDirectories[context.projectURL, default: [:]][url.standardizedFileURL] = bookmark
        retryPodspec()
        return nil
    }

    func authorizePodspecSearchLocation(_ location: URL) -> LocalizedStringResource? {
        guard let selected = FileAccess.requireReadAccess(
            of: location, directoryURL: location, title: String(localized: "Grant Podspec Access"),
            prompt: String(localized: "Grant Access"), allowsEnclosingDirectory: true
        ) else {
            return nil
        }
        let active = selected.startAccessingSecurityScopedResource()
        defer {
            if active {
                selected.stopAccessingSecurityScopedResource()
            }
        }
        do {
            _ = try FileManager.default.contentsOfDirectory(at: location, includingPropertiesForKeys: nil)
        } catch {
            return "Unable to Read Search Directory"
        }
        guard let bookmark = SecurityScopedBookmarks.bookmark(for: selected) else {
            return "Unable to Save Folder Access"
        }
        AppSettings.shared.podspecAccessBookmarks[selected] = bookmark
        retryPodspec()
        return nil
    }

    func removePodspecSearchDirectory(_ location: URL) {
        guard let context = podspecRequest?.context else {
            return
        }
        AppSettings.shared.podspecSearchDirectories[context.projectURL]?[location.standardizedFileURL] = nil
        retryPodspec()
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
