//
//  AppRootView.swift
//  Aquarius
//
//  Created by Crazy凡 on 2021/6/27.
//

import CoreData
import SwiftData
import SwiftUI

struct AppRootView: View {
    @ObservedObject private var session = AppSession.shared
    @ObservedObject private var settings = AppSettings.shared
    private let store = DependencyTreeStore.shared
    @Environment(\.modelContext) private var modelContext
    @State private var selectedTreeModel: DependencyTreeModel?
    @State private var unavailableFileURL: URL?
    @State private var needsFileAccess = false
    @State private var fileAccessError: String?

    private struct SelectionKey: Hashable {
        let id: UUID?
        let bookmark: Data?
    }

    var body: some View {
        ZStack {
            NavigationSplitView {
                FileSidebarView(settings: settings, session: session)
            } detail: {
                if needsFileAccess, let selection = session.selection {
                    SavedLockfileAccessView(bookmark: selection, url: unavailableFileURL, initialError: fileAccessError)
                } else if let model = selectedTreeModel {
                    DependencyTreeView(settings: settings, treeModel: model)
                        .id(ObjectIdentifier(model))
                } else {
                    ContentUnavailableView(
                        "Select a Podfile.lock",
                        systemImage: "doc.text.magnifyingglass",
                        description: Text("Open or drop a Podfile.lock to inspect its dependencies.")
                    )
                }
            }

            if session.isLoading {
                ProgressView()
                    .progressViewStyle(.circular)
                    .scaleEffect(x: 1.5, y: 1.5, anchor: .center)
            }
        }
        .modifier(LockfileDropModifier(session: session))
        .task(id: SelectionKey(id: session.selection?.id, bookmark: session.selection?.bookmark)) {
            needsFileAccess = false
            unavailableFileURL = nil
            fileAccessError = nil
            guard let selection = session.selection else {
                selectedTreeModel = nil
                return
            }
            let previous = selection.bookmark
            guard let url = selection.refreshBookmarkIfNeeded() else {
                selectedTreeModel = nil
                needsFileAccess = true
                return
            }
            if selection.bookmark != previous {
                do {
                    try modelContext.save()
                } catch {
                    selection.bookmark = previous
                    selectedTreeModel = nil
                    unavailableFileURL = url
                    fileAccessError = String(localized: "Unable to Save File Access")
                    needsFileAccess = true
                    return
                }
            }
            let isAccessing = url.startAccessingSecurityScopedResource()
            defer {
                if isAccessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                // Check actual readability; a false scope result can still mean the file is already accessible.
                let handle = try FileHandle(forReadingFrom: url)
                try handle.close()
            } catch {
                selectedTreeModel = nil
                unavailableFileURL = url
                needsFileAccess = true
                return
            }
            selectedTreeModel = store.model(for: selection)
        }
    }
}

#Preview {
    AppRootView()
        .environment(ToolWindowStore())
    // TODO: CoreData 迁移到 SwiftData 的代码，未来某一天应该删除
        .environment(\.managedObjectContext, PersistenceController.shared.container.viewContext)
        .modelContainer(for: LockBookmark.self)
#if DEBUG
        .preferredColorScheme(Bool.random() ? .dark : .light) // for debug
#endif
}
