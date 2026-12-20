//
//  DependencyTreeView.swift
//  Aquarius
//
//  Created by Crazy凡 on 2020/1/5.
//  Copyright © 2020 Crazy凡. All rights reserved.
//

import SwiftUI

struct DependencyTreeView: View {
    @ObservedObject var settings: AppSettings
    @Bindable var treeModel: DependencyTreeModel

    @State private var pathAnalysisNode: TreeNode?
    @State private var navigation: TreeNavigation

    init(settings: AppSettings, treeModel: DependencyTreeModel, initialSelection: Pod? = nil) {
        self.settings = settings
        self.treeModel = treeModel
        _navigation = State(initialValue: TreeNavigation(initialSelection: initialSelection))
    }

    var body: some View {
#if DEBUG
        if #available(macOS 14.1, *) {
            AnyView {
                Self._logChanges()
            }
        }
#endif

        if treeModel.didFailToLoadLockfile {
            Text("""
            Failed to parse Podfile.lock.
            Check the files for conflicts or other formatting exceptions.
            """)
        } else {
            mainContent() // main content
        }
    }
}

private extension DependencyTreeView {
    @MainActor func mainContent() -> some View {
        HSplitView {
            DependencyTreePane(
                treeModel: treeModel, useTable: settings.usesTableLayout,
                ignoresDepth: settings.ignoresNodeDepth,
                navigation: navigation, pathAnalysisNode: $pathAnalysisNode
            )
                .frame(minWidth: 380, idealWidth: 470, maxWidth: .infinity)

            ModuleInspectorView(treeModel: treeModel, pod: navigation.selection?.pod,
                            canGoBack: navigation.canGoBack, onGoBack: {
                navigation.goBack(rows: treeModel.visibleSnapshot.rows,
                                  pods: treeModel.podsByName, useTable: settings.usesTableLayout)
            }) { pod in
                navigation.inspect(pod, rows: treeModel.visibleSnapshot.rows)
            } onShowDependencyPaths: { node in
                pathAnalysisNode = node
            }
            .frame(minWidth: 280, idealWidth: 320, maxWidth: 360)
            .onAppear {
                navigation.reconcile(rows: treeModel.visibleSnapshot.rows, pods: treeModel.podsByName)
            }
            .onChange(of: treeModel.visibleSnapshot.rows.first?.id) { _, _ in
                navigation.reconcile(rows: treeModel.visibleSnapshot.rows, pods: treeModel.podsByName)
            }
            .onChange(of: treeModel.lockFile.url) { _, _ in
                navigation.reset()
            }
        }
        .sheet(isPresented: $treeModel.isPodspecPresented) {
            PodspecView(podspec: treeModel.podspec)
        }
        .sheet(item: $pathAnalysisNode) { node in
            DependencyPathsView(
                pod: node.pod,
                model: .init(
                    startPod: node.pod,
                    pods: treeModel.activeLockfile?.pods ?? [],
                    podsByName: treeModel.podsByName
                )
            )
        }
        .searchable(text: $treeModel.searchQuery) {
            if !treeModel.searchSuggestions.isEmpty {
                ForEach(treeModel.searchSuggestions, id: \.self) { node in
                    ModuleNameView(name: node.pod.name, matchIndices: node.matchIndices).searchCompletion(node.pod.name)
                }
            }
        }
        .navigationTitle(treeModel.lockFile.url.deletingLastPathComponent().lastPathComponent)
        .navigationSubtitle("Podfile.lock")
        .frame(minHeight: 400, alignment: .center)
    }

}

struct DependencyTreePane: View {
    @Environment(\.colorScheme) var colorScheme
    @Bindable var treeModel: DependencyTreeModel
    let useTable: Bool
    let ignoresDepth: Bool
    let navigation: TreeNavigation
    @Binding var pathAnalysisNode: TreeNode?

    var body: some View {
        VStack(spacing: 0) {
            blockingTips().animation(.easeInOut, value: treeModel.copyResult)

            DependencyTreeToolbar(treeModel: treeModel) // Top operation bar

            Divider()

            DependencyTreeListView(
                treeModel: treeModel,
                useTable: useTable,
                ignoresDepth: ignoresDepth,
                navigation: navigation,
                pathAnalysisNode: $pathAnalysisNode
            )

            Divider()
            DependencyTreeStatusBar(total: treeModel.visibleSnapshot.rootCount)
        }
        .overlay(alignment: .top) {
            floatingTips()
                .padding(.top, 8)
                .animation(.easeInOut, value: treeModel.copyResult)
        }
    }
}

private struct DependencyTreeListView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var treeModel: DependencyTreeModel
    let useTable: Bool
    let ignoresDepth: Bool
    let navigation: TreeNavigation
    @Binding var pathAnalysisNode: TreeNode?

    var body: some View {
        if treeModel.visibleSnapshot.rows.isEmpty, treeModel.activeLockfile == nil {
            ProgressView("Loading").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if treeModel.visibleSnapshot.rows.isEmpty {
            ContentUnavailableView("No Modules", systemImage: "magnifyingglass",
                                   description: Text("Try a different search or display option."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if useTable {
            tableContent()
        } else {
            singleColumn()
        }
    }

    /// Columns style
    @MainActor
    @available(macOS 13, *)
    func tableContent() -> some View {
        let rows = treeModel.visibleSnapshot.rows

        return Table(rows) {
            TableColumn("Nodes") { row in
                DependencyTreeRowView(row: row, ignoresDepth: ignoresDepth, isSelected: navigation.isSelected(row), onInspect: {
                    navigation.selectFromTree(row.node.pod, rowID: row.id, rows: treeModel.visibleSnapshot.rows)
                }) {
                    expand(row.node)
                }
                .equatable()
                .modifier(DependencyRowActionsModifier(treeModel: treeModel, node: row.node, onInspect: {
                    navigation.selectFromTree($0.pod, rowID: $0.id, rows: treeModel.visibleSnapshot.rows)
                }) {
                    pathAnalysisNode = $0
                })
            }
        }
        .alternatingRowBackgrounds(.enabled)
        .background(TreeScrollBridge(navigation: navigation, useTable: true, request: navigation.scrollRequest))
    }

    /// Single column
    @MainActor func singleColumn() -> some View {
        let rows = treeModel.visibleSnapshot.rows

        return VStack(spacing: 0) {
            DependencyTreeColumnHeader()

            ScrollViewReader { proxy in
                ScrollView {
                    // List，用 LazyVGrid 是为了更好的性能
                    LazyVGrid(
                        columns: [GridItem(.flexible())],
                        alignment: .center,
                        spacing: 0,
                        pinnedViews: []
                    ) {
                        ForEach(rows) { row in
                            DependencyTreeRowView(row: row, ignoresDepth: ignoresDepth, isSelected: navigation.isSelected(row), onInspect: {
                                navigation.selectFromTree(row.node.pod, rowID: row.id, rows: treeModel.visibleSnapshot.rows)
                            }) {
                                expand(row.node)
                            }
                                .equatable()
                                .modifier(DependencyRowActionsModifier(treeModel: treeModel, node: row.node, onInspect: {
                                    navigation.selectFromTree($0.pod, rowID: $0.id, rows: treeModel.visibleSnapshot.rows)
                                }) {
                                    pathAnalysisNode = $0
                                })
                                .id(row.id)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .background(TreeScrollBridge(navigation: navigation, useTable: false, request: navigation.scrollRequest))
                .onChange(of: navigation.scrollRequest) { _, request in
                    guard let request, case let .reveal(id, _) = request.destination else { return }
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: TreeScrollBridge.animationDuration)) {
                        proxy.scrollTo(id)
                    }
                    navigation.acknowledgeScroll(request.sequence)
                }
            }
        }
    }

    private func expand(_ node: TreeNode) {
        withAnimation(.easeInOut(duration: 0.16)) {
            treeModel.toggleExpansion(node: node)
        }
    }
}

private struct DependencyTreeColumnHeader: View {
    var body: some View {
        HStack {
            Text("Nodes")
                .padding(.leading, DependencyTreeGuidesView.disclosureWidth + DependencyTreeGuidesView.contentSpacing)
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }
}

private struct DependencyTreeStatusBar: View {
    let total: Int

    var body: some View {
        HStack {
            Text("Total: \(total)")
                .monospacedDigit()
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

#Preview {
    DependencyTreeView(settings: .shared, treeModel: .init(lockFile: .preview))
}
