import SwiftUI

struct PodspecWindowView: View {
    let windows: ToolWindowStore

    var body: some View {
        Group {
            if let request = windows.podspecRequest {
                if request.isLoading {
                    ProgressView("Loading")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if request.info != nil {
                    PodspecView(podspec: request.info).id(request.id)
                } else {
                    ContentUnavailableView(
                        "Unable to Load Podspec", systemImage: "doc.text.magnifyingglass",
                        description: Text("Check the module's source and file access, then try again.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ContentUnavailableView("Select a Module", systemImage: "doc.text.magnifyingglass")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 740, minHeight: 520)
        .navigationTitle(windows.podspecRequest.map { String(localized: "Podspec · \($0.moduleName)") } ?? String(localized: "Podspec"))
        .navigationSubtitle(windows.podspecRequest?.sourceURL.deletingLastPathComponent().path ?? "")
        .background(WindowLifecycleObserver(frameAutosaveName: "Aquarius.PodspecWindow") {
            windows.closePodspec()
        })
    }
}
