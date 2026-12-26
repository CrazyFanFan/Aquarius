import AppKit
import SwiftData
import SwiftUI

/// Recovery is explicit; selecting an old file never opens a permission dialog automatically.
struct SavedLockfileAccessView: View {
    let bookmark: LockBookmark
    let url: URL?
    var initialError: String?
    @Environment(\.modelContext) private var modelContext
    @State private var errorMessage: String?

    var body: some View {
        ContentUnavailableView {
            Label("Unable to Open Saved File", systemImage: "doc.badge.ellipsis")
        } description: {
            VStack(spacing: 8) {
                Text("Select the Podfile.lock again to restore file access. If it was moved, select its new location.")
                if let url {
                    Text(url.path).font(.caption).textSelection(.enabled)
                }
                if let errorMessage = errorMessage ?? initialError {
                    Text(errorMessage).foregroundStyle(.red)
                }
            }
        } actions: {
            Button("Select Podfile.lock Again", action: selectFile)
        }
    }

    private func selectFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = url?.deletingLastPathComponent()
        panel.nameFieldStringValue = "Podfile.lock"
        panel.message = String(localized: "Select the Podfile.lock again to restore file access. If it was moved, select its new location.")
        guard panel.runModal() == .OK, let selected = panel.url else {
            return
        }
        guard selected.lastPathComponent == "Podfile.lock" else {
            errorMessage = String(localized: "Please open a Podfile.lock file.")
            return
        }
        guard let data = SecurityScopedBookmarks.bookmark(for: selected) else {
            errorMessage = String(localized: "Aquarius could not get permission to access this file.")
            return
        }
        let previous = bookmark.bookmark
        let previousName = bookmark.name
        bookmark.bookmark = data
        bookmark.name = selected.pathComponents.suffix(2).joined(separator: "/")
        do {
            try modelContext.save()
            errorMessage = nil
        } catch {
            bookmark.bookmark = previous
            bookmark.name = previousName
            errorMessage = String(localized: "Unable to Save File Access")
        }
    }
}
