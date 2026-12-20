import SwiftUI

enum DependencyCopyAction: String, CaseIterable, Identifiable {
    case name, direct, tree, deduplicated
    var id: Self { self }

    var strategy: DependencyTreeModel.CopyStrategy {
        switch self {
        case .name: .nameOnly
        case .direct: .children
        case .tree: .recursive
        case .deduplicated: .deduplicated
        }
    }

    var symbol: String {
        switch self {
        case .name: "doc.on.doc"
        case .direct: "list.bullet"
        case .tree: "list.bullet.indent"
        case .deduplicated: "line.3.horizontal.decrease"
        }
    }

    func title(isShowingDependents: Bool = false) -> LocalizedStringKey {
        switch self {
        case .name: "Copy Name"
        case .direct: isShowingDependents ? "Copy Dependents" : "Copy Dependencies"
        case .tree: isShowingDependents ? "Copy Dependent Tree" : "Copy Dependency Tree"
        case .deduplicated: isShowingDependents ? "Copy Deduplicated Dependent Tree" : "Copy Deduplicated Tree"
        }
    }
}
