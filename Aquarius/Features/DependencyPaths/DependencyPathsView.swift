//
//  RelationView.swift
//  Aquarius
//
//  Created by Crazy凡 on 2024/10/23.
//

import SwiftUI

struct RelationView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var feedback = OperationFeedback()
    @FocusState private var isModuleSearchFocused: Bool

    var pod: Pod

    @State var data: RelationTreeData
    @State private var pathSearchKey = ""
    @State private var filteredPaths: [(offset: Int, path: [String])] = []

    var body: some View {
        VStack(spacing: 0) {
            AuxiliaryPageHeader(title: "Dependency Paths", onClose: { dismiss() }) {
                Button { isModuleSearchFocused = true } label: { Image(systemName: "magnifyingglass") }
                    .keyboardShortcut("f", modifiers: .command)
                    .help("Search Modules")
                    .accessibilityLabel("Search Modules")
                Toggle("Show Related Nodes Only", isOn: $data.associatedOnly)
                    .toggleStyle(.checkbox)
                Button("Copy All") {
                    feedback.copy(data.paths.map { $0.joined(separator: "\n") }.joined(separator: "\n- - - - - -\n"))
                }
                .disabled(data.paths.isEmpty)
                Button("Copy Deduplicated") {
                    feedback.copy(data.paths.reduce(into: Set<String>()) { $0.formUnion($1) }.sorted().joined(separator: "\n"))
                }
                .disabled(data.paths.isEmpty)
            }
            .padding(.horizontal, 16)
            Divider()
            HSplitView {
                sidebar
                detail.frame(minWidth: 480)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .layoutPriority(1)

        }
        .modifier(FeedbackOverlay(feedback: feedback))
        .onAppear { refreshPaths() }
        .onChange(of: data.paths) { _, _ in refreshPaths() }
        .onChange(of: pathSearchKey) { _, _ in refreshPaths() }
        .onDisappear { data.cancel() }
        .frame(
            minWidth: 800,
            minHeight: 560,
            alignment: .center
        )
    }
}

private extension RelationView {
    var sidebar: some View {
        VStack(spacing: 0) {
            SearchFieldChrome(text: $data.searchKey) {
                TextField("Search Modules", text: $data.searchKey)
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
        if data.showNames.allSatisfy(\.1.isEmpty) {
            ContentUnavailableView("No Modules", systemImage: "magnifyingglass")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(data.showNames, id: \.group) { group in
                        if !group.1.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                (Text(LocalizedStringKey(group.0.rawValue)) + Text(": \(group.1.count)"))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .padding(.horizontal, 12)

                                ForEach(group.1, id: \.pod) { node in
                                    RelationCandidateRow(node: node, isSelected: data.selected === node.pod) {
                                        data.select(group.0, node.pod)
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

                if data.selected != nil {
                    if let summary = data.summary {
                        summaryView(summary)
                    }

                    searchField("Search Paths", text: $pathSearchKey)
                        .frame(maxWidth: .infinity)

                    if data.isPathSearchLimited || data.loadsAllPaths {
                        Toggle(
                            "Load All Paths",
                            isOn: Binding(
                                get: { data.loadsAllPaths },
                                set: { data.setLoadsAllPaths($0) }
                            )
                        )
                        .toggleStyle(.switch)
                    }

                    if !data.paths.isEmpty {
                        Text(pathSearchKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                             ? "Total: \(data.paths.count) path(s)"
                             : "Total: \(filteredPaths.count) / \(data.paths.count) path(s)")
                            .foregroundColor(.secondary)

                        if data.isPathSearchLimited {
                            Text("Showing the first \(RelationTreeData.maxPathCount) shortest paths. Use search to narrow the result.")
                                .foregroundColor(.secondary)
                        }
                    }

                    if data.isReleationLoading, !data.paths.isEmpty {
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
        if let selected = data.selected {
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

    func summaryView(_ summary: RelationSummary) -> some View {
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
        SearchFieldChrome(text: text) {
            TextField(title, text: text).textFieldStyle(.plain)
        }
    }

    func refreshPaths() {
        let key = pathSearchKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let paths = data.paths.enumerated().map { (offset: $0.offset, path: $0.element) }
        guard !key.isEmpty else { filteredPaths = paths; return }

        filteredPaths = paths.filter { item in
            item.path.contains { name in
                name.lowercased().contains(key)
            }
        }
    }

    @ViewBuilder
    var detailContent: some View {
        if data.selected == nil {
            ContentUnavailableView("Select a Module", systemImage: "point.3.connected.trianglepath.dotted")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if data.isReleationLoading, data.paths.isEmpty {
            ProgressView("Loading")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if data.paths.isEmpty {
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

private struct RelationCandidateRow: View {
    let node: (pod: Pod, indices: Set<String.Index>?)
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            NodeViewInfoHelper.name(node)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .padding(.horizontal, 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(RowHighlight(isSelected: isSelected))
        .padding(.horizontal, 8)
    }
}
