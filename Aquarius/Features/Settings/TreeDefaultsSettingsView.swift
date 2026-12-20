//
//  PageCommonSettings.swift
//  Aquarius
//
//  Created by Crazy凡 on 2022/10/23.
//

import SwiftUI

struct PageCommonSettings: View {
    @Binding var orderRule: OrderBy
    @Binding var detailMode: DetailMode
    @Binding var isSubspeciesShow: Bool

    var body: some View {
        Group {
            Picker("Default Sort Order", selection: $orderRule) {
                ForEach(OrderBy.allCases, id: \.self) { rule in
                    Label { Text(rule.title) } icon: { Image(systemName: rule.systemImage) }
                        .tag(rule)
                }
            }

            Picker("Default Browsing Direction", selection: $detailMode) {
                ForEach(DetailMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            Toggle("Show Submodules by Default", isOn: $isSubspeciesShow)
        }
    }

    @inline(__always) private func image(of mode: DetailMode) -> Image {
        Image(systemName: mode == .successors ? "arrow.triangle.merge" : "arrow.triangle.branch")
    }
}

#Preview {
    PageCommonSettings(
        orderRule: .constant(.alphabeticalAscending),
        detailMode: .constant(.predecessors),
        isSubspeciesShow: .constant(false)
    )
}
