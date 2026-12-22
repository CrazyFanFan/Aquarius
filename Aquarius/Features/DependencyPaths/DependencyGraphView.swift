import SwiftUI

enum DependencyGraphPresentation { case network, layered, matrix }

struct DependencyGraphView: View {
    let graph: DependencyGraphSnapshot
    let feedback: OperationFeedback
    let presentation: DependencyGraphPresentation
    let matrixOrder: DependencyMatrixLayout.Order
    @State private var layout: DependencyGraphLayout?
    @State private var layeredLayout: DependencyGraphLayout?
    @State private var selectedIndex: Int
    @State private var searchQuery = ""
    @State private var matches: [Int] = []
    @State private var scale = 1.0
    @State private var viewportRequest: DependencyGraphViewportRequest?
    @State private var showsInspector = false
    @State private var matrix: DependencyMatrixLayout

    init(graph: DependencyGraphSnapshot, feedback: OperationFeedback, presentation: DependencyGraphPresentation = .network,
         matrixOrder: DependencyMatrixLayout.Order = .references) {
        self.graph = graph
        self.feedback = feedback
        self.presentation = presentation
        self.matrixOrder = matrixOrder
        _selectedIndex = State(initialValue: graph.mostReferencedIndex)
        _matrix = State(initialValue: DependencyMatrixLayout(graph: graph, order: matrixOrder))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                NativeSearchField(text: $searchQuery, prompt: "Find a Module in the Graph", onNavigate: navigate)
                    .frame(minWidth: 140)
                if !searchQuery.isEmpty {
                    Text("Matches: \(matches.count)").font(.caption).foregroundStyle(.secondary)
                }
                Button { viewportRequest = .init(action: .zoom(0.8)) } label: {
                    Image(systemName: "minus.magnifyingglass")
                }.help("Zoom Out")
                Text(scale, format: .percent.precision(.fractionLength(0)))
                    .font(.caption.monospacedDigit()).frame(minWidth: 40)
                Button { viewportRequest = .init(action: .zoom(1.25)) } label: {
                    Image(systemName: "plus.magnifyingglass")
                }.help("Zoom In")
                Button("Fit") { viewportRequest = .init(action: .fit) }.help("Fit the Entire Graph")
                Button { viewportRequest = .init(action: .focus(selectedIndex)) } label: {
                    Image(systemName: "scope")
                }.help("Focus the Selected Module")
            }
            .controlSize(.small)
            .padding(.horizontal, 12).padding(.vertical, 10)
            Divider()
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    if presentation == .matrix {
                        DependencyMatrixCanvas(graph: graph, layout: matrix, selectedIndex: selectedIndex,
                                               request: viewportRequest, onSelect: { selectedIndex = $0 },
                                               onScale: { scale = $0 }, onCopy: feedback.copy)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let layout = presentation == .layered ? layeredLayout : layout {
                        DependencyGraphCanvas(graph: graph, layout: layout, selectedIndex: selectedIndex,
                                              request: viewportRequest, onSelect: { selectedIndex = $0 },
                                              onScale: { scale = $0 }, onCopy: feedback.copy)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ProgressView("Arranging Modules")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if geometry.size.width >= 760 {
                        Divider()
                        DependencyGraphInspector(graph: graph, selectedIndex: selectedIndex,
                                                 onSelect: focus, onCopy: feedback.copy)
                            .frame(width: 260)
                    }
                }
            }
            if presentation == .matrix {
                HStack(spacing: 12) {
                    Label("Direct Dependency", systemImage: "square.fill").foregroundStyle(.tint)
                    if !graph.cycleGroups.isEmpty {
                        Label("Within a Cycle", systemImage: "square.fill").foregroundStyle(.orange)
                    }
                    Spacer(minLength: 0)
                    Text("Rows Reference Columns").foregroundStyle(.secondary)
                }
                .font(.caption).padding(.horizontal, 10).padding(.vertical, 6)
            }
            Divider()
            HStack(spacing: 10) {
                Text(graph.nodes[selectedIndex].name).fontWeight(.medium).lineLimit(1)
                Text("Direct References: \(graph.incoming[selectedIndex].count), Dependencies: \(graph.outgoing[selectedIndex].count)")
                    .foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 4)
                Button { showsInspector.toggle() } label: { Image(systemName: "info.circle") }
                    .buttonStyle(.borderless).help("Module Details")
                    .popover(isPresented: $showsInspector) {
                        DependencyGraphInspector(graph: graph, selectedIndex: selectedIndex,
                                                 onSelect: focus, onCopy: feedback.copy)
                            .frame(width: 320, height: 520)
                    }
            }
            .font(.caption).padding(10)
        }
        .onChange(of: searchQuery) { _, query in
            matches = graph.matchingNodes(query)
            if matches.count == 1 {
                focus(matches[0])
            }
        }
        .onChange(of: presentation) { _, value in
            viewportRequest = .init(action: value == .network ? .focus(selectedIndex) : .fit)
        }
        .onChange(of: matrixOrder) { _, order in
            matrix = DependencyMatrixLayout(graph: graph, order: order)
            viewportRequest = .init(action: .fit)
        }
        .task(id: graph.id) {
            if presentation != .network {
                viewportRequest = .init(action: .fit)
            }
            let worker = Task.detached(priority: .userInitiated) {
                try (network: DependencyGraphLayout.make(for: graph), layered: DependencyLayeredLayout.make(for: graph))
            }
            do {
                let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled else {
                    return
                }
                layout = result.network
                layeredLayout = result.layered
                if presentation == .network {
                    viewportRequest = .init(action: .focus(selectedIndex))
                }
            } catch {}
        }
    }

    private func focus(_ index: Int) {
        selectedIndex = index
        viewportRequest = .init(action: .focus(index))
    }

    private func navigate(_ step: Int) {
        guard !matches.isEmpty else {
            return
        }
        let current = matches.firstIndex(of: selectedIndex) ?? (step > 0 ? -1 : 0)
        focus(matches[(current + step + matches.count) % matches.count])
    }
}

private struct DependencyGraphInspector: View {
    let graph: DependencyGraphSnapshot
    let selectedIndex: Int
    let onSelect: (Int) -> Void
    let onCopy: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    Text(graph.nodes[selectedIndex].name).font(.headline).textSelection(.enabled)
                    Spacer(minLength: 8)
                    Button { onCopy(graph.nodes[selectedIndex].name) } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.borderless).help("Copy Module Name")
                }
                HStack {
                    DependencyGraphCount(title: "Direct References", count: graph.incoming[selectedIndex].count)
                    DependencyGraphCount(title: "Direct Dependencies", count: graph.outgoing[selectedIndex].count)
                }
                if let group = graph.cycleGroupByNode[selectedIndex] {
                    Label("Cycle: \(graph.cycleGroups[group].count) modules", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption).foregroundStyle(.orange)
                }
                DependencyGraphNeighbors(title: "Direct Dependencies", graph: graph,
                                         indices: graph.outgoing[selectedIndex], onSelect: onSelect)
                Divider()
                DependencyGraphNeighbors(title: "Referenced By", graph: graph,
                                         indices: graph.incoming[selectedIndex], onSelect: onSelect)
                Divider()
                Text("Counts refer to this relation graph.").font(.caption).foregroundStyle(.secondary)
            }.padding(14)
        }
        .background(.background)
    }
}

private struct DependencyGraphCount: View {
    let title: LocalizedStringKey
    let count: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(count, format: .number).font(.title2.weight(.semibold))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DependencyGraphNeighbors: View {
    let title: LocalizedStringKey
    let graph: DependencyGraphSnapshot
    let indices: [Int]
    let onSelect: (Int) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            if indices.isEmpty {
                Text("None").font(.caption).foregroundStyle(.secondary)
            }
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(indices, id: \.self) { index in
                    Button { onSelect(index) } label: {
                        Text(graph.nodes[index].name).lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).help(graph.nodes[index].name)
                }
            }
        }
    }
}
