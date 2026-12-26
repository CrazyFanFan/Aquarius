import AppKit
import SwiftUI

struct DependencyMatrixCanvas: NSViewRepresentable {
    let graph: DependencyGraphSnapshot
    let layout: DependencyMatrixLayout
    let selectedIndex: Int
    let request: DependencyGraphViewportRequest?
    let onSelect: (Int) -> Void
    let onScale: (Double) -> Void
    let onCopy: (String) -> Void

    func makeNSView(context: Context) -> MatrixWorkspaceView { MatrixWorkspaceView() }

    func updateNSView(_ workspace: MatrixWorkspaceView, context: Context) {
        workspace.document.onSelect = onSelect
        workspace.document.onCopy = onCopy
        workspace.onScale = onScale
        workspace.update(graph: graph, layout: layout, selectedIndex: selectedIndex)
        let scroll = workspace.scroll
        if let request, scroll.lastRequestID != request.id {
            scroll.lastRequestID = request.id
            DispatchQueue.main.async { [weak workspace] in
                guard let workspace, workspace.scroll.lastRequestID == request.id else {
                    return
                }
                workspace.perform(request.action, layout: layout)
            }
        }
    }
}

/// Headers live outside the magnified document so names remain readable and fixed during scrolling.
@MainActor final class MatrixWorkspaceView: NSView {
    override var isFlipped: Bool { true }
    let scroll = GraphScrollView()
    let document = MatrixDocumentView()
    let rowHeader = MatrixAxisView(isColumn: false)
    let columnHeader = MatrixAxisView(isColumn: true)
    private let corner = NSTextField(labelWithString: "#")
    private let selectionLabel = NSTextField(labelWithString: "")
    var onScale: ((Double) -> Void)?
    private var showsNames = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // Native views may draw outside their bounds when hosted by SwiftUI.
        // Each header must clip independently so its background cannot cover the canvas.
        clipsToBounds = true
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.02
        scroll.maxMagnification = 2.5
        scroll.backgroundColor = .textBackgroundColor
        scroll.documentView = document
        scroll.contentView.postsBoundsChangedNotifications = true
        scroll.onScale = { [weak self] scale in
            self?.refreshHeaders()
            self?.onScale?(scale)
        }
        document.onHover = { [weak self] in self?.refreshHeaders() }
        rowHeader.document = document
        columnHeader.document = document
        corner.font = .systemFont(ofSize: 11)
        corner.textColor = .secondaryLabelColor
        selectionLabel.font = .systemFont(ofSize: 11, weight: .medium)
        selectionLabel.lineBreakMode = .byTruncatingMiddle
        addSubview(scroll)
        addSubview(rowHeader)
        addSubview(columnHeader)
        addSubview(corner)
        addSubview(selectionLabel)
        NotificationCenter.default.addObserver(self, selector: #selector(viewportChanged(_:)),
                                               name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func viewportChanged(_ notification: Notification) { refreshHeaders() }

    override func layout() {
        super.layout()
        let left = showsNames ? min(156, bounds.width * 0.26) : 52
        let heading: CGFloat = 28
        let top = showsNames ? min(140, bounds.height * 0.28) : 56
        scroll.frame = CGRect(x: left, y: top, width: max(0, bounds.width - left), height: max(0, bounds.height - top))
        rowHeader.frame = CGRect(x: 0, y: top, width: left, height: scroll.frame.height)
        columnHeader.frame = CGRect(x: left, y: heading, width: scroll.frame.width, height: max(0, top - heading))
        corner.frame = CGRect(x: 10, y: max(heading, top - 22), width: max(0, left - 18), height: 18)
        selectionLabel.frame = CGRect(x: 10, y: 6, width: max(0, bounds.width - 20), height: 18)
        refreshHeaders()
    }

    func update(graph: DependencyGraphSnapshot, layout: DependencyMatrixLayout, selectedIndex: Int) {
        document.update(graph: graph, layout: layout, selectedIndex: selectedIndex)
        refreshHeaders()
    }

    func perform(_ action: DependencyGraphViewportRequest.Action, layout: DependencyMatrixLayout) {
        layoutSubtreeIfNeeded()
        let frame = scroll.frame
        scroll.perform(action, layout: layout.viewport)
        layoutSubtreeIfNeeded()
        // Changing label density can resize the viewport. Resolve fit/focus against its final size.
        if scroll.frame != frame {
            switch action {
            case .fit, .focus: scroll.perform(action, layout: layout.viewport)
            case .zoom: break
            }
        }
    }

    private func refreshHeaders() {
        let namesAreReadable = DependencyMatrixLayout.cellSize * scroll.magnification >= 18
        if showsNames != namesAreReadable {
            showsNames = namesAreReadable
            needsLayout = true
        }
        rowHeader.showsNames = showsNames
        columnHeader.showsNames = showsNames
        if let graph = document.graph, let matrix = document.matrix {
            func label(_ position: Int) -> String { "\(position + 1)  \(graph.nodes[matrix.nodes[position]].name)" }
            if let row = document.hoverRow, let column = document.hoverColumn {
                selectionLabel.stringValue = label(row) + " → " + label(column)
            } else {
                let position = document.hoverRow ?? document.hoverColumn ?? matrix.positions[document.selectedIndex]
                selectionLabel.stringValue = label(position)
            }
            selectionLabel.toolTip = selectionLabel.stringValue
        }
        rowHeader.needsDisplay = true
        columnHeader.needsDisplay = true
    }
}

@MainActor final class MatrixDocumentView: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    private(set) var graph: DependencyGraphSnapshot?
    private(set) var matrix: DependencyMatrixLayout?
    private(set) var selectedIndex = 0
    private(set) var hoverRow: Int?
    private(set) var hoverColumn: Int?
    var onSelect: ((Int) -> Void)?
    var onCopy: ((String) -> Void)?
    var onHover: (() -> Void)?
    private var tracking: NSTrackingArea?
    private var dragStart: CGPoint?
    private var scrollStart = CGPoint.zero
    private var didDrag = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        clipsToBounds = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        clipsToBounds = true
    }

    func update(graph: DependencyGraphSnapshot, layout: DependencyMatrixLayout, selectedIndex: Int) {
        if self.graph !== graph || matrix?.order != layout.order {
            self.graph = graph
            matrix = layout
            setFrameSize(layout.viewport.size)
            setHover(row: nil, column: nil)
        }
        self.selectedIndex = selectedIndex
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "Dependency Matrix") + ": " + graph.nodes[selectedIndex].name)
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

    func setHover(row: Int?, column: Int?) {
        guard row != hoverRow || column != hoverColumn else {
            return
        }
        hoverRow = row
        hoverColumn = column
        needsDisplay = true
        onHover?()
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
        guard let matrix else {
            return
        }
        let rows = matrix.visiblePositions(from: dirtyRect.minY, to: dirtyRect.maxY)
        let columns = matrix.visiblePositions(from: dirtyRect.minX, to: dirtyRect.maxX)
        guard !rows.isEmpty, !columns.isEmpty else {
            return
        }
        let selected = matrix.positions[selectedIndex]
        let extent = CGFloat(matrix.nodes.count) * DependencyMatrixLayout.cellSize
        func highlight(_ position: Int, row: Bool, color: NSColor) {
            let coordinate = DependencyMatrixLayout.padding + CGFloat(position) * DependencyMatrixLayout.cellSize
            color.setFill()
            CGRect(x: row ? DependencyMatrixLayout.padding : coordinate,
                   y: row ? coordinate : DependencyMatrixLayout.padding,
                   width: row ? extent : DependencyMatrixLayout.cellSize,
                   height: row ? DependencyMatrixLayout.cellSize : extent).fill()
        }
        let accent = NSColor.controlAccentColor
        highlight(selected, row: true, color: accent.withAlphaComponent(0.08))
        highlight(selected, row: false, color: accent.withAlphaComponent(0.08))
        if let hoverRow {
            highlight(hoverRow, row: true, color: accent.withAlphaComponent(0.07))
        }
        if let hoverColumn {
            highlight(hoverColumn, row: false, color: accent.withAlphaComponent(0.07))
        }
        let scale = enclosingScrollView?.magnification ?? 1
        let grid = NSBezierPath()
        let step = scale < 0.4 ? 10 : 1
        for row in rows.lowerBound ... rows.upperBound where row % step == 0 || row == matrix.nodes.count {
            let y = DependencyMatrixLayout.padding + CGFloat(row) * DependencyMatrixLayout.cellSize
            grid.move(to: CGPoint(x: DependencyMatrixLayout.padding, y: y))
            grid.line(to: CGPoint(x: DependencyMatrixLayout.padding + extent, y: y))
        }
        for column in columns.lowerBound ... columns.upperBound where column % step == 0 || column == matrix.nodes.count {
            let x = DependencyMatrixLayout.padding + CGFloat(column) * DependencyMatrixLayout.cellSize
            grid.move(to: CGPoint(x: x, y: DependencyMatrixLayout.padding))
            grid.line(to: CGPoint(x: x, y: DependencyMatrixLayout.padding + extent))
        }
        NSColor.separatorColor.withAlphaComponent(0.4).setStroke()
        grid.lineWidth = 0.5 / scale
        grid.stroke()
        let paths = (normal: NSBezierPath(), selected: NSBezierPath(), cycle: NSBezierPath())
        for row in rows {
            for cell in matrix.cellsByRow[row] where columns.contains(cell.column) {
                let path = cell.isCycle ? paths.cycle : (row == selected || cell.column == selected ? paths.selected : paths.normal)
                path.appendRect(matrix.frame(row: row, column: cell.column).insetBy(dx: 2, dy: 2))
            }
        }
        accent.withAlphaComponent(0.5).setFill(); paths.normal.fill()
        accent.setFill(); paths.selected.fill()
        NSColor.systemOrange.setFill(); paths.cycle.fill()
        accent.setStroke()
        if let hoverRow, let hoverColumn {
            let crosshair = NSBezierPath(rect: matrix.frame(row: hoverRow, column: hoverColumn))
            crosshair.lineWidth = 1 / scale
            crosshair.stroke()
        }
    }

    override func mouseMoved(with event: NSEvent) {
        let cell = matrix?.cell(at: convert(event.locationInWindow, from: nil))
        setHover(row: cell?.row, column: cell?.column)
        if let cell, let graph, let matrix {
            let relation = matrix.contains(row: cell.row, column: cell.column) ?
                String(localized: "Direct Dependency") : String(localized: "No Direct Dependency")
            toolTip = graph.nodes[matrix.nodes[cell.row]].name + " → " + graph.nodes[matrix.nodes[cell.column]].name + "\n" + relation
        } else {
            toolTip = nil
        }
    }

    override func mouseExited(with event: NSEvent) {
        setHover(row: nil, column: nil)
        toolTip = nil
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
        setHover(row: nil, column: nil)
        toolTip = nil
        scroll.contentView.scroll(to: CGPoint(x: scrollStart.x - dx / scroll.magnification,
                                              y: scrollStart.y + dy / scroll.magnification))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    override func mouseUp(with event: NSEvent) {
        defer { dragStart = nil }
        guard !didDrag, let matrix, let cell = matrix.cell(at: convert(event.locationInWindow, from: nil)) else {
            return
        }
        onSelect?(matrix.nodes[cell.column])
    }

    override func keyDown(with event: NSEvent) {
        guard let matrix else {
            return
        }
        if [123, 124, 125, 126].contains(event.keyCode) {
            let step = event.keyCode == 123 || event.keyCode == 126 ? -1 : 1
            let position = (matrix.positions[selectedIndex] + step + matrix.nodes.count) % matrix.nodes.count
            let node = matrix.nodes[position]
            onSelect?(node)
            (enclosingScrollView as? GraphScrollView)?.perform(.focus(node), layout: matrix.viewport)
        } else {
            super.keyDown(with: event)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let matrix, let graph, let cell = matrix.cell(at: convert(event.locationInWindow, from: nil)) else {
            return nil
        }
        let menu = NSMenu()
        let item = NSMenuItem(title: String(localized: "Copy Module Name"), action: #selector(copyModule(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = graph.nodes[matrix.nodes[cell.column]].name
        menu.addItem(item)
        return menu
    }

    @objc private func copyModule(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String {
            onCopy?(name)
        }
    }
}

@MainActor final class MatrixAxisView: NSView {
    override var isFlipped: Bool { true }
    let isColumn: Bool
    var showsNames = false
    weak var document: MatrixDocumentView?
    private var tracking: NSTrackingArea?

    init(isColumn: Bool) {
        self.isColumn = isColumn
        super.init(frame: .zero)
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateTrackingAreas() {
        if let tracking {
            removeTrackingArea(tracking)
        }
        tracking = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(tracking!)
        super.updateTrackingAreas()
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlBackgroundColor.setFill()
        dirtyRect.fill()
        guard let document, let matrix = document.matrix, let graph = document.graph else {
            return
        }
        let scale = document.enclosingScrollView?.magnification ?? 1
        let visible = document.visibleRect
        let positions = matrix.visiblePositions(from: isColumn ? visible.minX : visible.minY,
                                                to: isColumn ? visible.maxX : visible.maxY)
        let selected = matrix.positions[document.selectedIndex]
        let hovered = isColumn ? document.hoverColumn : document.hoverRow
        let spacing: CGFloat = showsNames ? 18 : 36
        let stride = max(1, Int(ceil(spacing / (DependencyMatrixLayout.cellSize * scale))))
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = .right
        func coordinate(_ position: Int) -> CGFloat {
            let center = matrix.frame(row: position, column: position)
            let point = convert(CGPoint(x: center.midX, y: center.midY), from: document)
            return isColumn ? point.x : point.y
        }
        let selectedCoordinate = coordinate(selected)
        let hoverCoordinate = hovered.map(coordinate)
        for position in positions {
            let center = coordinate(position)
            let active = position == selected || position == hovered
            let tint = graph.cycleGroupByNode[matrix.nodes[position]] == nil ? NSColor.controlAccentColor : .systemOrange
            if active {
                tint.withAlphaComponent(0.12).setFill()
                let thickness = max(DependencyMatrixLayout.cellSize * scale, 1)
                CGRect(x: isColumn ? center - thickness / 2 : 0, y: isColumn ? 0 : center - thickness / 2,
                       width: isColumn ? thickness : bounds.width, height: isColumn ? bounds.height : thickness).fill()
            }
            // An overview uses numbered rulers; full names stay in the fixed selection heading.
            let nearHover = position != hovered && hoverCoordinate.map { abs(center - $0) < spacing } == true
            guard !nearHover, active || (position % stride == 0 && abs(center - selectedCoordinate) >= spacing) else {
                continue
            }
            let name = (showsNames ? graph.nodes[matrix.nodes[position]].name : String(position + 1)) as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: active ? .semibold : .regular),
                .foregroundColor: active ? tint : NSColor.secondaryLabelColor,
                .paragraphStyle: style
            ]
            if isColumn, showsNames {
                NSGraphicsContext.saveGraphicsState()
                let columnStyle = NSMutableParagraphStyle()
                columnStyle.lineBreakMode = .byTruncatingTail
                columnStyle.alignment = .left
                var columnAttributes = attributes
                columnAttributes[.paragraphStyle] = columnStyle
                let transform = NSAffineTransform()
                transform.translateX(by: center, yBy: bounds.height - 7)
                transform.rotate(byDegrees: -90)
                transform.concat()
                name.draw(in: CGRect(x: 0, y: -7, width: bounds.height - 14, height: 15), withAttributes: columnAttributes)
                NSGraphicsContext.restoreGraphicsState()
            } else if isColumn {
                let centered = NSMutableParagraphStyle()
                centered.alignment = .center
                var tickAttributes = attributes
                tickAttributes[.paragraphStyle] = centered
                name.draw(in: CGRect(x: center - 18, y: bounds.height - 22, width: 36, height: 15), withAttributes: tickAttributes)
            } else {
                name.draw(in: CGRect(x: 6, y: center - 7, width: bounds.width - 14, height: 15), withAttributes: attributes)
            }
        }
    }

    private func position(with event: NSEvent) -> Int? {
        guard let document, let matrix = document.matrix else {
            return nil
        }
        let point = document.convert(event.locationInWindow, from: nil)
        return matrix.position(at: isColumn ? point.x : point.y)
    }

    override func mouseMoved(with event: NSEvent) {
        let position = position(with: event)
        document?.setHover(row: isColumn ? nil : position, column: isColumn ? position : nil)
        if let position, let matrix = document?.matrix, let graph = document?.graph {
            let node = matrix.nodes[position]
            toolTip = graph.nodes[node].name + "\n" + String(localized: "Direct References: \(graph.incoming[node].count), Dependencies: \(graph.outgoing[node].count)")
        } else {
            toolTip = nil
        }
    }

    override func mouseExited(with event: NSEvent) {
        document?.setHover(row: nil, column: nil)
        toolTip = nil
    }

    override func mouseDown(with event: NSEvent) {
        guard let position = position(with: event), let matrix = document?.matrix else {
            return
        }
        document?.onSelect?(matrix.nodes[position])
    }
}
