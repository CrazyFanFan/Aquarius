import SwiftUI

enum DependencyCopyAction: String, CaseIterable, Identifiable {
    case name, direct, tree, deduplicated
    var id: Self { self }

    var strategy: TreeData.CopyingStrategy {
        switch self {
        case .name: .nameOnly
        case .direct: .children
        case .tree: .recursive
        case .deduplicated: .pruneRecursive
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

    func title(isImpact: Bool = false) -> LocalizedStringKey {
        switch self {
        case .name: "Copy Name"
        case .direct: isImpact ? "Copy Dependents" : "Copy Dependencies"
        case .tree: isImpact ? "Copy Dependent Tree" : "Copy Dependency Tree"
        case .deduplicated: isImpact ? "Copy Deduplicated Dependent Tree" : "Copy Deduplicated Tree"
        }
    }
}
