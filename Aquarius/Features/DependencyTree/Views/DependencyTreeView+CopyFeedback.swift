//
//  DependencyTreeView+CopyFeedback.swift
//  Aquarius
//
//  Created by Crazy凡 on 2025/3/26.
//

import SwiftUI

extension DependencyTreePane {
    func floatingTips() -> some View {
        DependencyCopyFeedback(treeModel: treeModel, origin: .tree, presentation: .transient)
    }

    func blockingTips() -> some View {
        DependencyCopyFeedback(treeModel: treeModel, origin: .tree, presentation: .persistent)
            .padding(.horizontal, 12)
            .padding(.top, treeModel.copyOrigin == .tree && isPersistentResult ? 8 : 0)
    }

    private var isPersistentResult: Bool {
        switch treeModel.copyResult {
        case .file, .failure: true
        default: false
        }
    }
}
