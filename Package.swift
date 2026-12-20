// swift-tools-version: 6.0
import PackageDescription

// A small test target for the production serializers and row snapshots; the app remains an Xcode target.
let package = Package(
    name: "AquariusPerformance",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "AquariusPerformance",
            path: "Aquarius",
            exclude: [
                "AquariusApp.swift", "ContentView.swift", "Resources", "Views",
                "Info.plist", "Aquarius.entitlements", "Aquarius.xcdatamodeld", "Preview Content",
                "DataAndConfig/AppSession.swift", "DataAndConfig/AppSettings.swift",
                "DataAndConfig/CoreData", "DataAndConfig/GlobalState.swift", "DataAndConfig/TreeDataStore.swift",
                "DataAndConfig/MetaData/DataReader.swift", "DataAndConfig/MetaData/Details.swift",
                "DataAndConfig/MetaData/LockFileInfo.swift", "DataAndConfig/MetaData/PodfileLock.swift",
                "DataAndConfig/MetaData/SpecRepo.swift", "Tree/Constants.swift", "Tree/TreeData",
                "Tool/BookmarkTool.swift", "Tool/DiskAccessHelper.swift", "Tool/Utils.swift"
            ],
            sources: [
                "DataAndConfig/MetaData/Pod.swift", "Tree/TreeNode.swift", "Tree/TreePresentation.swift",
                "Tool/Pasteboard.swift", "Tool/VisibleNodesText.swift", "Tool/VisibleNodesCopier.swift"
            ]
        ),
        .testTarget(name: "AquariusPerformanceTests", dependencies: ["AquariusPerformance"], path: "Tests/Performance"),
        .executableTarget(name: "AquariusPerformanceProbe", dependencies: ["AquariusPerformance"], path: "Tests/PerformanceProbe")
    ]
)
