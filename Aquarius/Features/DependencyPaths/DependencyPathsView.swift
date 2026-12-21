//
//  DependencyPathsView.swift
//  Aquarius
//
//  Created by Crazy凡 on 2024/10/23.
//

import SwiftUI

struct DependencyPathsView: View {
    @State private var feedback = OperationFeedback()
    @FocusState private var isModuleSearchFocused: Bool

    var pod: Pod

    @State var model: DependencyPathsModel
    @State private var pathSearchQuery = ""
    @State private var filteredPaths: [(offset: Int, path: [String])] = []

    var body: some View {
        HSplitView {
            sidebar
            detail.frame(minWidth: 480)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Toggle(isOn: $model.showsRelatedModulesOnly) {
                    Label("Related Only", systemImage: "link")
                }
                .toggleStyle(.button)
                .labelStyle(.titleAndIcon)
                .fixedSize()
                .help("Show Related Nodes Only")
                .accessibilityLabel("Show Related Nodes Only")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { isModuleSearchFocused = true } label: {
                    Label("Search Modules", systemImage: "magnifyingglass")
                }
                .keyboardShortcut("f", modifiers: .command)
                .help("Search Modules")
                .accessibilityLabel("Search Modules")
                Button {
                    feedback.copy(model.paths.map { $0.joined(separator: "\n") }.joined(separator: "\n- - - - - -\n"))
                } label: {
                    Label("Copy All", systemImage: "doc.on.doc")
                }
                .disabled(model.paths.isEmpty)
                .help("Copy All")
                Button {
                    feedback.copy(model.paths.reduce(into: Set<String>()) { $0.formUnion($1) }.sorted().joined(separator: "\n"))
                } label: {
                    Label("Copy Deduplicated", systemImage: "line.3.horizontal.decrease")
                }
                .disabled(model.paths.isEmpty)
                .help("Copy Deduplicated")
            }
        }
        .modifier(OperationFeedbackModifier(feedback: feedback))
        .onAppear { refreshPaths() }
        .onChange(of: model.paths) { _, _ in refreshPaths() }
        .onChange(of: pathSearchQuery) { _, _ in refreshPaths() }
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
            SearchFieldContainer(text: $model.searchQuery) {
                TextField("Search Modules", text: $model.searchQuery)
                    .textFieldStyle(.plain)
                    .focused($isModuleSearchFocused)
            }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

            Divider()

            sidebarContent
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

                    searchField("Search Paths", text: $pathSearchQuery)
                        .frame(maxWidth: .infinity)

                    if model.isPathSearchLimited || model.loadsAllPaths {
                        Toggle(
                            "Load All Paths",
                            isOn: Binding(
                                get: { model.loadsAllPaths },
                                set: { model.setLoadsAllPaths($0) }
                            )
                        )
                        .toggleStyle(.switch)
                    }

                    if !model.paths.isEmpty {
                        Text(pathSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                             ? "Total: \(model.paths.count) path(s)"
                             : "Total: \(filteredPaths.count) / \(model.paths.count) path(s)")
                            .foregroundColor(.secondary)

                        if model.isPathSearchLimited {
                            Text("Showing the first \(DependencyPathsModel.maxPathCount) shortest paths. Use search to narrow the result.")
                                .foregroundColor(.secondary)
                        }
                    }

                    if model.isLoadingPaths, !model.paths.isEmpty {
                        ProgressView("Loading")
                            .controlSize(.small)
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
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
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

    func searchField(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        SearchFieldContainer(text: text) {
            TextField(title, text: text).textFieldStyle(.plain)
        }
    }

    func refreshPaths() {
        let key = pathSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let paths = model.paths.enumerated().map { (offset: $0.offset, path: $0.element) }
        guard !key.isEmpty else { filteredPaths = paths; return }

        filteredPaths = paths.filter { item in
            item.path.contains { name in
                name.lowercased().contains(key)
            }
        }
    }

    @ViewBuilder
    var detailContent: some View {
        if model.selectedPod == nil {
            ContentUnavailableView("Select a Module", systemImage: "point.3.connected.trianglepath.dotted")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.isLoadingPaths, model.paths.isEmpty {
            ProgressView("Loading")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.paths.isEmpty {
            ContentUnavailableView("No dependency path found", systemImage: "point.3.connected.trianglepath.dotted")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if filteredPaths.isEmpty {
            ContentUnavailableView("No matching paths", systemImage: "magnifyingglass")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(filteredPaths, id: \.offset) { item in
                        pathSection(index: item.offset, path: item.path)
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
