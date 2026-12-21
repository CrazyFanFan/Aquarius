import SwiftUI

enum ExportCacheLocation: String, CaseIterable {
    case system
    case application
}

final class AppSettings: ObservableObject, @unchecked Sendable {
    static let shared = AppSettings()

    @AppStorage("detailMode") var browsingDirection: DependencyDirection = .dependents
    @AppStorage("orderRule") var sortOrder: TreeSortOrder = .alphabeticalAscending

    @AppStorage("isBookmarkEnable") var remembersOpenedFiles: Bool = false
    @AppStorage("isIgnoreLastModificationDate") var ignoresFileModificationDate: Bool = false
    @AppStorage("isIgnoreNodeDeep") var ignoresNodeDepth = false
    @AppStorage("locationOfCacheFile") var exportCacheLocation: ExportCacheLocation = .application
    @AppStorage("isSubspeciesShow") var showsSubspecs: Bool = false

    @AppStorage("newListStyle") var usesTableLayout: Bool = false

    @AppStorage("repoBookMark") var repositoryBookmarks: [URL: Data] = [:]
    @AppStorage("podspecAccessBookmarks") var podspecAccessBookmarks: [URL: Data] = [:]
    @AppStorage("podspecSearchDirectories") var podspecSearchDirectories: [URL: [URL: Data]] = [:]
    @AppStorage("podspecFileBookmarks") var podspecFileBookmarks: [URL: [String: Data]] = [:]

    private init() {}
}
