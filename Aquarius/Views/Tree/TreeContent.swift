//
//  TreeContent.swift
//  Aquarius
//
//  Created by Crazy凡 on 2020/1/5.
//  Copyright © 2020 Crazy凡. All rights reserved.
//

import SwiftUI

struct TreeContent: View {
    @ObservedObject var settings: AppSettings
    @Bindable var treeData: TreeData

    @State private var relationNode: TreeNode?
    @State private var navigation: TreeNavigation

    init(settings: AppSettings, treeData: TreeData, initialSelection: Pod? = nil) {
        self.settings = settings
        self.treeData = treeData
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

        if treeData.isLockLoadFailed {
            Text("""
            Failed to parse Podfile.lock.
            Check the files for conflicts or other formatting exceptions.
            """)
        } else {
            mainContent() // main content
        }
    }
}

private extension TreeContent {
    @MainActor func mainContent() -> some View {
        HSplitView {
            TreePane(
                treeData: treeData, useTable: settings.useNewListStyle,
                ignoresDepth: settings.isIgnoreNodeDeep,
                navigation: navigation, relationNode: $relationNode
            )
                .frame(minWidth: 380, idealWidth: 470, maxWidth: .infinity)

            ModuleInspector(treeData: treeData, pod: navigation.selection?.pod,
                            canGoBack: navigation.canGoBack, onGoBack: {
                navigation.goBack(rows: treeData.visibleSnapshot.rows,
                                  pods: treeData.nameToPodCache, useTable: settings.useNewListStyle)
            }) { pod in
                navigation.inspect(pod, rows: treeData.visibleSnapshot.rows)
            } onShowRelation: { node in
                relationNode = node
            }
            .frame(minWidth: 280, idealWidth: 320, maxWidth: 360)
            .onAppear {
                navigation.reconcile(rows: treeData.visibleSnapshot.rows, pods: treeData.nameToPodCache)
            }
            .onChange(of: treeData.visibleSnapshot.rows.first?.id) { _, _ in
                navigation.reconcile(rows: treeData.visibleSnapshot.rows, pods: treeData.nameToPodCache)
            }
            .onChange(of: treeData.lockFile.url) { _, _ in
                navigation.reset()
            }
        }
        .sheet(isPresented: $treeData.isPodspecViewShow) {
            PodspecView(podspec: treeData.podspec)
        }
        .sheet(item: $relationNode) { node in
            RelationView(
                pod: node.pod,
                data: .init(
                    start: node.pod,
                    pods: treeData.lock?.pods ?? [],
                    nameToPodCache: treeData.nameToPodCache
                )
            )
        }
        .searchable(text: $treeData.searchKey) {
            if !treeData.searchSuggestions.isEmpty {
                ForEach(treeData.searchSuggestions, id: \.self) { node in
                    NodeViewInfoHelper.name(node).searchCompletion(node.pod.name)
                }
            }
        }
        .navigationTitle(treeData.lockFile.url.deletingLastPathComponent().lastPathComponent)
        .navigationSubtitle("Podfile.lock")
        .frame(minHeight: 400, alignment: .center)
    }

}

struct TreePane: View {
    @Environment(\.colorScheme) var colorScheme
    @Bindable var treeData: TreeData
    let useTable: Bool
    let ignoresDepth: Bool
    let navigation: TreeNavigation
    @Binding var relationNode: TreeNode?

    var body: some View {
        VStack(spacing: 0) {
            blockingTips().animation(.easeInOut, value: treeData.copyResult)

            PageMenu(treeData: treeData) // Top operation bar

            Divider()

            TreeListContent(
                treeData: treeData,
                useTable: useTable,
                ignoresDepth: ignoresDepth,
                navigation: navigation,
                relationNode: $relationNode
            )

            Divider()
            TreeStatusBar(total: treeData.visibleSnapshot.rootCount)
        }
        .overlay(alignment: .top) {
            floatingTips()
                .padding(.top, 8)
                .animation(.easeInOut, value: treeData.copyResult)
        }
    }
}

private struct TreeListContent: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var treeData: TreeData
    let useTable: Bool
    let ignoresDepth: Bool
    let navigation: TreeNavigation
    @Binding var relationNode: TreeNode?

    var body: some View {
        if treeData.visibleSnapshot.rows.isEmpty, treeData.lock == nil {
            ProgressView("Loading").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if treeData.visibleSnapshot.rows.isEmpty {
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
        let rows = treeData.visibleSnapshot.rows

        return Table(rows) {
            TableColumn("Nodes") { row in
                NodeView(row: row, ignoresDepth: ignoresDepth, isSelected: navigation.isSelected(row), onInspect: {
                    navigation.selectFromTree(row.node.pod, rowID: row.id, rows: treeData.visibleSnapshot.rows)
                }) {
                    expand(row.node)
                }
                .equatable()
                .modifier(NodeViewModifier(treeData: treeData, node: row.node, onInspect: {
                    navigation.selectFromTree($0.pod, rowID: $0.id, rows: treeData.visibleSnapshot.rows)
                }) {
                    relationNode = $0
                })
            }
        }
        .alternatingRowBackgrounds(.enabled)
        .background(TreeScrollBridge(navigation: navigation, useTable: true, request: navigation.scrollRequest))
    }

    /// Single column
    @MainActor func singleColumn() -> some View {
        let rows = treeData.visibleSnapshot.rows

        return VStack(spacing: 0) {
            TreeColumnHeader()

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
                            NodeView(row: row, ignoresDepth: ignoresDepth, isSelected: navigation.isSelected(row), onInspect: {
                                navigation.selectFromTree(row.node.pod, rowID: row.id, rows: treeData.visibleSnapshot.rows)
                            }) {
                                expand(row.node)
                            }
                                .equatable()
                                .modifier(NodeViewModifier(treeData: treeData, node: row.node, onInspect: {
                                    navigation.selectFromTree($0.pod, rowID: $0.id, rows: treeData.visibleSnapshot.rows)
                                }) {
                                    relationNode = $0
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
            treeData.onSelected(node: node)
        }
    }
}

private struct TreeColumnHeader: View {
    var body: some View {
        HStack {
            Text("Nodes")
                .padding(.leading, NodeTreeGuides.disclosureWidth + NodeTreeGuides.contentSpacing)
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }
}

private struct TreeStatusBar: View {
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
    TreeContent(settings: .shared, treeData: .init(lockFile: .preview))
}
