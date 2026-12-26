//
//  DependencyTreeToolbar.swift
//  Aquarius
//
//  Created by Crazy凡 on 2022/10/23.
//

import SwiftUI

struct DependencyTreeToolbar: View {
    @Bindable var treeModel: DependencyTreeModel
    @State private var copier = VisibleNodesCopier()

    var body: some View {
        VStack(spacing: 0) {
            if treeModel.isCopying, treeModel.copyOrigin == .tree {
                copyProgress()
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    DependencyDirectionPicker(browsingDirection: $treeModel.browsingDirection)
                    Spacer(minLength: 8)
                    HStack(spacing: 12) {
                        displayControls()
                        copyAllButton()
                    }
                    .fixedSize()
                }

                VStack(spacing: 10) {
                    HStack {
                        DependencyDirectionPicker(browsingDirection: $treeModel.browsingDirection)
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

private extension DependencyTreeToolbar {
    func displayControls() -> some View {
        TreeDisplayControls(
            sortOrder: $treeModel.sortOrder,
            showsSubspecs: $treeModel.showsSubspecs
        )
    }

    func copyAllButton() -> some View {
        let model = treeModel
        return Button { [weak model] in
            guard let model else {
                return
            }
            model.cancelCopy(reportsCancellation: false)
            model.copyResult = nil
            copier.copy(nodes: model.visibleNodes, onSuccess: { [weak model] in
                model?.copyOrigin = .tree
                model?.copyResult = .copied
            }, onFailure: { [weak model] in
                model?.copyOrigin = .tree
                model?.copyResult = .failure(String(localized: "Failed to copy visible nodes."))
            })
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

            Text("\(treeModel.copiedNodeCount)")
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Button {
                withAnimation {
                    treeModel.cancelCopy()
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

private struct DependencyDirectionPicker: View {
    @Binding var browsingDirection: DependencyDirection

    var body: some View {
        Picker("Model:", selection: $browsingDirection) {
            ForEach(DependencyDirection.allCases) { mode in
                Text(mode.title)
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
    @Binding var sortOrder: TreeSortOrder
    @Binding var showsSubspecs: Bool

    var body: some View {
        HStack(spacing: 12) {
            TreeSortControl(sortOrder: $sortOrder)

            Toggle("Submodules", isOn: $showsSubspecs)
                .toggleStyle(.checkbox)
                .fixedSize()
                .help("Show Subspecies")
        }
        .controlSize(.small)
    }
}

private struct TreeSortControl: View {
    @Binding var sortOrder: TreeSortOrder

    var body: some View {
        Menu {
            Picker("Sort by:", selection: $sortOrder) {
                ForEach(TreeSortOrder.allCases, id: \.self) { rule in
                    Text(rule.title)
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
        .help(Text(sortOrder.title))
        .accessibilityLabel(Text("Sort by:"))
        .accessibilityValue(Text(sortOrder.title))
    }

    private var symbol: String {
        switch sortOrder {
        case .alphabeticalAscending, .alphabeticalDescending: "A"
        case .countAscending, .countDescending: "1"
        }
    }

    private var direction: String {
        switch sortOrder {
        case .alphabeticalAscending, .countAscending: "↑"
        case .alphabeticalDescending, .countDescending: "↓"
        }
    }
}

#Preview {
    DependencyTreeToolbar(treeModel: .init(lockFile: .init(url: Bundle.main.url(forResource: "Podfile", withExtension: "lock")!)))
}
