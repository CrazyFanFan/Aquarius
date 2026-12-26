//
//  AquariusApp.swift
//  Aquarius
//
//  Created by Crazy凡 on 2021/6/27.
//

import SwiftData
import SwiftUI

@main
struct AquariusApp: App {
    let persistenceController = PersistenceController.shared
    @State private var toolWindows = ToolWindowStore()

    var body: some Scene {
        Window("Aquarius", id: "main") {
            AppRootView()
                .environment(toolWindows)
                // TODO: CoreData 迁移到 SwiftData 的代码，未来某一天应该删除
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
                .modelContainer(for: LockBookmark.self)
        }
        .commands {
            SidebarCommands()

            // 禁用创建新的Window
            CommandGroup(replacing: CommandGroupPlacement.newItem) {}
        }

        Settings {
            AppSettingsView(settings: .shared)
        }

        Window("Podspec", id: ToolWindowID.podspec) {
            PodspecWindowView(windows: toolWindows)
        }
        .defaultSize(width: 960, height: 720)
        .defaultPosition(.center)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)

        Window("Dependency Paths", id: ToolWindowID.dependencyPaths) {
            DependencyPathsWindowView(windows: toolWindows)
        }
        .defaultSize(width: 960, height: 680)
        .defaultPosition(.center)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
    }
}
