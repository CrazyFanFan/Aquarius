//
//  TreeDefaultsSettingsView.swift
//  Aquarius
//
//  Created by Crazy凡 on 2022/10/23.
//

import SwiftUI

struct TreeDefaultsSettingsView: View {
    @Binding var sortOrder: TreeSortOrder
    @Binding var browsingDirection: DependencyDirection
    @Binding var showsSubspecs: Bool

    var body: some View {
        Group {
            Picker("Default Sort Order", selection: $sortOrder) {
                ForEach(TreeSortOrder.allCases, id: \.self) { rule in
                    Label { Text(rule.title) } icon: { Image(systemName: rule.systemImage) }
                        .tag(rule)
                }
            }

            Picker("Default Browsing Direction", selection: $browsingDirection) {
                ForEach(DependencyDirection.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            Toggle("Show Submodules by Default", isOn: $showsSubspecs)
        }
    }

}

#Preview {
    TreeDefaultsSettingsView(
        sortOrder: .constant(.alphabeticalAscending),
        browsingDirection: .constant(.dependents),
        showsSubspecs: .constant(false)
    )
}
