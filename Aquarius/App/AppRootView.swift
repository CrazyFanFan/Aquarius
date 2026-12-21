//
//  AppRootView.swift
//  Aquarius
//
//  Created by Crazy凡 on 2021/6/27.
//

import CoreData
import SwiftUI

struct AppRootView: View {
    @ObservedObject private var session = AppSession.shared
    @ObservedObject private var settings = AppSettings.shared
    private let store = DependencyTreeStore.shared
    @State private var selectedTreeModel: DependencyTreeModel?

    var body: some View {
        ZStack {
            NavigationSplitView {
                FileSidebarView(settings: settings, session: session)
            } detail: {
                if let model = selectedTreeModel {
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
        .task(id: session.selection?.persistentModelID) {
            guard let selection = session.selection else {
                selectedTreeModel = nil
                return
            }
            selection.refreshBookmarkIfNeeded()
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
