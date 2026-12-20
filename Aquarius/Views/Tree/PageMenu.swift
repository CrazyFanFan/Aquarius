//
//  PageMenu.swift
//  Aquarius
//
//  Created by Crazy凡 on 2022/10/23.
//

import SwiftUI

struct PageMenu: View {
    @Bindable var treeData: TreeData
    @State private var copier = VisibleNodesCopier()

    var body: some View {
        VStack(spacing: 0) {
            if treeData.isCopying, treeData.copyMode == .recursive {
                copyProgress()
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    TreeModePicker(detailMode: $treeData.detailMode)
                    Spacer(minLength: 8)
                    HStack(spacing: 12) {
                        displayControls()
                        copyAllButton()
                    }
                    .fixedSize()
                }

                VStack(spacing: 10) {
                    HStack {
                        TreeModePicker(detailMode: $treeData.detailMode)
                        Spacer()
                        copyAllButton()
                    }
                    HStack(spacing: 12) {
                        Spacer(minLength: 8)
                        displayControls()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(.bar)
    }
}

private extension PageMenu {
    func displayControls() -> some View {
        TreeDisplayControls(
            orderRule: $treeData.orderRule,
            isSubspeciesShow: $treeData.isSubspeciesShow
        )
    }

    func copyAllButton() -> some View {
        let model = treeData
        return Button { [weak model] in
            guard let model else { return }
            copier.copy(nodes: model.showNodes) { [weak model] in
                model?.copyResult = .failure(String(localized: "Failed to copy visible nodes."))
            }
        } label: {
            Label("Copy All", systemImage: "doc.on.doc")
        }
        .controlSize(.small)
        .fixedSize()
    }

    @MainActor func copyProgress() -> some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.mini)

            Text("Copying...")

            Spacer()

            Text("\(treeData.currentCopyingCount)")
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Button {
                withAnimation {
                    treeData.cancelCurrentCopyTask()
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .help("Cancel Copy")
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.06))
    }
}

private struct TreeModePicker: View {
    @Binding var detailMode: DetailMode

    var body: some View {
        Picker("Model:", selection: $detailMode) {
            ForEach(DetailMode.allCases) { mode in
                Text(mode == .successors ? LocalizedStringKey("Dependencies") : LocalizedStringKey("Dependents"))
                    .tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
        .help("Dependencies show the modules a module uses. Dependents show the modules that use it.")
    }
}

private struct TreeDisplayControls: View {
    @Binding var orderRule: OrderBy
    @Binding var isSubspeciesShow: Bool

    var body: some View {
        HStack(spacing: 12) {
            TreeSortControl(orderRule: $orderRule)

            Toggle("Submodules", isOn: $isSubspeciesShow)
                .toggleStyle(.checkbox)
                .fixedSize()
                .help("Show Subspecies")
        }
        .controlSize(.small)
    }
}

private struct TreeSortControl: View {
    @Binding var orderRule: OrderBy

    var body: some View {
        Menu {
            Picker("Sort by:", selection: $orderRule) {
                ForEach(OrderBy.allCases, id: \.self) { rule in
                    Text(Self.title(for: rule))
                        .tag(rule)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Text(verbatim: "\(symbol) \(direction) ▾")
                .font(.callout.weight(.medium))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 64, height: 26)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 5))
        .fixedSize()
        .help(Text(Self.title(for: orderRule)))
        .accessibilityLabel(Text("Sort by:"))
        .accessibilityValue(Text(Self.title(for: orderRule)))
    }

    private var symbol: String {
        switch orderRule {
        case .alphabeticalAscending, .alphabeticalDescending: "A"
        case .numberAscending, .numberDescending: "1"
        }
    }

    private var direction: String {
        switch orderRule {
        case .alphabeticalAscending, .numberAscending: "↑"
        case .alphabeticalDescending, .numberDescending: "↓"
        }
    }

    private static func title(for rule: OrderBy) -> LocalizedStringKey {
        switch rule {
        case .alphabeticalAscending: "Name Ascending"
        case .alphabeticalDescending: "Name Descending"
        case .numberAscending: "Count Ascending"
        case .numberDescending: "Count Descending"
        }
    }
}

#Preview {
    PageMenu(treeData: .init(lockFile: .init(url: Bundle.main.url(forResource: "Podfile", withExtension: "lock")!)))
}
