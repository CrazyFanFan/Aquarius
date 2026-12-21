import AppKit
import Foundation
import Observation
import Darwin
@testable import Aquarius

/// Exercises the real model and native canvas without showing windows or capturing the screen.
@main enum DependencyPathsModelProbe {
    struct Fixture: Decodable {
        struct Edge: Decodable { let from: String; let to: String }
        let levels: [[String]]
        let edges: [Edge]
        let start: String
        let end: String
        var subgraph: DependencySubgraph {
            .init(levels: levels, edges: edges.map { .init(from: $0.from, to: $0.to) })
        }
    }

    @MainActor static func settle(_ model: DependencyPathsModel) async {
        while model.isLoadingRelation || model.isLoadingPaths {
            await withCheckedContinuation { continuation in
                withObservationTracking {
                    _ = model.isLoadingRelation
                    _ = model.isLoadingPaths
                } onChange: { continuation.resume() }
            }
        }
    }

    static func allocatedBytes() -> Int {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return Int(statistics.size_in_use)
    }

    static func fixture(at path: String?) throws -> Fixture {
        if let path { return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: URL(fileURLWithPath: path))) }
        return Fixture(levels: [["Root"], ["A", "B", "C"], ["Hub"], ["End"]],
                       edges: [(.init(from: "Root", to: "A")), .init(from: "Root", to: "B"), .init(from: "Root", to: "C"),
                               .init(from: "A", to: "Hub"), .init(from: "B", to: "Hub"), .init(from: "C", to: "Hub"),
                               .init(from: "Hub", to: "End")], start: "Root", end: "End")
    }

    static func pods(for fixture: Fixture) -> [Pod] {
        let names = Set(fixture.levels.flatMap { $0 }).union([fixture.start, fixture.end])
        var outgoing: [String: [String]] = [:], incoming: [String: [String]] = [:]
        for edge in fixture.edges {
            outgoing[edge.from, default: []].append(edge.to)
            incoming[edge.to, default: []].append(edge.from)
        }
        return names.sorted().map { Pod(name: $0, versionInfo: nil, dependencies: outgoing[$0] ?? [], dependents: incoming[$0] ?? []) }
    }

    @MainActor static func modelTransitions(_ fixture: Fixture) async throws {
        let pods = pods(for: fixture)
        let lookup = Dictionary(uniqueKeysWithValues: pods.map { ($0.name, $0) })
        let model = DependencyPathsModel(startPod: lookup[fixture.start]!, pods: pods, podsByName: lookup)
        model.select(.dependencies, lookup[fixture.end]!)
        await settle(model)
        let graph = model.graphSnapshot!
        precondition(graph.nodes.count == Set(fixture.levels.flatMap { $0 }).count)
        precondition(graph.edges.count == fixture.edges.count)
        precondition(model.paths.isEmpty && !model.isLoadingPaths)
        let layout = try DependencyGraphLayout.make(for: graph)
        let layoutAgain = try DependencyGraphLayout.make(for: graph)
        precondition(layout.centers == layoutAgain.centers)
        precondition(graph.relationshipText() == graph.relationshipText())
        for a in layout.centers.indices {
            precondition(CGRect(origin: .zero, size: layout.size).contains(layout.frame(at: a)))
            for b in 0..<a { precondition(!layout.frame(at: a).intersects(layout.frame(at: b))) }
        }
        model.loadPathPreview()
        await settle(model)
        precondition(!model.paths.isEmpty && model.paths.count <= 20)
        let preview = model.paths, revision = model.pathsRevision
        model.loadPathPreview()
        precondition(!model.isLoadingPaths && model.paths == preview && model.pathsRevision == revision)
        precondition(model.graphSnapshot === graph)
        let other = Pod(name: "UnrelatedProbeModule", versionInfo: nil, dependencies: [], dependents: [])
        model.select(.all, other)
        model.select(.dependencies, lookup[fixture.end]!)
        await settle(model)
        precondition(model.graphSnapshot != nil && model.paths.isEmpty)
        model.loadPathPreview()
        model.cancelPathPreview()
        precondition(!model.isLoadingPaths && model.graphSnapshot != nil)
        model.cancel()
        precondition(model.graphSnapshot == nil && model.summary == nil && model.paths.isEmpty)
        let reverse = DependencyPathsModel(startPod: lookup[fixture.end]!, pods: pods, podsByName: lookup)
        reverse.select(.all, lookup[fixture.start]!)
        await settle(reverse)
        precondition(reverse.graphSnapshot?.nodes.count == graph.nodes.count)
        precondition(reverse.graphSnapshot?.edges.count == graph.edges.count)
        precondition(reverse.candidateGroups.allSatisfy { $0.1.allSatisfy { $0.pod.name != fixture.end } })
        print("PASS modelTransitions: graph only, bounded preview, cache, cancellation, reselection, reverse relation")
    }

    @MainActor static func nativeCanvas(_ graph: DependencyGraphSnapshot, _ layout: DependencyGraphLayout) {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 650),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let scroll = GraphScrollView(frame: CGRect(x: 0, y: 0, width: 900, height: 650))
        scroll.allowsMagnification = true; scroll.minMagnification = 0.12; scroll.maxMagnification = 2.5
        let document = GraphDocumentView()
        scroll.documentView = document
        window.contentView = scroll
        var selection: Int?
        document.onSelect = { selection = $0 }
        document.update(graph: graph, layout: layout, selectedIndex: graph.mostReferencedIndex)
        scroll.layoutSubtreeIfNeeded()
        scroll.perform(.focus(graph.mostReferencedIndex), layout: layout)
        precondition(scroll.documentVisibleRect.contains(layout.centers[graph.mostReferencedIndex]))
        let click = document.convert(layout.centers[graph.mostReferencedIndex], to: nil)
        func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                               clickCount: 1, pressure: 1)!
        }
        document.mouseDown(with: event(.leftMouseDown, click))
        document.mouseUp(with: event(.leftMouseUp, click))
        precondition(selection == graph.mostReferencedIndex)
        let menu = document.menu(for: event(.rightMouseDown, click))!
        precondition(menu.items.first?.representedObject as? String == graph.nodes[graph.mostReferencedIndex].name)
        let origin = scroll.contentView.bounds.origin
        document.mouseDown(with: event(.leftMouseDown, click))
        document.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: click.x + 25, y: click.y + 30)))
        document.mouseUp(with: event(.leftMouseUp, CGPoint(x: click.x + 25, y: click.y + 30)))
        precondition(scroll.contentView.bounds.origin != origin)
        func checkCentering() {
            let center = document.convert(CGPoint(x: document.bounds.midX, y: document.bounds.midY), to: scroll.contentView)
            let visible = scroll.contentView.bounds
            let message = "CENTER_CHECK scale=\(scroll.magnification) clip=\(type(of: scroll.contentView)) frame=\(document.frame) docbounds=\(document.bounds) clipbounds=\(visible) converted=\(center) constrained=\(scroll.contentView.constrainBoundsRect(visible))\n"
            FileHandle.standardError.write(Data(message.utf8))
            if document.frame.width <= visible.width {
                precondition(abs(center.x - visible.midX) < 1, "Small graph must be horizontally centered")
            }
            if document.frame.height <= visible.height {
                precondition(abs(center.y - visible.midY) < 1, "Small graph must be vertically centered")
            }
        }
        for _ in 0..<24 { scroll.perform(.zoom(0.8), layout: layout) }
        precondition(scroll.magnification == scroll.minMagnification)
        checkCentering()
        let viewport = scroll.contentView.frame.size
        let mixedScale = (viewport.width / layout.size.width + viewport.height / layout.size.height) / 2
        scroll.setMagnification(mixedScale, centeredAt: layout.centers[graph.mostReferencedIndex])
        checkCentering()
        scroll.contentView.scroll(to: CGPoint(x: 100_000, y: 100_000))
        checkCentering()
        let mixedBounds = scroll.contentView.bounds
        if document.frame.width > mixedBounds.width {
            precondition(mixedBounds.minX >= document.frame.minX - 1)
            precondition(mixedBounds.maxX <= document.frame.maxX + 1)
        }
        if document.frame.height > mixedBounds.height {
            precondition(mixedBounds.minY >= document.frame.minY - 1)
            precondition(mixedBounds.maxY <= document.frame.maxY + 1)
        }
        scroll.setFrameSize(CGSize(width: 1_100, height: 850))
        scroll.layoutSubtreeIfNeeded()
        checkCentering()
        for _ in 0..<40 { scroll.perform(.zoom(1.25), layout: layout) }
        precondition(scroll.magnification == scroll.maxMagnification)
        scroll.perform(.fit, layout: layout)
        precondition(scroll.magnification > 0 && scroll.magnification <= 1)
        checkCentering()
        scroll.perform(.focus(graph.mostReferencedIndex), layout: layout)
        precondition(scroll.magnification >= 0.85)
        precondition(scroll.documentVisibleRect.contains(layout.centers[graph.mostReferencedIndex]))
        let visible = scroll.documentVisibleRect
        let width = Int(ceil(visible.width)), height = Int(ceil(visible.height))
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        let cg = context.cgContext
        cg.translateBy(x: 0, y: CGFloat(height))
        cg.scaleBy(x: 1, y: -1)
        cg.translateBy(x: -visible.minX, y: -visible.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        let drawBegan = DispatchTime.now().uptimeNanoseconds
        document.draw(visible)
        let drawMilliseconds = Double(DispatchTime.now().uptimeNanoseconds - drawBegan) / 1e6
        let warmBegan = DispatchTime.now().uptimeNanoseconds
        for _ in 0..<4 { document.draw(visible) }
        let warmMilliseconds = Double(DispatchTime.now().uptimeNanoseconds - warmBegan) / 4e6
        NSGraphicsContext.restoreGraphicsState()
        var coloredSamples = 0
        for y in stride(from: 0, to: height, by: 12) {
            for x in stride(from: 0, to: width, by: 12) {
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                   max(color.redComponent, color.greenComponent, color.blueComponent) - min(color.redComponent, color.greenComponent, color.blueComponent) > 0.08 {
                    coloredSamples += 1
                }
            }
        }
        precondition(coloredSamples > 0)
        print("PASS nativeCanvas: click, context copy, drag, zoom bounds, fit, focus, small-axis centering, resize, draw=\(drawMilliseconds)ms warm=\(warmMilliseconds)ms; window not shown; no image saved")
    }

    @MainActor static func allocation(_ id: String, _ fixture: Fixture) async throws {
        for (variant, input) in [("control", Fixture(levels: [["Root"], ["End"]], edges: [.init(from: "Root", to: "End")], start: "Root", end: "End")), ("stress", fixture)] {
            let pods = pods(for: input), names = Set(input.levels.flatMap { $0 })
            let lookup = Dictionary(uniqueKeysWithValues: pods.map { ($0.name, $0) })
            let graph = lookup.mapValues(\.dependencies)
            let demand = names.count, sizing = id == "allocation-3" ? input.levels.count : input.edges.count
            let before = allocatedBytes()
            let summary = try DependencyPathsModel.summarizeRelation(from: input.start, to: input.end, graph: graph)!
            let snapshot = try DependencyGraphSnapshot(subgraph: summary.subgraph, from: input.start, to: input.end)
            let layout = try DependencyGraphLayout.make(for: snapshot)
            let model = DependencyPathsModel(startPod: lookup[input.start]!, pods: pods, podsByName: lookup)
            model.select(.dependencies, lookup[input.end]!)
            await settle(model)
            precondition(model.paths.isEmpty)
            model.loadPathPreview()
            await settle(model)
            let observed = max(0, allocatedBytes() - before)
            let bound = 2 * 1024 * 1024 + names.count * 1024 + input.edges.count * 128
            precondition(observed <= bound)
            precondition(snapshot.nodes.count == names.count && snapshot.edges.count == input.edges.count)
            precondition(layout.centers.count == names.count && model.paths.count <= 20)
            let event: [String: Any] = ["id": id, "variant": variant, "test": "Tests/DependencyPathsModelProbe.swift/graphAllocation",
                "demand": demand, "sizing": sizing, "metric": "bytes", "observed": observed, "status": "completed"]
            print("UT_ALLOCATION " + String(data: try JSONSerialization.data(withJSONObject: event), encoding: .utf8)!)
        }
    }

    @MainActor static func main() async throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let mode = arguments.first ?? "all"
        let input = try fixture(at: arguments.count > 1 ? arguments[1] : nil)
        if mode.hasPrefix("allocation-") { try await allocation(mode, input); return }
        let before = allocatedBytes(), began = DispatchTime.now().uptimeNanoseconds
        let snapshot = try DependencyGraphSnapshot(subgraph: input.subgraph, from: input.start, to: input.end)
        let layout = try DependencyGraphLayout.make(for: snapshot)
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6
        let allocated = max(0, allocatedBytes() - before)
        if snapshot.nodes.count == 173 {
            precondition(snapshot.edges.count == 1615 && snapshot.cycleGroups.isEmpty)
            let selected = snapshot.index(named: "LarkContainer")!
            precondition(snapshot.incoming[selected].count == 116 && snapshot.outgoing[selected].count == 2)
        }
        try await modelTransitions(input)
        nativeCanvas(snapshot, layout)
        print("PASS actualGraph: nodes=\(snapshot.nodes.count) edges=\(snapshot.edges.count) snapshot_layout_ms=\(elapsed) retained_bytes=\(allocated)")
    }
}
