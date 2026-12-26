import AppKit
import Darwin
import Foundation
import Observation
import SwiftUI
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
        if let path {
            return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        }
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
            for b in 0 ..< a {
                precondition(!layout.frame(at: a).intersects(layout.frame(at: b)))
            }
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
        let dragX: CGFloat = origin.x <= 0 ? -25 : 25
        document.mouseDown(with: event(.leftMouseDown, click))
        document.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: click.x + dragX, y: click.y + 30)))
        document.mouseUp(with: event(.leftMouseUp, CGPoint(x: click.x + dragX, y: click.y + 30)))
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
        for _ in 0 ..< 24 {
            scroll.perform(.zoom(0.8), layout: layout)
        }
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
        scroll.setFrameSize(CGSize(width: 1100, height: 850))
        scroll.layoutSubtreeIfNeeded()
        checkCentering()
        for _ in 0 ..< 40 {
            scroll.perform(.zoom(1.25), layout: layout)
        }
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
        for _ in 0 ..< 4 {
            document.draw(visible)
        }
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

    @MainActor static func nativeMatrix(_ graph: DependencyGraphSnapshot) {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 650),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let workspace = MatrixWorkspaceView(frame: CGRect(x: 0, y: 0, width: 900, height: 650))
        window.contentView = workspace
        let matrix = DependencyMatrixLayout(graph: graph)
        let scroll = workspace.scroll, document = workspace.document
        var selection: Int?
        document.onSelect = { selection = $0 }
        workspace.update(graph: graph, layout: matrix, selectedIndex: graph.mostReferencedIndex)
        workspace.layoutSubtreeIfNeeded()
        scroll.perform(.fit, layout: matrix.viewport)
        precondition(scroll.magnification >= scroll.minMagnification && scroll.magnification <= 1)
        let edge = graph.edges.first!
        let row = matrix.positions[edge.from], column = matrix.positions[edge.to]
        let frame = matrix.frame(row: row, column: column)
        let point = CGPoint(x: frame.midX, y: frame.midY)
        func event(_ type: NSEvent.EventType, in view: NSView, at point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        document.mouseDown(with: event(.leftMouseDown, in: document, at: point))
        document.mouseUp(with: event(.leftMouseUp, in: document, at: point))
        precondition(selection == edge.to, "Cells must select the dependency column, not the referencing row")
        document.mouseMoved(with: event(.mouseMoved, in: document, at: point))
        precondition(document.hoverRow == row && document.hoverColumn == column)
        precondition(document.toolTip!.contains(graph.nodes[edge.from].name) && document.toolTip!.contains(graph.nodes[edge.to].name))
        let menu = document.menu(for: event(.rightMouseDown, in: document, at: point))!
        precondition(menu.items.first?.representedObject as? String == graph.nodes[edge.to].name)
        let rowPoint = workspace.rowHeader.convert(point, from: document)
        let columnPoint = workspace.columnHeader.convert(point, from: document)
        workspace.rowHeader.mouseDown(with: event(.leftMouseDown, in: workspace.rowHeader,
                                                  at: CGPoint(x: workspace.rowHeader.bounds.midX, y: rowPoint.y)))
        precondition(selection == edge.from)
        workspace.columnHeader.mouseDown(with: event(.leftMouseDown, in: workspace.columnHeader,
                                                     at: CGPoint(x: columnPoint.x, y: workspace.columnHeader.bounds.midY)))
        precondition(selection == edge.to)
        workspace.columnHeader.mouseMoved(with: event(.mouseMoved, in: workspace.columnHeader,
                                                      at: CGPoint(x: columnPoint.x, y: workspace.columnHeader.bounds.midY)))
        precondition(document.hoverColumn == column && document.hoverRow == nil)
        precondition(workspace.columnHeader.toolTip!.contains(graph.nodes[edge.to].name))
        let alphabetic = DependencyMatrixLayout(graph: graph, order: .name)
        workspace.update(graph: graph, layout: alphabetic, selectedIndex: edge.to)
        precondition(document.selectedIndex == edge.to && document.matrix!.nodes == alphabetic.nodes)
        precondition(document.graph === graph && document.hoverColumn == nil)
        scroll.perform(.focus(edge.to), layout: alphabetic.viewport)
        precondition(scroll.documentVisibleRect.contains(alphabetic.viewport.centers[edge.to]))
        func checkHeaders() {
            let p = alphabetic.viewport.centers[edge.to]
            let native = scroll.contentView.convert(p, from: document)
            let row = workspace.rowHeader.convert(p, from: document)
            let column = workspace.columnHeader.convert(p, from: document)
            let expectedY = (native.y - scroll.contentView.bounds.minY) * scroll.magnification + scroll.contentView.frame.minY
            let expectedX = (native.x - scroll.contentView.bounds.minX) * scroll.magnification + scroll.contentView.frame.minX
            precondition(abs(row.y - expectedY) < 1, "Fixed row header must match the magnified screen position")
            precondition(abs(column.x - expectedX) < 1, "Fixed column header must match the magnified screen position")
        }
        checkHeaders()
        let fixedRow = workspace.rowHeader.frame, fixedColumn = workspace.columnHeader.frame
        let start = alphabetic.viewport.centers[edge.to]
        let origin = scroll.contentView.bounds.origin
        document.mouseDown(with: event(.leftMouseDown, in: document, at: start))
        let down = document.convert(start, to: nil)
        let dragged = NSEvent.mouseEvent(with: .leftMouseDragged, location: CGPoint(x: down.x - 30, y: down.y + 30),
                                         modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        document.mouseDragged(with: dragged)
        document.mouseUp(with: dragged)
        precondition(scroll.contentView.bounds.origin != origin || graph.nodes.count < 30)
        precondition(workspace.rowHeader.frame == fixedRow && workspace.columnHeader.frame == fixedColumn)
        checkHeaders()
        for _ in 0 ..< 36 {
            scroll.perform(.zoom(0.8), layout: alphabetic.viewport)
        }
        precondition(scroll.magnification == scroll.minMagnification)
        scroll.contentView.scroll(to: CGPoint(x: 100_000, y: 100_000))
        let visible = scroll.documentVisibleRect
        precondition(abs(visible.midX - document.bounds.midX) < 1 && abs(visible.midY - document.bounds.midY) < 1)
        workspace.setFrameSize(CGSize(width: 600, height: 480))
        workspace.layoutSubtreeIfNeeded()
        checkHeaders()
        scroll.perform(.fit, layout: alphabetic.viewport)
        let drawRect = scroll.documentVisibleRect
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 650,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        let cg = context.cgContext
        cg.translateBy(x: 0, y: 650)
        cg.scaleBy(x: scroll.magnification, y: -scroll.magnification)
        cg.translateBy(x: -drawRect.minX, y: -drawRect.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        let began = DispatchTime.now().uptimeNanoseconds
        document.draw(drawRect)
        let drawMilliseconds = Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6
        let warmBegan = DispatchTime.now().uptimeNanoseconds
        for _ in 0 ..< 4 {
            document.draw(drawRect)
        }
        let warmMilliseconds = Double(DispatchTime.now().uptimeNanoseconds - warmBegan) / 4e6
        NSGraphicsContext.restoreGraphicsState()
        var colored = false
        for y in stride(from: 0, to: 650, by: 3) where !colored {
            for x in stride(from: 0, to: 900, by: 3) {
                if let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                   max(c.redComponent, c.greenComponent, c.blueComponent) - min(c.redComponent, c.greenComponent, c.blueComponent) > 0.08 {
                    colored = true; break
                }
            }
        }
        precondition(colored, "Sparse dependency cells must actually draw")
        // Execute both native header drawing paths with no screen capture or output image.
        let headerBitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 650,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: headerBitmap)
        workspace.rowHeader.draw(workspace.rowHeader.bounds)
        workspace.columnHeader.draw(workspace.columnHeader.bounds)
        NSGraphicsContext.restoreGraphicsState()
        window.contentView = nil
        print("PASS nativeMatrix: endpoint selection, fixed headers, hover, context copy, sorting identity, drag, zoom, focus, fit, centering, resize, draw=\(drawMilliseconds)ms warm=\(warmMilliseconds)ms; window not shown; no image saved")
    }

    @MainActor static func nativeMatrixLifecycle(_ graph: DependencyGraphSnapshot) {
        weak var released: MatrixWorkspaceView?
        let matrix = DependencyMatrixLayout(graph: graph)
        for _ in 0 ..< 8 {
            autoreleasepool {
                let workspace = MatrixWorkspaceView(frame: CGRect(x: 0, y: 0, width: 600, height: 480))
                released = workspace
                workspace.update(graph: graph, layout: matrix, selectedIndex: graph.mostReferencedIndex)
                workspace.layoutSubtreeIfNeeded()
                workspace.scroll.perform(.fit, layout: matrix.viewport)
            }
            precondition(released == nil, "Matrix callbacks and viewport observer must not retain a closed workspace")
        }
        print("PASS nativeMatrixLifecycle: 8 workspaces released including native headers, scroll observer and callbacks")
    }

    private struct MatrixHostingContent: View {
        let graph: DependencyGraphSnapshot
        let layout: DependencyMatrixLayout
        let request: DependencyGraphViewportRequest

        var body: some View {
            VStack(spacing: 0) {
                Text("Matrix Hosting Header").frame(height: 80)
                GeometryReader { _ in
                    HStack(spacing: 0) {
                        DependencyMatrixCanvas(graph: graph, layout: layout, selectedIndex: graph.mostReferencedIndex,
                                               request: request, onSelect: { _ in }, onScale: { _ in }, onCopy: { _ in })
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        Text("Inspector").frame(width: 260)
                    }
                }
                Text("Matrix Hosting Footer").frame(height: 30)
            }
        }
    }

    @MainActor static func hostedMatrix(_ graph: DependencyGraphSnapshot) async {
        _ = NSApplication.shared
        let matrix = DependencyMatrixLayout(graph: graph)
        let request = DependencyGraphViewportRequest(action: .fit)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1200, height: 850),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: MatrixHostingContent(graph: graph, layout: matrix, request: request))
        window.contentView = host
        for _ in 0 ..< 4 {
            host.layoutSubtreeIfNeeded()
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        }
        func workspace(in view: NSView) -> MatrixWorkspaceView? {
            if let result = view as? MatrixWorkspaceView {
                return result
            }
            for child in view.subviews {
                if let result = workspace(in: child) {
                    return result
                }
            }
            return nil
        }
        let native = workspace(in: host)!
        func checkDrawingBounds() {
            native.layoutSubtreeIfNeeded()
            for view in [native as NSView, native.rowHeader, native.columnHeader] {
                let actual = view.visibleRect
                precondition(actual.minX >= view.bounds.minX - 0.5 && actual.minY >= view.bounds.minY - 0.5)
                precondition(actual.maxX <= view.bounds.maxX + 0.5 && actual.maxY <= view.bounds.maxY + 0.5,
                             "Native matrix headers must not draw into the graph, toolbar, inspector or footer")
            }
            let visible = native.scroll.documentVisibleRect
            let point = native.document.convert(CGPoint(x: visible.midX, y: visible.midY), to: host)
            precondition(host.bounds.contains(point))
            let allocated = host.convert(native.bounds, from: native)
            precondition(allocated.minY >= 80 - 0.5 && allocated.maxY <= host.bounds.height - 30 + 0.5)
        }
        checkDrawingBounds()
        let scroll = native.scroll
        let visible = scroll.documentVisibleRect
        precondition(visible.width >= matrix.viewport.size.width - 1 && visible.height >= matrix.viewport.size.height - 1,
                     "Initial fit must use the final header and viewport layout")
        native.perform(.focus(graph.mostReferencedIndex), layout: matrix)
        checkDrawingBounds()
        precondition(scroll.documentVisibleRect.contains(matrix.viewport.centers[graph.mostReferencedIndex]))
        host.setFrameSize(CGSize(width: 900, height: 650))
        host.layoutSubtreeIfNeeded()
        native.perform(.fit, layout: matrix)
        checkDrawingBounds()
        window.contentView = nil
        print("PASS hostedMatrix: SwiftUI native drawing stays inside allocated canvas and axis bounds; final viewport fit, focus, resize; hidden window, no image saved")
    }

    private struct GraphHostingContent: View {
        let graph: DependencyGraphSnapshot
        let layout: DependencyGraphLayout
        let request: DependencyGraphViewportRequest
        let onSelect: (Int) -> Void

        var body: some View {
            VStack(spacing: 0) {
                Text("Graph Hosting Header").frame(height: 80)
                GeometryReader { _ in
                    HStack(spacing: 0) {
                        DependencyGraphCanvas(graph: graph, layout: layout, selectedIndex: graph.mostReferencedIndex,
                                              request: request, onSelect: onSelect, onScale: { _ in }, onCopy: { _ in })
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        Text("Inspector").frame(width: 260)
                    }
                }
                Text("Graph Hosting Footer").frame(height: 30)
            }
        }
    }

    @MainActor static func hostedGraphSwitch(_ graph: DependencyGraphSnapshot, network: DependencyGraphLayout,
                                             layered: DependencyGraphLayout) async {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1200, height: 850),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        var selection: Int?
        let select: (Int) -> Void = { selection = $0 }
        let host = NSHostingView(rootView: GraphHostingContent(graph: graph, layout: network,
                                                               request: .init(action: .focus(graph.mostReferencedIndex)), onSelect: select))
        window.contentView = host
        func settle() async {
            for _ in 0 ..< 4 {
                host.layoutSubtreeIfNeeded()
                await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
            }
        }
        func findDocument(_ view: NSView) -> GraphDocumentView? {
            if let document = view as? GraphDocumentView {
                return document
            }
            for child in view.subviews {
                if let document = findDocument(child) {
                    return document
                }
            }
            return nil
        }
        await settle()
        let document = findDocument(host)!
        precondition(document.frame.size == network.size)
        host.rootView = GraphHostingContent(graph: graph, layout: layered, request: .init(action: .fit), onSelect: select)
        await settle()
        precondition(findDocument(host) === document, "Changing graph style must reuse the native document")
        precondition(document.frame.size == layered.size, "Same graph identity must still refresh different layouts")
        let scroll = document.enclosingScrollView as! GraphScrollView
        precondition(scroll.minMagnification == 0.02)
        let point = document.convert(layered.centers[graph.mostReferencedIndex], to: nil)
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        document.mouseDown(with: event(.leftMouseDown))
        document.mouseUp(with: event(.leftMouseUp))
        precondition(selection == graph.mostReferencedIndex)
        document.mouseMoved(with: event(.mouseMoved))
        precondition(document.toolTip!.contains(graph.nodes[graph.mostReferencedIndex].name))
        let menu = document.menu(for: event(.rightMouseDown))!
        precondition(menu.items.first?.representedObject as? String == graph.nodes[graph.mostReferencedIndex].name)
        host.rootView = GraphHostingContent(graph: graph, layout: network,
                                            request: .init(action: .focus(graph.mostReferencedIndex)), onSelect: select)
        await settle()
        precondition(findDocument(host) === document && document.frame.size == network.size)
        precondition(scroll.minMagnification == 0.12 && scroll.documentVisibleRect.contains(network.centers[graph.mostReferencedIndex]))
        let allocated = host.convert(scroll.bounds, from: scroll)
        precondition(allocated.minY >= 80 - 0.5 && allocated.maxY <= host.bounds.height - 30 + 0.5)
        window.contentView = nil
        print("PASS hostedGraphSwitch: same graph and native document switch network/layered/network; new layout hit testing, copy, hover, focus, clipped viewport; hidden window, no image saved")
    }

    @MainActor static func nativeLayeredCanvas(_ graph: DependencyGraphSnapshot, _ layout: DependencyGraphLayout) {
        nativeCanvas(graph, layout)
        precondition(layout.bands.map(\.count).reduce(0, +) == graph.nodes.count)
        print("PASS nativeLayeredCanvas: layered curves/bands drawn; native pan, zoom, fit, focus, copy, centering and resize passed")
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
            try print("UT_ALLOCATION " + String(data: JSONSerialization.data(withJSONObject: event), encoding: .utf8)!)
        }
    }

    static func matrixAllocation(_ id: String, _ fixture: Fixture) throws {
        for (variant, input) in [("control", Fixture(levels: [["Root"], ["End"]], edges: [.init(from: "Root", to: "End")], start: "Root", end: "End")), ("stress", fixture)] {
            let snapshot = try DependencyGraphSnapshot(subgraph: input.subgraph, from: input.start, to: input.end)
            let demand = snapshot.outgoing.reduce(0) { $0 + $1.count }
            let sizing = snapshot.nodes.count * snapshot.nodes.count
            let before = allocatedBytes()
            let matrix = DependencyMatrixLayout(graph: snapshot)
            let sorted = DependencyMatrixLayout(graph: snapshot, order: .name)
            let observed = max(0, allocatedBytes() - before)
            // Linear storage for both retained orderings, never an N*N array of empty cells.
            let bound = 128 * 1024 + snapshot.nodes.count * 256 + demand * 128
            precondition(observed <= bound && matrix.cellCount == demand && sorted.cellCount == demand)
            precondition(matrix.nodes.count == snapshot.nodes.count && sorted.viewport.centers.count == snapshot.nodes.count)
            let event: [String: Any] = ["id": id, "variant": variant, "test": "Tests/DependencyPathsModelProbe.swift/matrixAllocation",
                                        "demand": demand, "sizing": sizing, "metric": "bytes", "observed": observed, "status": "completed"]
            try print("UT_ALLOCATION " + String(data: JSONSerialization.data(withJSONObject: event), encoding: .utf8)!)
            withExtendedLifetime((matrix, sorted)) {}
        }
    }

    @MainActor static func layeredAllocation(_ ids: [String], _ fixture: Fixture) throws {
        _ = NSApplication.shared
        _ = NSFont.systemFont(ofSize: 13)
        for (variant, input) in [("control", Fixture(levels: [["Root"], ["End"]], edges: [.init(from: "Root", to: "End")], start: "Root", end: "End")), ("stress", fixture)] {
            let graph = try DependencyGraphSnapshot(subgraph: input.subgraph, from: input.start, to: input.end)
            for id in ids {
                try autoreleasepool {
                    let before = allocatedBytes()
                    let layout = try DependencyLayeredLayout.make(for: graph)
                    let matrix = DependencyMatrixLayout(graph: graph)
                    let document = GraphDocumentView()
                    document.update(graph: graph, layout: layout, selectedIndex: graph.mostReferencedIndex)
                    let observed = max(0, allocatedBytes() - before)
                    let bound = 2 * 1024 * 1024 + graph.nodes.count * 1024 + graph.edges.count * 1024
                    precondition(observed <= bound)
                    precondition(layout.centers.count == graph.nodes.count && layout.bands.map(\.count).reduce(0, +) == graph.nodes.count)
                    precondition(matrix.cellCount <= graph.edges.count && document.frame.size == layout.size)
                    let event: [String: Any] = ["id": id, "variant": variant, "test": "Tests/DependencyPathsModelProbe.swift/layeredAllocation",
                                                "demand": graph.nodes.count, "sizing": graph.edges.count, "metric": "bytes", "observed": observed, "status": "completed"]
                    try print("UT_ALLOCATION " + String(data: JSONSerialization.data(withJSONObject: event), encoding: .utf8)!)
                    withExtendedLifetime((layout, matrix, document)) {}
                }
            }
        }
    }

    @MainActor static func main() async throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let mode = arguments.first ?? "all"
        let input = try fixture(at: arguments.count > 1 && arguments[1] != "-" ? arguments[1] : nil)
        if mode == "layout-allocation-batch" {
            try layeredAllocation(Array(arguments.dropFirst(2)), input); return
        }
        if mode.hasPrefix("allocation-") {
            try await allocation(mode, input); return
        }
        if mode.hasPrefix("matrix-allocation-") {
            try matrixAllocation(String(mode.dropFirst(7)), input); return
        }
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
        let layeredBegan = DispatchTime.now().uptimeNanoseconds
        let layered = try DependencyLayeredLayout.make(for: snapshot)
        let layeredMilliseconds = Double(DispatchTime.now().uptimeNanoseconds - layeredBegan) / 1e6
        nativeLayeredCanvas(snapshot, layered)
        await hostedGraphSwitch(snapshot, network: layout, layered: layered)
        nativeMatrix(snapshot)
        nativeMatrixLifecycle(snapshot)
        await hostedMatrix(snapshot)
        print("PASS actualLayeredGraph: nodes=\(snapshot.nodes.count) edges=\(snapshot.edges.count) bands=\(layered.bands.count) layout_ms=\(layeredMilliseconds)")
        try matrixAllocation("matrix-retained-storage", input)
        print("PASS actualGraph: nodes=\(snapshot.nodes.count) edges=\(snapshot.edges.count) snapshot_layout_ms=\(elapsed) retained_bytes=\(allocated)")
    }
}
