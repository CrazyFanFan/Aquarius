import SwiftUI

struct ModuleInspector: View {
    @Bindable var treeData: TreeData
    let pod: Pod?
    let canGoBack: Bool
    let onGoBack: () -> Void
    let onInspect: (Pod) -> Void
    let onShowRelation: (TreeNode) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: onGoBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 22, height: 26)
                }
                .buttonStyle(.borderless)
                .disabled(!canGoBack)
                .help("Back to Previous Module")
                .accessibilityLabel("Back to Previous Module")
                .keyboardShortcut("[", modifiers: .command)
                Text("Module Details")
                    .font(.callout.weight(.semibold))
                Spacer()
            }
            .padding(.horizontal, 20)
            .frame(height: 43)

            Divider()

            if let selected = pod {
                // Use the current model after the submodule display mode changes.
                let rootName = String(selected.name.split(separator: "/").first ?? "")
                let pod = treeData.nameToPodCache[selected.name]
                    ?? treeData.nameToPodCache[rootName] ?? selected
                let lock = treeData.lock

                ModuleInspectorHeader(pod: pod)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        ModuleInspectorActions(treeData: treeData, pod: pod) {
                            onShowRelation(TreeNode(deep: 0, pod: pod))
                        }

                        Divider()

                        ModuleInspectorSource(name: rootName, lock: lock)

                        ModuleInspectorRelations(
                            title: "Dependencies", emptyText: "No direct dependencies",
                            names: pod.successors, treeData: treeData, onInspect: onInspect
                        )

                        Divider()

                        ModuleInspectorRelations(
                            title: "Dependents", emptyText: "No direct dependents",
                            names: pod.predecessors, treeData: treeData, onInspect: onInspect
                        )
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(pod.name)
            } else {
                ContentUnavailableView(
                    "Select a Module",
                    systemImage: "shippingbox",
                    description: Text("Select a row to inspect its dependencies and source.")
                )
                .frame(maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .top) {
            InspectorCopyStatus(treeData: treeData)
                .padding(.top, 44)
                .padding(.horizontal, 12)
        }
    }
}

private struct ModuleInspectorHeader: View {
    let pod: Pod

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(pod.name)
                .font(.title3.weight(.semibold))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            NodeViewInfoHelper.versionTag(pod.info?.version)

            HStack(spacing: 16) {
                Text("Dependencies: \(pod.successors.count)")
                Text("Dependents: \(pod.predecessors.count)")
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }
}

private struct ModuleInspectorActions: View {
    let treeData: TreeData
    let pod: Pod
    let onShowRelation: () -> Void

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                ForEach(DependencyCopyAction.allCases.prefix(2)) { action in
                    copyButton(action)
                }
            }
            GridRow {
                ForEach(DependencyCopyAction.allCases.suffix(2)) { action in
                    copyButton(action)
                }
            }
            GridRow {
                Button { treeData.showPodspec(of: pod) } label: {
                    Label("Show Podspec", systemImage: "doc.text")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(!hasPodspecSource)
                Button(action: onShowRelation) {
                    Label("Dependency Paths", systemImage: "point.3.connected.trianglepath.dotted")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .lineLimit(1)
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func copyButton(_ action: DependencyCopyAction) -> some View {
        Button { copy(action.strategy) } label: {
            Label { Text(action.title()) } icon: { Image(systemName: action.symbol) }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .help(Text(action.title()))
    }

    private var hasPodspecSource: Bool {
        let root = String(pod.name.split(separator: "/").first ?? "")
        guard let lock = treeData.lock else { return false }
        return lock.externalSources[root] != nil || lock.specRepos.contains { $0.pods.contains(root) }
    }

    private func copy(_ strategy: TreeData.CopyingStrategy) {
        treeData.cancelCurrentCopyTask(reportsCancellation: false)
        treeData.startCopyStatus(with: pod, and: strategy, isImpact: false, origin: .inspector)
    }
}

private struct InspectorCopyStatus: View {
    let treeData: TreeData

    var body: some View {
        if treeData.copyOrigin == .inspector {
            if treeData.isCopying {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Copying...")
                    Spacer()
                    Button("Cancel Copy") { treeData.cancelCurrentCopyTask() }
                }
                .font(.caption)
                .padding(10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
            } else if let result = treeData.copyResult {
                VStack(spacing: 6) {
                    switch result {
                    case .string, .copied: StatusToast(message: Text("Copied"))
                    case .cancelled: StatusToast(message: Text("Copy cancelled"), symbol: "minus.circle")
                    case let .failure(message): StatusToast(message: Text(message), isError: true)
                    case let .file(url):
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Saved to Cache File").font(.callout.weight(.medium))
                            HStack {
                                Button("Open") { NSWorkspace.shared.open(url) }
                                Button("Show in Finder") { NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "") }
                                Button("Close") { treeData.copyResult = nil }
                            }.controlSize(.small)
                        }
                        .padding(10)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .task(id: result) {
                    switch result {
                    case .string, .copied, .cancelled:
                        do { try await Task.sleep(for: .seconds(3)) }
                        catch { return }
                        if treeData.copyResult == result { treeData.copyResult = nil }
                    default: break
                    }
                }
            }
        }
    }
}

private struct ModuleInspectorSource: View {
    let name: String
    let lock: PodfileLock?

    var body: some View {
        if let lock {
            let external = lock.externalSources[name] ?? [:]
            let checkout = lock.checkoutOptions[name] ?? [:]
            let repo = lock.specRepos.first { $0.pods.contains(name) }?.repo

            VStack(alignment: .leading, spacing: 10) {
                Text("Source").font(.callout.weight(.semibold))
                if let path = external[":path"] {
                    ModuleInspectorSourceField(title: "Local Path", value: path)
                } else if let git = checkout[":git"] ?? external[":git"] {
                    ModuleInspectorSourceField(title: "Git", value: git)
                } else if let repo {
                    ModuleInspectorSourceField(title: "Spec Repository", value: repo)
                } else {
                    Text("Source unavailable").font(.caption).foregroundStyle(.secondary)
                }
                if let branch = external[":branch"] ?? checkout[":branch"] {
                    ModuleInspectorSourceField(title: "Branch", value: branch)
                }
                if let tag = checkout[":tag"] ?? external[":tag"] {
                    ModuleInspectorSourceField(title: "Tag", value: tag)
                }
                if let commit = checkout[":commit"] ?? external[":commit"] {
                    ModuleInspectorSourceField(title: "Commit", value: commit)
                }
            }
        }
    }
}

private struct ModuleInspectorSourceField: View {
    let title: LocalizedStringKey
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).foregroundStyle(.secondary)
            Text(value)
                .textSelection(.enabled)
                .lineLimit(3)
                .help(value)
        }
        .font(.caption)
    }
}

private struct ModuleInspectorRelations: View {
    let title: LocalizedStringKey
    let emptyText: LocalizedStringKey
    let names: [String]
    let treeData: TreeData
    let onInspect: (Pod) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title).font(.callout.weight(.semibold))
                Text(names.count, format: .number)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
            }

            if names.isEmpty {
                Text(emptyText).font(.caption).foregroundStyle(.secondary)
            }

            LazyVStack(spacing: 0) {
                ForEach(names, id: \.self) { name in
                    let pod = treeData.nameToPodCache[name]
                    Button {
                        if let pod { onInspect(pod) }
                    } label: {
                        HStack(spacing: 6) {
                            Text(name).lineLimit(1).help(name).layoutPriority(1)
                            Spacer(minLength: 0)
                            NodeViewInfoHelper.versionTag(pod?.info?.version)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.tertiary)
                        }
                        .font(.system(size: 12))
                        .frame(minHeight: NodeTreeGuides.rowHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .modifier(RowHighlight(isSelected: false))
                    .disabled(pod == nil)
                }
            }
        }
    }
}
