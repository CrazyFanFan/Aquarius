//
//  DependencyPathsView.swift
//  Aquarius
//
//  Created by Crazy凡 on 2024/10/23.
//

import SwiftUI

struct DependencyPathsView: View {
    @State private var feedback = OperationFeedback()

    var pod: Pod

    @State private var model: DependencyPathsModel
    @State private var pathSearchQuery = ""
    @State private var displayMode = DependencyRelationDisplayMode.network
    @State private var matrixOrder = DependencyMatrixLayout.Order.references
    @State private var filteredResult: DependencyPathFilterResult?

    init(pod: Pod, model: DependencyPathsModel) {
        self.pod = pod
        _model = State(initialValue: model)
    }

    private var filterKey: DependencyPathFilterKey {
        DependencyPathFilterKey(revision: model.pathsRevision,
                                query: pathSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    private var isFilteringPaths: Bool {
        !filterKey.query.isEmpty && !model.paths.isEmpty && filteredResult?.key != filterKey
    }

    var body: some View {
        HSplitView {
            sidebar
            detail.frame(minWidth: 480)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(ModuleSearchModifier(query: $model.searchQuery))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if displayMode != .paths {
                    CopyToolbarButton(title: "Relations", help: "Copy Graph Relationships") {
                        if let graph = model.graphSnapshot {
                            feedback.copy(graph.relationshipText())
                        }
                    }.disabled(model.graphSnapshot == nil)
                } else {
                    CopyToolbarButton(title: "Paths", help: "Copy Loaded Shortest Paths") {
                        feedback.copy(model.paths.map { $0.joined(separator: "\n") }.joined(separator: "\n- - - - - -\n"))
                    }.disabled(model.paths.isEmpty)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                CopyToolbarButton(title: "Modules", help: displayMode != .paths ? "Copy Unique Module Names" : "Copy Module Names from Loaded Paths") {
                    if displayMode != .paths, let graph = model.graphSnapshot {
                        feedback.copy(graph.moduleNamesText())
                    } else {
                        feedback.copy(model.paths.reduce(into: Set<String>()) { $0.formUnion($1) }.sorted().joined(separator: "\n"))
                    }
                }.disabled(displayMode != .paths ? model.graphSnapshot == nil : model.paths.isEmpty)
            }
        }
        .modifier(OperationFeedbackModifier(feedback: feedback))
        .task(id: filterKey) {
            let key = filterKey
            guard !key.query.isEmpty else {
                filteredResult = nil
                return
            }
            let paths = model.paths
            let worker = Task.detached(priority: .userInitiated) {
                try DependencyPathSearch.matchingIndices(in: paths, query: key.query)
            }
            do {
                let indices = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                guard !Task.isCancelled, filterKey == key else {
                    return
                }
                filteredResult = DependencyPathFilterResult(key: key, indices: indices)
            } catch {}
        }
        .onChange(of: displayMode) { _, mode in
            if mode == .paths {
                model.loadPathPreview()
            } else {
                model.cancelPathPreview()
            }
        }
        .onChange(of: model.graphSnapshot?.id) { _, _ in
            if displayMode == .paths {
                model.loadPathPreview()
            }
        }
        .onDisappear { model.cancel() }
        .frame(
            minWidth: 800,
            minHeight: 520,
            alignment: .center
        )
    }
}

private extension DependencyPathsView {
    var sidebar: some View {
        VStack(spacing: 0) {
            HStack {
                Toggle(isOn: $model.showsRelatedModulesOnly) {
                    Label("Related Only", systemImage: "link")
                }
                .toggleStyle(.button)
                .labelStyle(.titleAndIcon)
                .controlSize(.small)
                .help("Show Related Nodes Only")
                .accessibilityLabel("Show Related Nodes Only")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Divider()
            sidebarContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 240, idealWidth: 280, maxWidth: 360)
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    var sidebarContent: some View {
        if model.candidateGroups.allSatisfy(\.1.isEmpty) {
            ContentUnavailableView("No Modules", systemImage: "magnifyingglass")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(model.candidateGroups, id: \.group) { group in
                        if !group.1.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                (Text(LocalizedStringKey(group.0.rawValue)) + Text(": \(group.1.count)"))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .padding(.horizontal, 12)

                                ForEach(group.1, id: \.pod) { node in
                                    DependencyPathCandidateRow(node: node, isSelected: model.selectedPod === node.pod) {
                                        model.select(group.0, node.pod)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 10)
            }
        }
    }

    var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                detailTitle

                if model.selectedPod != nil {
                    if let summary = model.summary {
                        summaryView(summary)
                    }

                    HStack(spacing: 10) {
                        Picker("Relation View", selection: $displayMode) {
                            Text("Layered").tag(DependencyRelationDisplayMode.layered)
                            Text("Network").tag(DependencyRelationDisplayMode.network)
                            Text("Matrix").tag(DependencyRelationDisplayMode.matrix)
                            Text("Shortest Paths").tag(DependencyRelationDisplayMode.paths)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(minWidth: 260)
                        if displayMode == .matrix {
                            Picker("Matrix Order", selection: $matrixOrder) {
                                Text("Most Referenced First").tag(DependencyMatrixLayout.Order.references)
                                Text("Module Name").tag(DependencyMatrixLayout.Order.name)
                            }.labelsHidden().frame(width: 170)
                        }
                    }
                    .controlSize(.small)

                    if displayMode == .paths {
                        NativeSearchField(text: $pathSearchQuery, prompt: "Search Paths")
                            .frame(minHeight: 28)
                        if model.isLoadingPaths || isFilteringPaths {
                            ProgressView(model.isLoadingPaths ? LocalizedStringKey("Loading") : LocalizedStringKey("Filtering Paths"))
                                .controlSize(.small)
                        }
                        if !model.paths.isEmpty {
                            Text(filterKey.query.isEmpty || isFilteringPaths
                                 ? "Total: \(model.paths.count) path(s)"
                                 : "Total: \(filteredResult?.indices.count ?? 0) / \(model.paths.count) path(s)")
                                .foregroundStyle(.secondary)
                        }
                        if model.didReachPathWorkLimit {
                            Text("Path preview reached its computation limit. Use the graph to inspect the complete relation.")
                                .font(.caption).foregroundStyle(.secondary)
                        } else if model.isPathSearchLimited {
                            Text("Showing the first \(DependencyPathsModel.maxPathCount) shortest paths. Use search to narrow the result.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)

            detailContent
                .layoutPriority(0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    var detailTitle: some View {
        if let selected = model.selectedPod {
            Text("The connection between **\(pod.name)** and **\(selected.name)** is as follows")
                .font(.body)
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Select a module on the left to inspect its connection with \(pod.name).")
                .font(.body)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    func summaryView(_ summary: DependencyPathSummary) -> some View {
        HStack(spacing: 12) {
            summaryItem("Subgraph Nodes", value: summary.nodeCount)
            summaryItem("Subgraph Edges", value: summary.edgeCount)
            summaryItem("Shortest Depth", value: summary.shortestDepth)
            if let graph = model.graphSnapshot {
                summaryItem("Cycles", value: graph.cycleGroups.count)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(InformationPanelModifier())
    }

    func summaryItem(_ title: LocalizedStringKey, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
            Text("\(value)")
                .font(.headline)
                .foregroundColor(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    var detailContent: some View {
        if model.selectedPod == nil {
            ContentUnavailableView("Select a Module", systemImage: "point.3.connected.trianglepath.dotted")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.isLoadingRelation {
            ProgressView("Loading").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if displayMode != .paths, let graph = model.graphSnapshot {
            DependencyGraphView(graph: graph, feedback: feedback,
                                presentation: displayMode == .matrix ? .matrix : displayMode == .layered ? .layered : .network,
                                matrixOrder: matrixOrder).id(graph.id)
        } else if model.isLoadingPaths, model.paths.isEmpty {
            ProgressView("Loading")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.paths.isEmpty, model.didReachPathWorkLimit {
            ContentUnavailableView("Path Preview Limit Reached", systemImage: "point.3.connected.trianglepath.dotted",
                                   description: Text("Use the dependency graph to inspect the complete relation."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.paths.isEmpty {
            ContentUnavailableView("No dependency path found", systemImage: "point.3.connected.trianglepath.dotted")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if isFilteringPaths {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !filterKey.query.isEmpty, filteredResult?.indices.isEmpty != false {
            ContentUnavailableView("No matching paths", systemImage: "magnifyingglass")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if filterKey.query.isEmpty {
                        ForEach(model.paths.indices, id: \.self) { index in
                            pathSection(index: index, path: model.paths[index])
                        }
                    } else {
                        ForEach(filteredResult?.indices ?? [], id: \.self) { index in
                            pathSection(index: index, path: model.paths[index])
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    func pathSection(index: Int, path: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Path: \(index + 1), Count: \(path.count) (↓)")
                    .font(.headline)
                    .foregroundColor(.secondary)

                Spacer()

                Button("Copy") {
                    feedback.copy(path.joined(separator: "\n"))
                }
                .buttonStyle(.borderless)
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(path, id: \.self) { name in
                    Text(name)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                        .selectionDisabled(false)
                        .contextMenu {
                            Button("Copy") {
                                feedback.copy(name)
                            }
                        }

                    Divider()
                }
            }
        }
        .padding(.top, 8)
    }
}

private struct DependencyPathFilterKey: Equatable {
    let revision: Int
    let query: String
}

private struct DependencyPathFilterResult {
    let key: DependencyPathFilterKey
    let indices: [Int]
}

private enum DependencyRelationDisplayMode: Hashable { case network, layered, matrix, paths }

private struct DependencyPathCandidateRow: View {
    let node: (pod: Pod, indices: Set<String.Index>?)
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            ModuleNameView(name: node.pod.name, matchIndices: node.indices)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .padding(.horizontal, 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(RowHighlightModifier(isSelected: isSelected))
        .padding(.horizontal, 8)
    }
}
