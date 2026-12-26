// swift-tools-version: 6.0
import PackageDescription

/// A small test target for the production serializers and row snapshots; the app remains an Xcode target.
let package = Package(
    name: "AquariusPerformance",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "AquariusPerformance",
            path: "Aquarius",
            exclude: [
                "App", "Persistence", "Resources", "Shared",
                "Info.plist", "Aquarius.entitlements", "Aquarius.xcdatamodeld", "Preview Content",
                "Models/PodfileLockReader.swift", "Models/LockfileLocation.swift",
                "Models/PodfileLock.swift", "Models/SpecRepository.swift",
                "Features/DependencyPaths/DependencyGraphView.swift",
                "Features/DependencyPaths/DependencyGraphCanvas.swift",
                "Features/DependencyPaths/DependencyMatrixCanvas.swift",
                "Features/DependencyPaths/DependencyPathsModel.swift",
                "Features/DependencyPaths/DependencyPathsView.swift",
                "Features/DependencyPaths/DependencyPathsWindowView.swift",
                "Features/DependencyPaths/ModuleSearchModifier.swift",
                "Features/FileLibrary", "Features/Podspec", "Features/Settings",
                "Features/DependencyTree/Views", "Features/DependencyTree/Navigation",
                "Features/DependencyTree/Model/DependencyTreeModel.swift",
                "Features/DependencyTree/Model/DependencyTreeModel+Copy.swift",
                "Features/DependencyTree/Model/DependencyTreeModel+CopyTypes.swift",
                "Features/DependencyTree/Model/DependencyTreeStore.swift",
                "Features/DependencyTree/Model/DependencyCopyAction.swift",
                "Features/DependencyTree/Model/TreeDisplayOptions.swift",
                "Infrastructure/FileAccess/FileAccess.swift", "Infrastructure/FileAccess/FileReadAccess.swift",
                "Infrastructure/FileAccess/FileSystemPaths.swift",
                "Infrastructure/Export", "Infrastructure/Preferences"
            ],
            sources: [
                "Models/Pod.swift", "Features/DependencyTree/Model/TreeNode.swift",
                "Features/DependencyTree/Model/DependencyTreeSnapshot.swift",
                "Features/DependencyPaths/DependencyPathSearch.swift",
                "Features/DependencyPaths/DependencyGraphSnapshot.swift",
                "Features/DependencyPaths/DependencyGraphLayout.swift",
                "Features/DependencyPaths/DependencyLayeredLayout.swift",
                "Features/DependencyPaths/DependencyMatrixLayout.swift",
                "Infrastructure/Clipboard/Pasteboard.swift", "Infrastructure/Clipboard/VisibleNodesText.swift",
                "Infrastructure/Clipboard/VisibleNodesCopier.swift",
                "Infrastructure/FileAccess/SecurityScopedBookmarks.swift"
            ]
        ),
        .testTarget(name: "AquariusPerformanceTests", dependencies: ["AquariusPerformance"], path: "Tests/Performance"),
        .executableTarget(name: "AquariusPerformanceProbe", dependencies: ["AquariusPerformance"], path: "Tests/PerformanceProbe")
    ]
)
