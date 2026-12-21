import SwiftUI

struct DependencyPathsWindowView: View {
    let windows: ToolWindowStore

    var body: some View {
        Group {
            if let request = windows.pathsRequest {
                DependencyPathsView(pod: request.pod, model: request.model).id(request.id)
            } else {
                ContentUnavailableView("Select a Module", systemImage: "point.3.connected.trianglepath.dotted")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 800, minHeight: 520)
        .navigationTitle(windows.pathsRequest.map { String(localized: "Dependency Paths · \($0.pod.name)") } ?? String(localized: "Dependency Paths"))
        .navigationSubtitle(windows.pathsRequest?.sourceURL.deletingLastPathComponent().path ?? "")
        .background(WindowLifecycleObserver(frameAutosaveName: "Aquarius.DependencyPathsWindow", hasRequest: {
            windows.pathsRequest != nil
        }) {
            windows.closeDependencyPaths()
        })
    }
}
