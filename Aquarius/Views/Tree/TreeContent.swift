//
//  TreeContent.swift
//  Aquarius
//
//  Created by Crazy凡 on 2020/1/5.
//  Copyright © 2020 Crazy凡. All rights reserved.
//

import SwiftUI

struct TreeContent: View {
    @Environment(\.colorScheme) var colorScheme

    @ObservedObject var settings: AppSettings
    @Bindable var treeData: TreeData

    @State private var isFullVersionShow: Bool = false
    @State private var relationNode: TreeNode?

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
        VStack(spacing: 0) {
            blockingTips().animation(.easeInOut, value: treeData.copyResult)

            PageMenu(treeData: treeData) // Top operation bar

            Divider()

            TreeListContent(
                treeData: treeData,
                useTable: settings.useNewListStyle,
                ignoresDepth: settings.isIgnoreNodeDeep,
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
        .frame(minWidth: 700, minHeight: 400, alignment: .center)
    }
}

private struct TreeListContent: View {
    @Bindable var treeData: TreeData
    let useTable: Bool
    let ignoresDepth: Bool
    @Binding var relationNode: TreeNode?

    var body: some View {
        if useTable {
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
                NodeViewInfoHelper.nameAndCount(
                    row,
                    isIgnoreNodeDeep: ignoresDepth
                )
                .frame(minHeight: 32)
                .background {
                    NodeTreeGuides(guides: ignoresDepth ? [] : row.guides)
                }
                .padding(.horizontal, 6)
                .modifier(NodeViewModifier(treeData: treeData, node: row.node) {
                    relationNode = $0
                })
            }

            TableColumn("Version") { row in
                NodeViewInfoHelper.version(row.node)
            }
            .width(ideal: 60, max: 220)
        }
        .alternatingRowBackgrounds(.enabled)
    }

    /// Single column
    @MainActor func singleColumn() -> some View {
        let rows = treeData.visibleSnapshot.rows

        return VStack(spacing: 0) {
            TreeColumnHeader()

            ScrollView {
                // List，用 LazyVGrid 是为了更好的性能
                LazyVGrid(
                    columns: [GridItem(.flexible())],
                    alignment: .center,
                    spacing: 0,
                    pinnedViews: []
                ) {
                    ForEach(rows) { row in
                        NodeView(row: row, ignoresDepth: ignoresDepth)
                            .equatable()
                            .modifier(NodeViewModifier(treeData: treeData, node: row.node) {
                                relationNode = $0
                            })
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
    }
}

private struct TreeColumnHeader: View {
    var body: some View {
        HStack {
            Text("Nodes")
                .padding(.leading, 22)
            Spacer()
            Text("Version")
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
