import Foundation

extension DependencyTreeModel {
    @MainActor func lookupPodspec(for pod: Pod) async -> PodspecLookupResult {
        let context = PodspecLookupContext(pod: pod, lockfile: activeLockfile, lockfileURL: lockFile.url)
        let result = await PodspecLookup.find(context)
        guard !Task.isCancelled else { return result }
        if lockFile.url == context.lockfileURL { podspecCache[pod.name] = result.info }
        return result
    }

    @MainActor func loadPodspec(for pod: Pod) async -> PodspecInfo? {
        await lookupPodspec(for: pod).info
    }
}
