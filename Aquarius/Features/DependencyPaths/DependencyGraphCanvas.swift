import AppKit
import SwiftUI

struct DependencyGraphViewportRequest {
    enum Action { case fit, focus(Int), zoom(Double) }
    let id = UUID()
    let action: Action
}

struct DependencyGraphCanvas: NSViewRepresentable {
    let graph: DependencyGraphSnapshot
    let layout: DependencyGraphLayout
    let selectedIndex: Int
    let request: DependencyGraphViewportRequest?
    let onSelect: (Int) -> Void
    let onScale: (Double) -> Void
    let onCopy: (String) -> Void

    func makeNSView(context: Context) -> GraphScrollView {
        let scroll = GraphScrollView()
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.allowsMagnification = true
        scroll.minMagnification = layout.bands.isEmpty ? 0.12 : 0.02
        scroll.maxMagnification = 2.5
        scroll.backgroundColor = .textBackgroundColor
        scroll.documentView = GraphDocumentView()
        return scroll
    }

    func updateNSView(_ scroll: GraphScrollView, context: Context) {
        guard let document = scroll.documentView as? GraphDocumentView else {
            return
        }
        document.onSelect = onSelect
        document.onCopy = onCopy
        scroll.onScale = onScale
        scroll.minMagnification = layout.bands.isEmpty ? 0.12 : 0.02
        document.update(graph: graph, layout: layout, selectedIndex: selectedIndex)
        if let request, scroll.lastRequestID != request.id {
            scroll.lastRequestID = request.id
            // Wait for SwiftUI to give the native scroll view its actual viewport size.
            DispatchQueue.main.async { [weak scroll] in
                guard let scroll, scroll.lastRequestID == request.id else {
                    return
                }
                scroll.perform(request.action, layout: layout)
            }
        }
    }
}

@MainActor final class GraphScrollView: NSScrollView {
    var lastRequestID: UUID?
    var onScale: ((Double) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        clipsToBounds = true
        configureClipView()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        clipsToBounds = true
        configureClipView()
    }

    private func configureClipView() {
        contentView = GraphClipView()
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(viewportChanged(_:)),
                                               name: NSView.boundsDidChangeNotification, object: contentView)
    }

    @objc private func viewportChanged(_ notification: Notification) {
        if let document = documentView as? GraphDocumentView, document.hasPinnedLayerHeaders {
            document.needsDisplay = true
        }
    }

    override func magnify(with event: NSEvent) {
        super.magnify(with: event)
        documentView?.needsDisplay = true
        onScale?(magnification)
    }

    func perform(_ action: DependencyGraphViewportRequest.Action, layout: DependencyGraphLayout) {
        let viewport = contentView.frame.size
        guard viewport.width > 0, viewport.height > 0 else {
            return
        }
        switch action {
        case .fit:
            let fit = min(viewport.width / layout.size.width, viewport.height / layout.size.height)
            setMagnification(max(minMagnification, min(1, fit)), centeredAt:
                CGPoint(x: layout.size.width / 2, y: layout.size.height / 2))
        case let .focus(index):
            setMagnification(max(0.85, magnification), centeredAt: layout.centers[index])
            center(on: layout.centers[index])
        case let .zoom(factor):
            let visible = documentVisibleRect
            setMagnification(max(minMagnification, min(maxMagnification, magnification * factor)),
                             centeredAt: CGPoint(x: visible.midX, y: visible.midY))
        }
        documentView?.needsDisplay = true
        onScale?(magnification)
    }

    private func center(on point: CGPoint) {
        let visible = documentVisibleRect
        contentView.scroll(to: CGPoint(x: point.x - visible.width / 2, y: point.y - visible.height / 2))
        reflectScrolledClipView(contentView)
    }
}

/// Center a smaller document on each axis while preserving scrolling on larger axes.
@MainActor final class GraphClipView: NSClipView {
    override func scroll(to newOrigin: NSPoint) {
        let proposed = NSRect(origin: newOrigin, size: bounds.size)
        super.scroll(to: constrainBoundsRect(proposed).origin)
    }

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var result = super.constrainBoundsRect(proposedBounds)
        guard let documentView else {
            return result
        }
        let document = documentView.frame
        if proposedBounds.width > document.width {
            result.origin.x = document.minX - (proposedBounds.width - document.width) / 2
        }
        if proposedBounds.height > document.height {
            result.origin.y = document.minY - (proposedBounds.height - document.height) / 2
        }
        return result
    }
}

@MainActor final class GraphDocumentView: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    var onSelect: ((Int) -> Void)?
    var onCopy: ((String) -> Void)?
    private var graph: DependencyGraphSnapshot?
    private var layout: DependencyGraphLayout?
    var hasPinnedLayerHeaders: Bool { !(layout?.bands.isEmpty ?? true) }
    private var selectedIndex = 0
    private var hoverIndex: Int?
    private var neighbors = Set<Int>()
    private var tracking: NSTrackingArea?
    private var dragStart: CGPoint?
    private var scrollStart = CGPoint.zero
    private var didDrag = false
    private var labels: [NSString] = []
    private var edgePaths: [NSBezierPath] = []
    private var arrowPaths: [NSBezierPath] = []
    private var incidentEdges: [[Int]] = []
    private var backgroundEdges = NSBezierPath()
    private var cycleEdges = NSBezierPath()
    private let labelFont = NSFont.systemFont(ofSize: 13)
    private let selectedFont = NSFont.systemFont(ofSize: 13, weight: .semibold)

    func update(graph: DependencyGraphSnapshot, layout: DependencyGraphLayout, selectedIndex: Int) {
        if self.graph !== graph || self.layout?.id != layout.id {
            self.graph = graph
            self.layout = layout
            hoverIndex = nil
            labels = graph.nodes.map { $0.name as NSString }
            prepareEdges(graph: graph, layout: layout)
            setFrameSize(layout.size)
            setAccessibilityRole(.group)
        }
        if self.selectedIndex != selectedIndex {
            hoverIndex = nil
        }
        self.selectedIndex = selectedIndex
        neighbors = graph.neighborhood(of: hoverIndex ?? selectedIndex)
        setAccessibilityLabel(String(localized: "Dependency Graph") + ": " + graph.nodes[selectedIndex].name)
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        if let tracking {
            removeTrackingArea(tracking)
        }
        tracking = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(tracking!)
        super.updateTrackingAreas()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let graph, let layout else {
            return
        }
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
        let focus = hoverIndex ?? selectedIndex
        let scale = enclosingScrollView?.magnification ?? 1
        for band in layout.bands {
            let rect = CGRect(x: band.x, y: 12, width: band.width, height: layout.size.height - 24)
            guard rect.intersects(dirtyRect) else {
                continue
            }
            NSColor.controlBackgroundColor.withAlphaComponent(0.5).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()
        }
        NSColor.secondaryLabelColor.withAlphaComponent(0.09).setStroke()
        backgroundEdges.lineWidth = 0.7
        backgroundEdges.stroke()
        NSColor.systemOrange.withAlphaComponent(0.35).setStroke()
        cycleEdges.lineWidth = 1.2
        cycleEdges.stroke()
        let highlightedEdges = NSBezierPath(), highlightedArrows = NSBezierPath()
        let highlightedCycles = NSBezierPath(), cycleArrows = NSBezierPath()
        for index in incidentEdges[focus] {
            let edge = graph.edges[index]
            let cycle = graph.cycleGroupByNode[edge.from] != nil && graph.cycleGroupByNode[edge.from] == graph.cycleGroupByNode[edge.to]
            (cycle ? highlightedCycles : highlightedEdges).append(edgePaths[index])
            (cycle ? cycleArrows : highlightedArrows).append(arrowPaths[index])
        }
        NSColor.controlAccentColor.withAlphaComponent(0.7).setStroke()
        highlightedEdges.lineWidth = 1.5
        highlightedEdges.stroke()
        NSColor.controlAccentColor.withAlphaComponent(0.7).setFill()
        highlightedArrows.fill()
        NSColor.systemOrange.withAlphaComponent(0.8).setStroke()
        highlightedCycles.lineWidth = 1.5
        highlightedCycles.stroke()
        NSColor.systemOrange.withAlphaComponent(0.8).setFill()
        cycleArrows.fill()
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = .center
        for index in graph.nodes.indices {
            let rect = layout.frame(at: index)
            guard rect.insetBy(dx: -8, dy: -8).intersects(dirtyRect) else {
                continue
            }
            let active = index == focus, selected = index == selectedIndex
            let tint: NSColor = graph.cycleGroupByNode[index] == nil ? .controlAccentColor : .systemOrange
            if layout.bands.isEmpty, scale < 0.6, !active, !selected {
                let diameter = max(8, 5 / scale)
                let dot = NSBezierPath(ovalIn: CGRect(x: rect.midX - diameter / 2, y: rect.midY - diameter / 2, width: diameter, height: diameter))
                (neighbors.contains(index) ? tint.withAlphaComponent(0.75) : NSColor.tertiaryLabelColor).setFill()
                dot.fill()
                continue
            }
            let card = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
            (active || selected ? tint.withAlphaComponent(0.12) : NSColor.controlBackgroundColor).setFill()
            card.fill()
            (active || selected ? tint : NSColor.separatorColor).setStroke()
            card.lineWidth = active || selected ? 1.8 : 0.8
            card.stroke()
            if layout.bands.isEmpty || scale >= 0.45 || active || selected {
                labels[index].draw(in: rect.insetBy(dx: 9, dy: 10), withAttributes: [
                    .font: active || selected ? selectedFont : labelFont,
                    .foregroundColor: active || selected ? tint : NSColor.labelColor,
                    .paragraphStyle: style
                ])
            }
        }
        let visible = enclosingScrollView?.documentVisibleRect ?? bounds
        for band in layout.bands {
            let header = CGRect(x: band.x, y: max(16, visible.minY + 6 / scale),
                                width: band.width, height: 24 / scale)
            guard header.intersects(dirtyRect) else {
                continue
            }
            let title = switch band.role {
            case .start: String(localized: "Start")
            case .target: String(localized: "Target")
            case .other: String(localized: "Other Modules")
            case let .layer(depth): String(localized: "Layer \(depth): \(band.count) modules")
            }
            NSColor.textBackgroundColor.withAlphaComponent(0.95).setFill()
            header.fill()
            (title as NSString).draw(in: header.insetBy(dx: 6, dy: 3 / scale), withAttributes: [
                .font: NSFont.systemFont(ofSize: 11 / scale, weight: .medium),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: style
            ])
        }
    }

    private func prepareEdges(graph: DependencyGraphSnapshot, layout: DependencyGraphLayout) {
        edgePaths = []
        arrowPaths = []
        backgroundEdges = NSBezierPath()
        cycleEdges = NSBezierPath()
        incidentEdges = Array(repeating: [], count: graph.nodes.count)
        for (index, edge) in graph.edges.enumerated() {
            let from = layout.centers[edge.from], to = layout.centers[edge.to]
            let path = NSBezierPath(), arrow = NSBezierPath()
            if edge.from == edge.to {
                path.move(to: CGPoint(x: from.x + 92, y: from.y))
                path.curve(to: CGPoint(x: from.x + 48, y: from.y - 22),
                           controlPoint1: CGPoint(x: from.x + 150, y: from.y - 90),
                           controlPoint2: CGPoint(x: from.x + 100, y: from.y - 100))
            } else if !layout.bands.isEmpty {
                let sameColumn = abs(to.x - from.x) < 1
                let direction: CGFloat = sameColumn || to.x > from.x ? 1 : -1
                let start = CGPoint(x: from.x + direction * 92, y: from.y)
                let end = CGPoint(x: to.x + (sameColumn ? 95 : -direction * 95), y: to.y)
                let offset = sameColumn ? CGFloat(32) : max(24, abs(end.x - start.x) * 0.4)
                path.move(to: start)
                path.curve(to: end, controlPoint1: CGPoint(x: start.x + direction * offset, y: start.y),
                           controlPoint2: CGPoint(x: end.x + (sameColumn ? offset : -direction * offset), y: end.y))
                let angle: CGFloat = sameColumn || direction < 0 ? .pi : 0
                arrow.move(to: end)
                arrow.line(to: CGPoint(x: end.x - 6 * cos(angle - 0.45), y: end.y - 6 * sin(angle - 0.45)))
                arrow.line(to: CGPoint(x: end.x - 6 * cos(angle + 0.45), y: end.y - 6 * sin(angle + 0.45)))
                arrow.close()
            } else {
                let dx = to.x - from.x, dy = to.y - from.y, size = DependencyGraphLayout.nodeSize
                let fromScale = min(abs(dx) > 0.01 ? (size.width / 2) / abs(dx) : 1000,
                                    abs(dy) > 0.01 ? (size.height / 2) / abs(dy) : 1000)
                let toScale = min(abs(dx) > 0.01 ? (size.width / 2 + 3) / abs(dx) : 1000,
                                  abs(dy) > 0.01 ? (size.height / 2 + 3) / abs(dy) : 1000)
                path.move(to: CGPoint(x: from.x + dx * fromScale, y: from.y + dy * fromScale))
                let end = CGPoint(x: to.x - dx * toScale, y: to.y - dy * toScale)
                path.line(to: end)
                let angle = atan2(dy, dx), length: CGFloat = 6
                arrow.move(to: end)
                arrow.line(to: CGPoint(x: end.x - length * cos(angle - 0.45), y: end.y - length * sin(angle - 0.45)))
                arrow.line(to: CGPoint(x: end.x - length * cos(angle + 0.45), y: end.y - length * sin(angle + 0.45)))
                arrow.close()
            }
            edgePaths.append(path)
            arrowPaths.append(arrow)
            backgroundEdges.append(path)
            if graph.cycleGroupByNode[edge.from] != nil, graph.cycleGroupByNode[edge.from] == graph.cycleGroupByNode[edge.to] {
                cycleEdges.append(path)
            }
            incidentEdges[edge.from].append(index)
            if edge.to != edge.from {
                incidentEdges[edge.to].append(index)
            }
        }
    }

    private func node(at point: CGPoint) -> Int? {
        guard let graph, let layout else {
            return nil
        }
        return graph.nodes.indices.first { layout.frame(at: $0).contains(point) }
    }

    override func mouseMoved(with event: NSEvent) {
        let index = node(at: convert(event.locationInWindow, from: nil))
        guard index != hoverIndex else {
            return
        }
        hoverIndex = index
        if let graph {
            neighbors = graph.neighborhood(of: index ?? selectedIndex)
            toolTip = index.map { graph.nodes[$0].name + "\n" + String(localized: "Direct References: \(graph.incoming[$0].count), Dependencies: \(graph.outgoing[$0].count)") }
        }
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hoverIndex = nil
        if let graph {
            neighbors = graph.neighborhood(of: selectedIndex)
        }
        toolTip = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        dragStart = event.locationInWindow
        scrollStart = enclosingScrollView?.contentView.bounds.origin ?? .zero
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart, let scroll = enclosingScrollView else {
            return
        }
        let dx = event.locationInWindow.x - dragStart.x, dy = event.locationInWindow.y - dragStart.y
        if hypot(dx, dy) > 4 {
            didDrag = true
        }
        guard didDrag else {
            return
        }
        scroll.contentView.scroll(to: CGPoint(x: scrollStart.x - dx / scroll.magnification,
                                              y: scrollStart.y + dy / scroll.magnification))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    override func mouseUp(with event: NSEvent) {
        defer { dragStart = nil }
        guard !didDrag, let index = node(at: convert(event.locationInWindow, from: nil)) else {
            return
        }
        onSelect?(index)
    }

    override func keyDown(with event: NSEvent) {
        guard let graph else {
            return
        }
        if event.keyCode == 123 || event.keyCode == 124 {
            let step = event.keyCode == 123 ? -1 : 1
            let index = (selectedIndex + step + graph.nodes.count) % graph.nodes.count
            onSelect?(index)
            if let layout {
                (enclosingScrollView as? GraphScrollView)?.perform(.focus(index), layout: layout)
            }
        } else {
            super.keyDown(with: event)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let index = node(at: convert(event.locationInWindow, from: nil)), let graph else {
            return nil
        }
        let menu = NSMenu()
        let item = NSMenuItem(title: String(localized: "Copy"), action: #selector(copyModule(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = graph.nodes[index].name
        menu.addItem(item)
        return menu
    }

    @objc private func copyModule(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String {
            onCopy?(name)
        }
    }
}
